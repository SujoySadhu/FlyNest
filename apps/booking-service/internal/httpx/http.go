package httpx

import (
	"context"
	"crypto/rand"
	"encoding/json"
	"flynest/booking/internal/config"
	"fmt"
	"log/slog"
	"net/http"
	"os"
	"regexp"
	"strings"
	"time"
)

type ctxKey struct{}

func UUID() string {
	var b [16]byte
	if _, e := rand.Read(b[:]); e != nil {
		panic(e)
	}
	b[6] = b[6]&15 | 64
	b[8] = b[8]&63 | 128
	return fmt.Sprintf("%x-%x-%x-%x-%x", b[:4], b[4:6], b[6:8], b[8:10], b[10:])
}
func IsUUID(v string) bool {
	ok, _ := regexp.MatchString("^[a-fA-F0-9]{8}-[a-fA-F0-9]{4}-[a-fA-F0-9]{4}-[a-fA-F0-9]{4}-[a-fA-F0-9]{12}$", v)
	return ok
}
func WithID(ctx context.Context, id string) context.Context {
	return context.WithValue(ctx, ctxKey{}, id)
}
func ID(ctx context.Context) string {
	if id, ok := ctx.Value(ctxKey{}).(string); ok {
		return id
	}
	return UUID()
}
func Logger(c config.Config) *slog.Logger {
	var level slog.Level
	_ = level.UnmarshalText([]byte(c.Level))
	return slog.New(slog.NewJSONHandler(os.Stdout, &slog.HandlerOptions{Level: level, ReplaceAttr: func(_ []string, a slog.Attr) slog.Attr {
		switch a.Key {
		case slog.TimeKey:
			return slog.String("timestamp", a.Value.Time().UTC().Format(time.RFC3339Nano))
		case slog.MessageKey:
			a.Key = "message"
		case slog.LevelKey:
			return slog.String("level", strings.ToLower(a.Value.String()))
		}
		return a
	}})).With("service", c.Service, "version", c.Version)
}

type Field struct {
	Field   string `json:"field"`
	Message string `json:"message"`
}
type Problem struct {
	Status int     `json:"status"`
	Kind   string  `json:"-"`
	Detail string  `json:"detail"`
	Fields []Field `json:"errors,omitempty"`
}

func (e *Problem) Error() string { return e.Kind }
func P(code int, kind, detail string) *Problem {
	return &Problem{Status: code, Kind: kind, Detail: detail}
}
func Invalid(field string) *Problem {
	return &Problem{Status: 400, Kind: "validation-error", Detail: "Invalid request.", Fields: []Field{{field, "invalid or missing value"}}}
}
func JSON(w http.ResponseWriter, status int, data any) {
	if w.Header().Get("Content-Type") == "" {
		w.Header().Set("Content-Type", "application/json")
	}
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(data)
}
func Failure(w http.ResponseWriter, r *http.Request, p *Problem) {
	m := map[string]any{"type": "https://flynest.example/problems/" + p.Kind, "title": strings.ToUpper(p.Kind[:1]) + strings.ReplaceAll(p.Kind[1:], "-", " "), "status": p.Status, "detail": p.Detail, "instance": r.URL.Path, "request_id": ID(r.Context())}
	if p.Fields != nil {
		m["errors"] = p.Fields
	}
	w.Header().Set("Content-Type", "application/problem+json")
	JSON(w, p.Status, m)
}
