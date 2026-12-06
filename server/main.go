package main

import (
	"context"
	"encoding/base64"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"io"
	"log"
	"net"
	"net/http"
	"os"
	"os/signal"
	"strconv"
	"syscall"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgxpool"
)

type LockedAnswer struct {
	Salt       string `json:"salt"`
	Combined   string `json:"combined"`
	Iterations int    `json:"iterations"`
}

type Question struct {
	ID       int          `json:"id"`
	Category string       `json:"category"`
	HTML     string       `json:"html"`
	Plain    string       `json:"plain"`
	Answer   LockedAnswer `json:"answer"`
}

// Tables are always qualified: the payment application's schema is untouched.
const columns = "id, category, html, plain, answer"

type Repository interface {
	List(context.Context) ([]Question, error)
	Get(context.Context, int) (Question, error)
	Ping(context.Context) error
}

type Postgres struct{ pool *pgxpool.Pool }

func safeDatabaseError(err error) error {
	var pgError *pgconn.PgError
	if errors.As(err, &pgError) {
		return fmt.Errorf("database operation failed (SQLSTATE %s; credentials omitted)", pgError.Code)
	}
	var netError net.Error
	if errors.As(err, &netError) && netError.Timeout() {
		return errors.New("database connection timed out (credentials omitted)")
	}
	return errors.New("database connection failed (credentials omitted)")
}

func (p Postgres) Ping(ctx context.Context) error { return p.pool.Ping(ctx) }

func readQuestion(row pgx.Row) (Question, error) {
	var q Question
	var answer []byte
	err := row.Scan(&q.ID, &q.Category, &q.HTML, &q.Plain, &answer)
	if err != nil {
		return q, err
	}
	err = json.Unmarshal(answer, &q.Answer)
	return q, err
}

func (p Postgres) List(ctx context.Context) ([]Question, error) {
	// Freeze the legacy image bundle below the installed 1.7/1.8 client's 16 MiB cap.
	rows, err := p.pool.Query(ctx, "SELECT "+columns+" FROM equation_practice.questions WHERE id<=181 ORDER BY id")
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	questions := make([]Question, 0)
	for rows.Next() {
		q, err := readQuestion(rows)
		if err != nil {
			return nil, err
		}
		questions = append(questions, q)
	}
	return questions, rows.Err()
}

func (p Postgres) Get(ctx context.Context, id int) (Question, error) {
	return readQuestion(p.pool.QueryRow(ctx, "SELECT "+columns+" FROM equation_practice.questions WHERE id=$1", id))
}

func parseQuestions(reader io.Reader) ([]Question, error) {
	var questions []Question
	decoder := json.NewDecoder(io.LimitReader(reader, 16<<20))
	decoder.DisallowUnknownFields()
	if err := decoder.Decode(&questions); err != nil {
		return nil, errors.New("invalid question JSON")
	}
	var extra any
	if err := decoder.Decode(&extra); err != io.EOF {
		return nil, errors.New("trailing question data")
	}
	if len(questions) == 0 {
		return nil, errors.New("question list is empty")
	}
	seen := map[int]bool{}
	for _, q := range questions {
		salt, saltErr := base64.StdEncoding.DecodeString(q.Answer.Salt)
		cipher, cipherErr := base64.StdEncoding.DecodeString(q.Answer.Combined)
		if q.ID < 1 || seen[q.ID] || q.Category == "" || q.HTML == "" || q.Plain == "" ||
			saltErr != nil || len(salt) < 16 || cipherErr != nil || len(cipher) < 29 ||
			q.Answer.Iterations < 10000 || q.Answer.Iterations > 2000000 {
			return nil, fmt.Errorf("invalid question at id %d", q.ID)
		}
		seen[q.ID] = true
	}
	return questions, nil
}

func (p Postgres) Import(ctx context.Context, questions []Question) error {
	tx, err := p.pool.Begin(ctx)
	if err != nil {
		return err
	}
	defer tx.Rollback(ctx)
	// Serialize this application's migrations only; never lock payment tables.
	if _, err = tx.Exec(ctx, "SELECT pg_advisory_xact_lock(836024017)"); err != nil {
		return err
	}
	var schemaExists bool
	if err = tx.QueryRow(ctx, "SELECT to_regnamespace('equation_practice') IS NOT NULL").Scan(&schemaExists); err != nil {
		return err
	}
	if !schemaExists {
		if _, err = tx.Exec(ctx, "CREATE SCHEMA equation_practice"); err != nil {
			return err
		}
	}
	if _, err = tx.Exec(ctx, `CREATE TABLE IF NOT EXISTS equation_practice.questions (
			id integer PRIMARY KEY CHECK (id > 0), category text NOT NULL,
			html text NOT NULL, plain text NOT NULL, answer jsonb NOT NULL,
			updated_at timestamptz NOT NULL DEFAULT now()
		)`); err != nil {
		return err
	}
	for _, q := range questions {
		answer, err := json.Marshal(q.Answer)
		if err != nil {
			return err
		}
		if _, err = tx.Exec(ctx, `INSERT INTO equation_practice.questions (id,category,html,plain,answer)
			VALUES ($1,$2,$3,$4,$5) ON CONFLICT (id) DO UPDATE SET
			category=EXCLUDED.category,html=EXCLUDED.html,plain=EXCLUDED.plain,
			answer=EXCLUDED.answer,updated_at=now()`, q.ID, q.Category, q.HTML, q.Plain, answer); err != nil {
			return err
		}
	}
	// Missing IDs are retained deliberately so saved handwriting never changes identity.
	return tx.Commit(ctx)
}

func handler(repo Repository) http.Handler {
	mux := http.NewServeMux()
	mux.HandleFunc("GET /api/v2/catalog", catalogHandler(repo))
	writeJSON := func(w http.ResponseWriter, status int, value any) {
		w.Header().Set("Content-Type", "application/json; charset=utf-8")
		w.Header().Set("X-Content-Type-Options", "nosniff")
		w.Header().Set("Cache-Control", "no-store")
		w.WriteHeader(status)
		_ = json.NewEncoder(w).Encode(value)
	}
	fail := func(w http.ResponseWriter) { writeJSON(w, 503, map[string]string{"error": "temporarily unavailable"}) }
	mux.HandleFunc("GET /healthz", func(w http.ResponseWriter, r *http.Request) {
		ctx, cancel := context.WithTimeout(r.Context(), 2*time.Second)
		defer cancel()
		if repo.Ping(ctx) != nil {
			fail(w)
			return
		}
		writeJSON(w, 200, map[string]string{"status": "ok"})
	})
	mux.HandleFunc("GET /api/v1/questions", func(w http.ResponseWriter, r *http.Request) {
		ctx, cancel := context.WithTimeout(r.Context(), 5*time.Second)
		defer cancel()
		questions, err := repo.List(ctx)
		if err != nil {
			fail(w)
			return
		}
		writeJSON(w, 200, questions)
	})
	mux.HandleFunc("GET /api/v1/questions/{id}", func(w http.ResponseWriter, r *http.Request) {
		id, err := strconv.Atoi(r.PathValue("id"))
		if err != nil || id < 1 {
			writeJSON(w, 400, map[string]string{"error": "invalid question id"})
			return
		}
		ctx, cancel := context.WithTimeout(r.Context(), 5*time.Second)
		defer cancel()
		q, err := repo.Get(ctx, id)
		if errors.Is(err, pgx.ErrNoRows) {
			writeJSON(w, 404, map[string]string{"error": "question not found"})
			return
		}
		if err != nil {
			fail(w)
			return
		}
		writeJSON(w, 200, q)
	})
	return mux
}

func run() error {
	importPath := flag.String("import", "", "Upsert an audited question JSON file into the isolated schema and exit")
	libraryPath := flag.String("import-library", "", "Append reviewed cards and navigation metadata without replacing existing cards")
	flag.Parse()
	dsn := os.Getenv("DATABASE_URL")
	if dsn == "" {
		return errors.New("DATABASE_URL is required")
	}
	config, err := pgxpool.ParseConfig(dsn)
	if err != nil {
		return errors.New("invalid database configuration")
	}
	config.MaxConns = 4
	config.MinConns = 0
	config.ConnConfig.ConnectTimeout = 10 * time.Second
	config.ConnConfig.RuntimeParams["application_name"] = "equation-practice"
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()
	pool, err := pgxpool.NewWithConfig(ctx, config)
	if err != nil {
		return errors.New("database initialization failed")
	}
	defer pool.Close()
	repo := Postgres{pool}
	if *libraryPath != "" {
		if *importPath != "" {
			return errors.New("choose one import mode")
		}
		file, err := os.Open(*libraryPath)
		if err != nil {
			return errors.New("cannot open library import")
		}
		defer file.Close()
		data, err := parseLibrary(file)
		if err != nil {
			return err
		}
		importCtx, cancel := context.WithTimeout(ctx, 120*time.Second)
		defer cancel()
		if err = repo.ImportLibrary(importCtx, data); err != nil {
			return safeDatabaseError(err)
		}
		log.Printf("Imported %d new/replayed cards and %d navigation records", len(data.Questions), len(data.Metadata))
		return nil
	}
	if *importPath != "" {
		file, err := os.Open(*importPath)
		if err != nil {
			return errors.New("cannot open import file")
		}
		defer file.Close()
		questions, err := parseQuestions(file)
		if err != nil {
			return err
		}
		importCtx, cancel := context.WithTimeout(ctx, 60*time.Second)
		defer cancel()
		if err := repo.Import(importCtx, questions); err != nil {
			return safeDatabaseError(err)
		}
		log.Printf("Imported %d questions into equation_practice", len(questions))
		return nil
	}
	addr := os.Getenv("LISTEN_ADDR")
	if addr == "" {
		addr = "127.0.0.1:18082"
	}
	listener, err := net.Listen("tcp", addr)
	if err != nil {
		return errors.New("cannot bind API listener")
	}
	server := &http.Server{Handler: handler(repo), ReadHeaderTimeout: 5 * time.Second, WriteTimeout: 15 * time.Second, IdleTimeout: 60 * time.Second, MaxHeaderBytes: 16 << 10}
	finished := make(chan error, 1)
	go func() { finished <- server.Serve(listener) }()
	log.Print("Equation API started")
	select {
	case <-ctx.Done():
		shutdownCtx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
		defer cancel()
		return server.Shutdown(shutdownCtx)
	case err := <-finished:
		if errors.Is(err, http.ErrServerClosed) {
			return nil
		}
		return errors.New("API listener stopped")
	}
}

func main() {
	if err := run(); err != nil {
		log.Print(err)
		os.Exit(1)
	}
}
