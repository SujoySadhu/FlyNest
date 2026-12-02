package handlers

import (
	"context"
	"errors"
	"net/http/httptest"
	"testing"

	"flynest/booking/internal/auth"
	"flynest/booking/internal/booking"
	"flynest/booking/internal/config"
	"flynest/booking/internal/events"
	"flynest/booking/internal/httpx"
)

type unavailable struct{ booking.Pool }

func (unavailable) Ping(context.Context) error { return errors.New("unavailable") }
func TestOperationsAndPublicFault(t *testing.T) {
	c := config.Config{Service: "booking-service", Version: "test", Fault: 1, Level: "error"}
	a := API{Service: &booking.Service{C: c, DB: unavailable{}, Log: httpx.Logger(c)}, Keys: &auth.Keys{}, Events: &events.Publisher{}}
	h := a.Handler()
	for _, tc := range []struct {
		path   string
		status int
	}{{"/healthz", 200}, {"/readyz", 503}, {"/version", 200}, {"/metrics", 200}, {"/api/v1/bookings", 500}, {"/unknown", 404}} {
		req := httptest.NewRequest("GET", tc.path, nil)
		w := httptest.NewRecorder()
		h.ServeHTTP(w, req)
		if w.Code != tc.status || !httpx.IsUUID(w.Header().Get("X-Request-ID")) || w.Header().Get("X-Service-Version") != "test" {
			t.Fatalf("%s received %d", tc.path, w.Code)
		}
	}
}
