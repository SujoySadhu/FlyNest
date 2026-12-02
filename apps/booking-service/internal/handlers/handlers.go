package handlers

import (
	"context"
	"encoding/json"
	"flynest/booking/internal/auth"
	"flynest/booking/internal/booking"
	"flynest/booking/internal/events"
	"flynest/booking/internal/httpx"
	"flynest/booking/internal/metrics"
	"github.com/prometheus/client_golang/prometheus/promhttp"
	"math/rand/v2"
	"net/http"
	"regexp"
	"strconv"
	"strings"
	"sync/atomic"
	"time"
)

type API struct {
	Service  *booking.Service
	Keys     *auth.Keys
	Events   *events.Publisher
	Draining atomic.Bool
}
type recorder struct {
	http.ResponseWriter
	status int
}

func (r *recorder) WriteHeader(n int) { r.status = n; r.ResponseWriter.WriteHeader(n) }
func (a *API) Handler() http.Handler {
	mux := http.NewServeMux()
	s := a.Service
	mux.HandleFunc("GET /healthz", func(w http.ResponseWriter, r *http.Request) { httpx.JSON(w, 200, map[string]string{"status": "ok"}) })
	mux.HandleFunc("GET /version", func(w http.ResponseWriter, r *http.Request) {
		httpx.JSON(w, 200, map[string]string{"service": s.C.Service, "version": s.C.Version, "commit": s.C.Commit, "build_time": s.C.Build})
	})
	mux.Handle("GET /metrics", promhttp.Handler())
	mux.HandleFunc("GET /readyz", func(w http.ResponseWriter, r *http.Request) {
		ctx, cancel := context.WithTimeout(r.Context(), time.Second)
		defer cancel()
		checks := map[string]string{"database": "ok", "rabbitmq": "ok", "jwks": "ok"}
		ready := !a.Draining.Load()
		if s.DB.Ping(ctx) != nil {
			checks["database"] = "failed"
			ready = false
		}
		if !a.Events.Ready() {
			checks["rabbitmq"] = "failed"
			ready = false
		}
		if !a.Keys.Ready() {
			checks["jwks"] = "failed"
			ready = false
		}
		if ready {
			httpx.JSON(w, 200, map[string]any{"status": "ready", "checks": checks})
			return
		}
		w.Header().Set("Content-Type", "application/problem+json")
		httpx.JSON(w, 503, map[string]any{"type": "https://flynest.example/problems/upstream-unavailable", "title": "Upstream unavailable", "status": 503, "detail": "Service is not ready.", "instance": "/readyz", "request_id": httpx.ID(r.Context()), "checks": checks})
	})
	for _, p := range []string{"POST /api/v1/bookings", "GET /api/v1/bookings", "GET /api/v1/bookings/{pnr}", "POST /api/v1/bookings/{pnr}/pay", "POST /api/v1/bookings/{pnr}/cancel", "GET /api/v1/admin/bookings"} {
		mux.HandleFunc(p, a.business)
	}
	return http.HandlerFunc(func(out http.ResponseWriter, r *http.Request) {
		id := r.Header.Get("X-Request-ID")
		if !httpx.IsUUID(id) {
			id = httpx.UUID()
		}
		r = r.WithContext(httpx.WithID(r.Context(), id))
		w := &recorder{out, 200}
		w.Header().Set("X-Request-ID", id)
		w.Header().Set("X-Service-Version", s.C.Version)
		_, pattern := mux.Handler(r)
		_, route, _ := strings.Cut(pattern, " ")
		if route == "" {
			route = "unmatched"
		}
		start := time.Now()
		defer func() {
			if recover() != nil {
				httpx.Failure(w, r, httpx.P(500, "internal-error", "Unexpected error."))
			}
			elapsed := time.Since(start)
			if route != "/metrics" {
				metrics.Requests.WithLabelValues(s.C.Service, r.Method, route, strconv.Itoa(w.status)).Inc()
				metrics.Duration.WithLabelValues(s.C.Service, r.Method, route).Observe(elapsed.Seconds())
			}
			args := []any{"request_id", id, "method", r.Method, "route", route, "status", w.status, "duration_ms", elapsed.Milliseconds()}
			if route == "/healthz" || route == "/readyz" || route == "/version" || route == "/metrics" {
				s.Log.Debug("Request completed", args...)
			} else {
				s.Log.Info("Request completed", args...)
			}
		}()
		if route == "unmatched" {
			httpx.Failure(w, r, httpx.P(404, "not-found", "Route not found."))
			return
		}
		if strings.HasPrefix(route, "/api/") && rand.Float64() < s.C.Fault {
			metrics.Fault.Inc()
			httpx.Failure(w, r, httpx.P(500, "fault-injected", "A configured fault was injected."))
			return
		}
		mux.ServeHTTP(w, r)
	})
}
func (a *API) business(w http.ResponseWriter, r *http.Request) {
	s := a.Service
	ctx := r.Context()
	claims, e := a.Keys.Verify(ctx, r.Header.Get("Authorization"))
	if e != nil {
		httpx.Failure(w, r, httpx.P(401, "unauthorized", "A valid bearer token is required."))
		return
	}
	admin := claims.Role == "admin"
	adminList := strings.Contains(r.URL.Path, "/admin/")
	if adminList && !admin {
		httpx.Failure(w, r, httpx.P(403, "forbidden", "Administrator access required."))
		return
	}
	pnr := r.PathValue("pnr")
	status := 200
	var result any
	var issue *httpx.Problem
	key := r.Header.Get("Idempotency-Key")
	if r.Method == "POST" && !strings.HasSuffix(r.URL.Path, "/cancel") {
		if ok, _ := regexp.MatchString(`^[a-zA-Z0-9-]{8,64}$`, key); !ok {
			httpx.Failure(w, r, httpx.Invalid("Idempotency-Key"))
			return
		}
	}
	switch {
	case r.Method == "GET" && pnr == "":
		q := r.URL.Query()
		page, size := 1, 20
		if q.Has("page") {
			page, _ = strconv.Atoi(q.Get("page"))
		}
		if q.Has("size") {
			size, _ = strconv.Atoi(q.Get("size"))
		}
		if page < 1 || size < 1 || size > 100 {
			httpx.Failure(w, r, httpx.Invalid("page/size"))
			return
		}
		f := booking.Filters{User: claims.Subject, Status: q.Get("status"), Page: page, Size: size}
		if f.Status != "" && f.Status != "HELD" && f.Status != "CONFIRMED" && f.Status != "CANCELLED" && f.Status != "EXPIRED" {
			httpx.Failure(w, r, httpx.Invalid("status"))
			return
		}
		if adminList {
			f.Admin = true
			f.User = ""
			f.PNR = q.Get("pnr")
			f.Date = q.Get("date")
			f.Flight = q.Get("flight_no")
			if f.Date != "" {
				if _, e := time.Parse("2006-01-02", f.Date); e != nil {
					httpx.Failure(w, r, httpx.Invalid("date"))
					return
				}
			}
		}
		result, issue = s.List(ctx, f)
	case r.Method == "GET":
		var b booking.Booking
		b, issue = s.Get(ctx, pnr, claims.Subject, admin)
		result = booking.View(b, admin)
	case pnr == "":
		var in booking.Input
		if json.NewDecoder(http.MaxBytesReader(w, r.Body, 16384)).Decode(&in) != nil {
			issue = httpx.Invalid("body")
		} else {
			var b booking.Booking
			b, status, issue = s.Create(ctx, claims.Subject, key, in)
			result = booking.View(b, admin)
		}
	default:
		action := "cancel"
		var card booking.Card
		if strings.HasSuffix(r.URL.Path, "/pay") {
			action = "pay"
			if json.NewDecoder(http.MaxBytesReader(w, r.Body, 16384)).Decode(&card) != nil {
				httpx.Failure(w, r, httpx.Invalid("body"))
				return
			}
		}
		var b booking.Booking
		b, issue = s.Action(ctx, pnr, claims.Subject, admin, action, key, card)
		result = booking.View(b, admin)
	}
	if issue != nil {
		httpx.Failure(w, r, issue)
		return
	}
	httpx.JSON(w, status, result)
}
