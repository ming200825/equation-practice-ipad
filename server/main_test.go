package main

import (
	"context"
	"encoding/json"
	"errors"
	"net/http/httptest"
	"os"
	"reflect"
	"strings"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

type fakeRepo struct {
	questions []Question
	err       error
}

func (f fakeRepo) List(context.Context) ([]Question, error) { return f.questions, f.err }
func (f fakeRepo) Ping(context.Context) error               { return f.err }
func (f fakeRepo) Get(_ context.Context, id int) (Question, error) {
	if f.err != nil {
		return Question{}, f.err
	}
	for _, q := range f.questions {
		if q.ID == id {
			return q, nil
		}
	}
	return Question{}, pgx.ErrNoRows
}

func fixture(t *testing.T) []Question {
	t.Helper()
	f, err := os.Open("../EquationPractice/Resources/questions.json")
	if err != nil {
		t.Fatal(err)
	}
	defer f.Close()
	questions, err := parseQuestions(f)
	if err != nil {
		t.Fatal(err)
	}
	return questions
}

func TestAuditedBundleAndAPI(t *testing.T) {
	questions := fixture(t)
	if len(questions) != 81 {
		t.Fatalf("got %d questions", len(questions))
	}
	api := handler(fakeRepo{questions: questions})
	for _, path := range []string{"/api/v1/questions", "/api/v1/questions/81"} {
		w := httptest.NewRecorder()
		api.ServeHTTP(w, httptest.NewRequest("GET", path, nil))
		if w.Code != 200 {
			t.Fatalf("%s: %d", path, w.Code)
		}
		if path == "/api/v1/questions" {
			var got []Question
			if err := json.Unmarshal(w.Body.Bytes(), &got); err != nil {
				t.Fatal(err)
			}
			if !reflect.DeepEqual(got, questions) {
				t.Fatal("API altered question or encrypted answer data")
			}
		} else {
			var got Question
			if err := json.Unmarshal(w.Body.Bytes(), &got); err != nil {
				t.Fatal(err)
			}
			if !reflect.DeepEqual(got, questions[80]) {
				t.Fatal("illustrated question changed")
			}
		}
	}
}

func TestAPIErrorsAndMethods(t *testing.T) {
	for _, test := range []struct {
		method, path string
		code         int
	}{
		{"GET", "/api/v1/questions/0", 400}, {"GET", "/api/v1/questions/abc", 400},
		{"GET", "/api/v1/questions/999", 404}, {"POST", "/api/v1/questions", 405},
		{"GET", "/healthz", 200},
	} {
		w := httptest.NewRecorder()
		handler(fakeRepo{questions: fixture(t)}).ServeHTTP(w, httptest.NewRequest(test.method, test.path, nil))
		if w.Code != test.code {
			t.Errorf("%s %s: %d", test.method, test.path, w.Code)
		}
	}
	for _, path := range []string{"/healthz", "/api/v1/questions", "/api/v1/questions/1"} {
		w := httptest.NewRecorder()
		handler(fakeRepo{err: errors.New("sensitive database diagnostics")}).ServeHTTP(w, httptest.NewRequest("GET", path, nil))
		if w.Code != 503 || strings.Contains(w.Body.String(), "sensitive") {
			t.Fatalf("unsafe error: %s", w.Body.String())
		}
	}
}

func TestRejectInvalidImports(t *testing.T) {
	q := fixture(t)[0]
	for _, change := range []func(*Question){
		func(q *Question) { q.ID = 0 }, func(q *Question) { q.HTML = "" },
		func(q *Question) { q.Answer.Combined = "not-base64" },
		func(q *Question) { q.Answer.Iterations = -1 },
	} {
		bad := q
		change(&bad)
		data, _ := json.Marshal([]Question{bad})
		if _, err := parseQuestions(strings.NewReader(string(data))); err == nil {
			t.Fatal("invalid import accepted")
		}
	}
	duplicate, _ := json.Marshal([]Question{q, q})
	for _, data := range []string{"[]", string(duplicate), string(duplicate) + " true"} {
		if _, err := parseQuestions(strings.NewReader(data)); err == nil {
			t.Fatal("empty, duplicate or trailing data accepted")
		}
	}
}

// Explicit opt-in, read-only check against the schema after an authorized import.
func TestDatabaseReadback(t *testing.T) {
	if os.Getenv("EQUATION_DB_READBACK") != "1" {
		t.Skip("read-only database verification not enabled")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 20*time.Second)
	defer cancel()
	pool, err := pgxpool.New(ctx, os.Getenv("DATABASE_URL"))
	if err != nil {
		t.Fatal("database configuration failed (credentials omitted)")
	}
	defer pool.Close()
	got, err := (Postgres{pool}).List(ctx)
	if err != nil {
		t.Fatal("database readback failed (credentials omitted)")
	}
	baseline := fixture(t)
	if len(got) < len(baseline) || !reflect.DeepEqual(got[:len(baseline)], baseline) {
		t.Fatal("online database changed the original audited questions")
	}
	data, err := json.Marshal(got)
	if err != nil {
		t.Fatal(err)
	}
	if _, err := parseQuestions(strings.NewReader(string(data))); err != nil {
		t.Fatal("online database contains invalid or duplicate questions")
	}
	if len(data) > 16<<20 {
		t.Fatal("online question catalog exceeds the installed iPad cache limit")
	}
	t.Logf("Verified %d online questions; original %d unchanged", len(got), len(baseline))
}
