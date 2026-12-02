package auth

import (
	"context"
	"crypto/rsa"
	"encoding/base64"
	"encoding/json"
	"flynest/booking/internal/httpx"
	"fmt"
	"github.com/golang-jwt/jwt/v5"
	"math/big"
	"net/http"
	"strings"
	"sync"
	"time"
)

type Keys struct {
	URL, Issuer, Audience string
	mu                    sync.RWMutex
	keys                  map[string]*rsa.PublicKey
	updated               time.Time
}
type Claims struct {
	Role string `json:"role"`
	jwt.RegisteredClaims
}

func (k *Keys) Refresh(ctx context.Context) error {
	req, e := http.NewRequestWithContext(ctx, "GET", k.URL, nil)
	if e != nil {
		return e
	}
	req.Header.Set("X-Request-ID", httpx.ID(ctx))
	res, e := (&http.Client{Timeout: 2 * time.Second}).Do(req)
	if e != nil {
		return e
	}
	defer res.Body.Close()
	if res.StatusCode != 200 {
		return fmt.Errorf("JWKS unavailable")
	}
	var doc struct {
		Keys []struct{ Kid, Kty, Alg, N, E string }
	}
	if e = json.NewDecoder(res.Body).Decode(&doc); e != nil {
		return e
	}
	keys := map[string]*rsa.PublicKey{}
	for _, j := range doc.Keys {
		n, e1 := base64.RawURLEncoding.DecodeString(j.N)
		b, e2 := base64.RawURLEncoding.DecodeString(j.E)
		if e1 == nil && e2 == nil && j.Kty == "RSA" && j.Alg == "RS256" {
			keys[j.Kid] = &rsa.PublicKey{N: new(big.Int).SetBytes(n), E: int(new(big.Int).SetBytes(b).Int64())}
		}
	}
	if len(keys) == 0 {
		return fmt.Errorf("empty JWKS")
	}
	k.mu.Lock()
	k.keys = keys
	k.updated = time.Now()
	k.mu.Unlock()
	return nil
}
func (k *Keys) Run(ctx context.Context) {
	for {
		delay := 10 * time.Minute
		if k.Refresh(ctx) != nil {
			delay = 5 * time.Second
		}
		select {
		case <-ctx.Done():
			return
		case <-time.After(delay):
		}
	}
}
func (k *Keys) Ready() bool { k.mu.RLock(); defer k.mu.RUnlock(); return len(k.keys) > 0 }
func (k *Keys) Verify(ctx context.Context, header string) (Claims, error) {
	var c Claims
	parts := strings.Fields(header)
	if len(parts) != 2 || !strings.EqualFold(parts[0], "Bearer") {
		return c, fmt.Errorf("missing token")
	}
	_, e := jwt.ParseWithClaims(parts[1], &c, func(t *jwt.Token) (any, error) {
		kid, _ := t.Header["kid"].(string)
		k.mu.RLock()
		key := k.keys[kid]
		stale := time.Since(k.updated) > 10*time.Minute
		k.mu.RUnlock()
		if key == nil || stale {
			if e := k.Refresh(ctx); e != nil {
				return nil, e
			}
			k.mu.RLock()
			key = k.keys[kid]
			k.mu.RUnlock()
		}
		if key == nil {
			return nil, fmt.Errorf("unknown key")
		}
		return key, nil
	}, jwt.WithValidMethods([]string{"RS256"}), jwt.WithIssuer(k.Issuer), jwt.WithAudience(k.Audience), jwt.WithExpirationRequired(), jwt.WithLeeway(30*time.Second))
	if e != nil || !httpx.IsUUID(c.Subject) || (c.Role != "admin" && c.Role != "customer") {
		return c, fmt.Errorf("invalid token")
	}
	return c, nil
}
