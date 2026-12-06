package main

import (
	"context"
	"encoding/json"
	"errors"
	"net/http/httptest"
	"strings"
	"testing"
)

type catalogFake struct{ fakeRepo }

func (f catalogFake) Catalog(_ context.Context, after, through, limit int) (CatalogPage, error) {
	if f.err != nil {
		return CatalogPage{}, f.err
	}
	if through == 0 {
		through = f.questions[len(f.questions)-1].ID
	}
	page := CatalogPage{Items: []CatalogEntry{}, Through: through}
	for _, q := range f.questions {
		if q.ID <= through {
			page.Total++
		}
		if q.ID <= after || q.ID > through {
			continue
		}
		if len(page.Items) == limit {
			page.NextAfter = page.Items[len(page.Items)-1].ID
			break
		}
		page.Items = append(page.Items, CatalogEntry{ID: q.ID, Category: q.Category, Plain: q.Plain, Revision: "v1"})
	}
	// Count includes records after this page too.
	page.Total = 0
	for _, q := range f.questions {
		if q.ID <= through {
			page.Total++
		}
	}
	return page, nil
}

func TestCatalogPaginationDoesNotDownloadBodies(t *testing.T) {
	questions := fixture(t)
	api := handler(catalogFake{fakeRepo{questions: questions}})
	ids := []int{}
	after := 0
	for {
		path := "/api/v2/catalog?limit=17"
		if after > 0 {
			path += "&after=" + jsonNumber(after) + "&through=81"
		}
		w := httptest.NewRecorder()
		api.ServeHTTP(w, httptest.NewRequest("GET", path, nil))
		if w.Code != 200 {
			t.Fatal(w.Code, w.Body.String())
		}
		if strings.Contains(w.Body.String(), `"html"`) || strings.Contains(w.Body.String(), `"answer"`) || strings.Contains(w.Body.String(), "data:image") {
			t.Fatal("catalog downloaded full card data")
		}
		var page CatalogPage
		if err := json.Unmarshal(w.Body.Bytes(), &page); err != nil {
			t.Fatal(err)
		}
		if page.Total != 81 || page.Through != 81 || len(page.Items) > 17 {
			t.Fatal("incorrect pagination")
		}
		for _, entry := range page.Items {
			ids = append(ids, entry.ID)
		}
		after = page.NextAfter
		if after == 0 {
			break
		}
	}
	if len(ids) != 81 {
		t.Fatal("cards missing from paginated catalog")
	}
	for i, id := range ids {
		if id != i+1 {
			t.Fatal("duplicate or skipped stable ID")
		}
	}
}

func jsonNumber(n int) string { b, _ := json.Marshal(n); return string(b) }

func TestCatalogRejectsBadCursorsAndHidesErrors(t *testing.T) {
	api := handler(catalogFake{fakeRepo{questions: fixture(t)}})
	for _, query := range []string{"limit=0", "limit=201", "limit=-1", "after=-1", "after=x", "through=3&after=4", "after=1&after=2"} {
		w := httptest.NewRecorder()
		api.ServeHTTP(w, httptest.NewRequest("GET", "/api/v2/catalog?"+query, nil))
		if w.Code != 400 {
			t.Fatal(query, w.Code)
		}
	}
	w := httptest.NewRecorder()
	handler(catalogFake{fakeRepo{err: errors.New("private diagnostics")}}).ServeHTTP(w, httptest.NewRequest("GET", "/api/v2/catalog", nil))
	if w.Code != 503 || strings.Contains(w.Body.String(), "private") {
		t.Fatal("database diagnostics leaked")
	}
}

func TestLibraryImportRequiresPairedMetadata(t *testing.T) {
	q := fixture(t)[0]
	m := LibraryMetadata{ID: q.ID, Topics: []string{"一元一次方程"}, Models: []string{"几何问题"}, Source: "原卷", SourceNumber: 1}
	good := LibraryImport{Questions: []Question{q}, Metadata: []LibraryMetadata{m}}
	b, _ := json.Marshal(good)
	if _, err := parseLibrary(strings.NewReader(string(b))); err != nil {
		t.Fatal(err)
	}
	for _, bad := range []LibraryImport{
		{Questions: []Question{q}},
		{Questions: []Question{q, q}, Metadata: []LibraryMetadata{m}},
		{Metadata: []LibraryMetadata{m, m}},
		{Metadata: []LibraryMetadata{{ID: 1, Source: "source", SourceNumber: 1, Topics: []string{" "}, Models: []string{"model"}}}},
	} {
		b, _ := json.Marshal(bad)
		if _, err := parseLibrary(strings.NewReader(string(b))); err == nil {
			t.Fatal("invalid library import accepted")
		}
	}
}
