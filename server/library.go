package main

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"reflect"
	"strconv"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"
)

// A catalog page contains searchable text and tags, never images or locked answers.
type LibraryMetadata struct {
	ID           int      `json:"id"`
	Topics       []string `json:"topics"`
	Models       []string `json:"models"`
	Source       string   `json:"source"`
	SourceNumber int      `json:"sourceNumber"`
	Domains      []string `json:"domains,omitempty"`
	SourceSHA256 string   `json:"sourceSHA256,omitempty"`
}

type CatalogEntry struct {
	ID       int              `json:"id"`
	Category string           `json:"category"`
	Plain    string           `json:"plain"`
	Revision string           `json:"revision"`
	Metadata *LibraryMetadata `json:"metadata,omitempty"`
}

type CatalogPage struct {
	Items     []CatalogEntry `json:"items"`
	NextAfter int            `json:"next_after"`
	Through   int            `json:"through"`
	Total     int            `json:"total"`
}

type CatalogRepository interface {
	Catalog(context.Context, int, int, int) (CatalogPage, error)
}

const librarySchema = `
CREATE TABLE IF NOT EXISTS equation_practice.question_metadata (
    question_id integer PRIMARY KEY REFERENCES equation_practice.questions(id),
    metadata jsonb NOT NULL
);
CREATE TABLE IF NOT EXISTS equation_practice.question_sources (
    source_sha256 text NOT NULL, source_number integer NOT NULL CHECK(source_number>0),
    question_id integer NOT NULL REFERENCES equation_practice.questions(id),
    PRIMARY KEY(source_sha256,source_number)
);`

func (p Postgres) Catalog(ctx context.Context, after, through, limit int) (CatalogPage, error) {
	tx, err := p.pool.BeginTx(ctx, pgx.TxOptions{IsoLevel: pgx.RepeatableRead, AccessMode: pgx.ReadOnly})
	if err != nil {
		return CatalogPage{}, err
	}
	defer tx.Rollback(ctx)
	var page CatalogPage
	if through == 0 {
		if err = tx.QueryRow(ctx, "SELECT COALESCE(max(id),0) FROM equation_practice.questions").Scan(&through); err != nil {
			return page, err
		}
	}
	page.Through = through
	if err = tx.QueryRow(ctx, "SELECT count(*) FROM equation_practice.questions WHERE id<=$1", through).Scan(&page.Total); err != nil {
		return page, err
	}
	rows, err := tx.Query(ctx, `SELECT q.id,q.category,q.plain,md5(q.updated_at::text || COALESCE(m.metadata::text,'')),m.metadata
        FROM equation_practice.questions q LEFT JOIN equation_practice.question_metadata m ON m.question_id=q.id
        WHERE q.id>$1 AND q.id<=$2 ORDER BY q.id LIMIT $3`, after, through, limit+1)
	if err != nil {
		return page, err
	}
	page.Items = make([]CatalogEntry, 0, limit)
	for rows.Next() {
		var entry CatalogEntry
		var metadata []byte
		if err = rows.Scan(&entry.ID, &entry.Category, &entry.Plain, &entry.Revision, &metadata); err != nil {
			rows.Close()
			return page, err
		}
		if len(page.Items) == limit {
			page.NextAfter = page.Items[len(page.Items)-1].ID
			break
		}
		if len(metadata) > 0 {
			if err = json.Unmarshal(metadata, &entry.Metadata); err != nil {
				rows.Close()
				return page, err
			}
		}
		page.Items = append(page.Items, entry)
	}
	rows.Close()
	if err = rows.Err(); err != nil {
		return page, err
	}
	return page, tx.Commit(ctx)
}

func catalogHandler(repo Repository) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		write := func(code int, value any) {
			w.Header().Set("Content-Type", "application/json; charset=utf-8")
			w.Header().Set("X-Content-Type-Options", "nosniff")
			w.Header().Set("Cache-Control", "no-store")
			w.WriteHeader(code)
			_ = json.NewEncoder(w).Encode(value)
		}
		values := r.URL.Query()
		parse := func(key string, fallback, maximum int) (int, error) {
			if !values.Has(key) {
				return fallback, nil
			}
			if len(values[key]) != 1 {
				return 0, errors.New("duplicate parameter")
			}
			v, err := strconv.Atoi(values.Get(key))
			if err != nil || v < 0 || v > maximum {
				return 0, errors.New("invalid parameter")
			}
			return v, nil
		}
		after, e1 := parse("after", 0, 2147483647)
		through, e2 := parse("through", 0, 2147483647)
		limit, e3 := parse("limit", 100, 200)
		if e1 != nil || e2 != nil || e3 != nil || limit == 0 || (through > 0 && after > through) {
			write(400, map[string]string{"error": "invalid catalog cursor or limit"})
			return
		}
		catalog, ok := repo.(CatalogRepository)
		if !ok {
			write(503, map[string]string{"error": "temporarily unavailable"})
			return
		}
		ctx, cancel := context.WithTimeout(r.Context(), 5*time.Second)
		defer cancel()
		page, err := catalog.Catalog(ctx, after, through, limit)
		if err != nil {
			write(503, map[string]string{"error": "temporarily unavailable"})
			return
		}
		write(200, page)
	}
}

type LibraryImport struct {
	Questions []Question        `json:"questions"`
	Metadata  []LibraryMetadata `json:"metadata"`
}

func parseLibrary(reader io.Reader) (LibraryImport, error) {
	var data LibraryImport
	d := json.NewDecoder(io.LimitReader(reader, 64<<20))
	d.DisallowUnknownFields()
	if err := d.Decode(&data); err != nil {
		return data, errors.New("invalid library JSON")
	}
	var extra any
	if err := d.Decode(&extra); err != io.EOF {
		return data, errors.New("trailing library data")
	}
	if len(data.Questions) > 0 {
		// Validate each card independently; a batch may exceed the legacy bundle size.
		for _, q := range data.Questions {
			encoded, _ := json.Marshal([]Question{q})
			if len(encoded) > 8<<20 {
				return data, errors.New("individual card exceeds download limit")
			}
			if _, err := parseQuestions(strings.NewReader(string(encoded))); err != nil {
				return data, err
			}
		}
	}
	seen := map[int]bool{}
	for _, m := range data.Metadata {
		if m.ID < 1 || seen[m.ID] || len(m.Topics) == 0 || len(m.Models) == 0 || strings.TrimSpace(m.Source) == "" || m.SourceNumber < 1 {
			return data, errors.New("invalid or duplicate library metadata")
		}
		for _, tag := range append(append([]string{}, m.Topics...), m.Models...) {
			if strings.TrimSpace(tag) == "" {
				return data, errors.New("empty library tag")
			}
		}
		if m.SourceSHA256 != "" {
			if len(m.SourceSHA256) != 64 || strings.IndexFunc(m.SourceSHA256, func(r rune) bool { return !(r >= '0' && r <= '9' || r >= 'a' && r <= 'f') }) != -1 {
				return data, errors.New("invalid source fingerprint")
			}
		}
		seen[m.ID] = true
	}
	if len(seen) == 0 {
		return data, errors.New("library metadata is required")
	}
	ids := map[int]bool{}
	for _, q := range data.Questions {
		if ids[q.ID] || !seen[q.ID] {
			return data, errors.New("duplicate question or missing navigation metadata")
		}
		ids[q.ID] = true
	}
	return data, nil
}

// New cards may be appended or replayed identically. Existing bodies are never overwritten.
func (p Postgres) ImportLibrary(ctx context.Context, data LibraryImport) error {
	tx, err := p.pool.Begin(ctx)
	if err != nil {
		return err
	}
	defer tx.Rollback(ctx)
	if _, err = tx.Exec(ctx, "SELECT pg_advisory_xact_lock(836024017)"); err != nil {
		return err
	}
	if _, err = tx.Exec(ctx, librarySchema); err != nil {
		return err
	}
	for _, q := range data.Questions {
		answer, _ := json.Marshal(q.Answer)
		result, err := tx.Exec(ctx, `INSERT INTO equation_practice.questions(id,category,html,plain,answer)
            VALUES($1,$2,$3,$4,$5) ON CONFLICT(id) DO NOTHING`, q.ID, q.Category, q.HTML, q.Plain, answer)
		if err != nil {
			return err
		}
		if result.RowsAffected() == 0 {
			existing, err := readQuestion(tx.QueryRow(ctx, "SELECT "+columns+" FROM equation_practice.questions WHERE id=$1", q.ID))
			if err != nil {
				return err
			}
			if !reflect.DeepEqual(existing, q) {
				return fmt.Errorf("question %d already exists with different content; import refused", q.ID)
			}
		}
	}
	for _, m := range data.Metadata {
		encoded, _ := json.Marshal(m)
		if _, err = tx.Exec(ctx, `INSERT INTO equation_practice.question_metadata(question_id,metadata) VALUES($1,$2)
            ON CONFLICT(question_id) DO UPDATE SET metadata=EXCLUDED.metadata`, m.ID, encoded); err != nil {
			return err
		}
		if m.SourceSHA256 != "" {
			var existingID int
			err = tx.QueryRow(ctx, `INSERT INTO equation_practice.question_sources(source_sha256,source_number,question_id)
                VALUES($1,$2,$3) ON CONFLICT(source_sha256,source_number) DO UPDATE
                SET question_id=equation_practice.question_sources.question_id RETURNING question_id`, m.SourceSHA256, m.SourceNumber, m.ID).Scan(&existingID)
			if err != nil {
				return err
			}
			if existingID != m.ID {
				return errors.New("source question already assigned to another stable ID")
			}
		}
	}
	return tx.Commit(ctx)
}
