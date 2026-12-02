package clients

import (
	"bytes"
	"context"
	"encoding/json"
	"flynest/booking/internal/httpx"
	"flynest/booking/internal/metrics"
	"io"
	"math/rand/v2"
	"net/http"
	"strings"
	"time"
)

type Clients struct{ Flight, Payment, Token string }

func (c Clients) Call(ctx context.Context, target, path, key string, body, out any) *httpx.Problem {
	start := time.Now()
	defer func() { metrics.Upstream.WithLabelValues(target).Observe(time.Since(start).Seconds()) }()
	base, timeout := c.Flight, 2*time.Second
	if target == "payment" {
		base, timeout = c.Payment, 3*time.Second
	}
	method := "GET"
	var payload []byte
	if body != nil {
		method = "POST"
		var err error
		payload, err = json.Marshal(body)
		if err != nil {
			return httpx.P(500, "internal-error", "Could not encode upstream request.")
		}
	}
	attempts := 1
	if method == "GET" || key != "" {
		attempts = 3
	}
	for attempt := 0; attempt < attempts; attempt++ {
		if attempt > 0 {
			delay := []time.Duration{200, 600}[attempt-1] + time.Duration(rand.IntN(101))
			select {
			case <-ctx.Done():
				return httpx.P(503, "upstream-unavailable", "Dependency unavailable.")
			case <-time.After(delay * time.Millisecond):
			}
		}
		req, e := http.NewRequestWithContext(ctx, method, strings.TrimRight(base, "/")+path, bytes.NewReader(payload))
		if e != nil {
			break
		}
		req.Header.Set("Content-Type", "application/json")
		req.Header.Set("X-Request-ID", httpx.ID(ctx))
		req.Header.Set("X-Internal-Token", c.Token)
		if key != "" {
			req.Header.Set("Idempotency-Key", key)
		}
		res, e := (&http.Client{Timeout: timeout}).Do(req)
		if e != nil {
			continue
		}
		raw, readErr := io.ReadAll(io.LimitReader(res.Body, 1<<20))
		res.Body.Close()
		if readErr != nil {
			continue
		}
		if res.StatusCode >= 200 && res.StatusCode < 300 {
			if out == nil || json.Unmarshal(raw, out) == nil {
				return nil
			}
			break
		}
		if res.StatusCode == 502 || res.StatusCode == 503 || res.StatusCode == 504 {
			continue
		}
		var p struct {
			Type, Detail string
			Errors       []httpx.Field
		}
		if json.Unmarshal(raw, &p) == nil && strings.HasPrefix(p.Type, "https://flynest.example/problems/") {
			return &httpx.Problem{Status: res.StatusCode, Kind: strings.TrimPrefix(p.Type, "https://flynest.example/problems/"), Detail: p.Detail, Fields: p.Errors}
		}
		break
	}
	return httpx.P(503, "upstream-unavailable", "The upstream service did not respond.")
}
