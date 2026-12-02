package clients

import (
	"context"
	"flynest/booking/internal/httpx"
	"net/http"
	"net/http/httptest"
	"testing"
)

func TestRetriesPreserveRequestAndIdempotencyKeys(t *testing.T) {
	id := httpx.UUID()
	calls := 0
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		calls++
		if r.Header.Get("X-Internal-Token") != "test" || r.Header.Get("X-Request-ID") != id || r.Header.Get("Idempotency-Key") != "fixed-key" {
			t.Error("missing request context")
		}
		if calls == 1 {
			w.WriteHeader(503)
			return
		}
		w.Write([]byte(`{"status":"APPROVED"}`))
	}))
	defer server.Close()
	c := Clients{Payment: server.URL, Token: "test"}
	var out map[string]string
	p := c.Call(httpx.WithID(context.Background(), id), "payment", "/internal/v1/payments", "fixed-key", map[string]string{"currency": "BDT"}, &out)
	if p != nil || calls != 2 || out["status"] != "APPROVED" {
		t.Fatal("idempotent retry failed")
	}
}
func TestNoRetryOnClientError(t *testing.T) {
	calls := 0
	s := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		calls++
		w.WriteHeader(409)
		w.Write([]byte(`{"type":"https://flynest.example/problems/sold-out","detail":"Sold out"}`))
	}))
	defer s.Close()
	p := (Clients{Flight: s.URL}).Call(context.Background(), "flight", "/internal/v1/holds", "key", map[string]string{}, nil)
	if calls != 1 || p == nil || p.Kind != "sold-out" {
		t.Fatal("unexpected retry")
	}
}
