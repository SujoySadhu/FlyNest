package booking

import (
	"context"
	"encoding/json"
	"flynest/booking/internal/config"
	"flynest/booking/internal/httpx"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"strings"
	"testing"
	"time"
)

type fixtureRows struct{ pgx.Rows }

func (fixtureRows) Next() bool { return false }
func (fixtureRows) Close()     {}
func (fixtureRows) Err() error { return nil }

type fixtureRow struct{ b Booking }

func (r fixtureRow) Scan(d ...any) error {
	b := r.b
	*d[0].(*string) = b.ID
	*d[1].(*string) = b.User
	*d[3].(*string) = b.PNR
	*d[4].(*string) = b.Status
	*d[9].(*time.Time) = b.Flight.Dep
	*d[14].(*string) = b.Total
	*d[17].(*time.Time) = b.Expires
	return nil
}

type fixtureTx struct {
	pgx.Tx
	b       Booking
	updates int
}

func (t *fixtureTx) QueryRow(context.Context, string, ...any) pgx.Row { return fixtureRow{t.b} }
func (t *fixtureTx) Query(context.Context, string, ...any) (pgx.Rows, error) {
	return fixtureRows{}, nil
}
func (t *fixtureTx) Exec(_ context.Context, sql string, _ ...any) (pgconn.CommandTag, error) {
	if strings.HasPrefix(sql, "UPDATE bookings") {
		t.updates++
	}
	return pgconn.NewCommandTag("UPDATE 0"), nil
}
func (t *fixtureTx) Rollback(context.Context) error { return nil }
func (t *fixtureTx) Commit(context.Context) error   { return nil }

type fixturePool struct{ *fixtureTx }

func (p fixturePool) Begin(context.Context) (pgx.Tx, error) { return p.fixtureTx, nil }
func (p fixturePool) Ping(context.Context) error            { return nil }

type upstream struct {
	paths []string
	down  bool
}

func (u *upstream) Call(_ context.Context, target, path, key string, body, out any) *httpx.Problem {
	u.paths = append(u.paths, path)
	if u.down {
		return httpx.P(503, "upstream-unavailable", "Unavailable")
	}
	if path == "/internal/v1/payments" {
		_ = json.Unmarshal([]byte(`{"status":"APPROVED","payment_id":"test-payment","payment_ref":"PAY-TEST"}`), out)
	}
	if strings.HasSuffix(path, "/seats") {
		_ = json.Unmarshal([]byte(`{"seat_numbers":["4F","4A"]}`), out)
	}
	return nil
}
func TestLegacySeatSnapshot(t *testing.T) {
	s, tx, upstream := fixture()
	b := tx.b
	b.Passengers = []Passenger{{Seq: 1}, {Seq: 2}}
	for attempt := 0; attempt < 2; attempt++ {
		if p := s.restoreSeatSnapshot(context.Background(), tx, &b); p != nil {
			t.Fatal(p)
		}
	}
	if b.Passengers[0].Seat != "4F" || b.Passengers[1].Seat != "4A" || len(upstream.paths) != 1 {
		t.Fatal("legacy allocation was lost or looked up twice")
	}
}
func fixture() (*Service, *fixtureTx, *upstream) {
	b := Booking{ID: httpx.UUID(), User: httpx.UUID(), PNR: "FNAB23", Status: "HELD", Total: "5000.00", Expires: time.Now().Add(time.Minute), Flight: Flight{Dep: time.Now().Add(48 * time.Hour)}}
	tx := &fixtureTx{b: b}
	u := &upstream{}
	return &Service{C: config.Config{Fee: "500.00"}, DB: fixturePool{tx}, Clients: u}, tx, u
}
func TestIdempotentCreate(t *testing.T) {
	s, tx, u := fixture()
	b, code, p := s.Create(context.Background(), tx.b.User, "test-key", Input{Flight: httpx.UUID(), Class: "ECONOMY", Email: "test@example.com", Passengers: []Passenger{{Name: "Test Passenger", DOB: "1995-04-12", Phone: "+8801712345678"}}})
	if p != nil || code != 200 || b.PNR != tx.b.PNR || len(u.paths) != 0 {
		t.Fatal("did not replay booking")
	}
}
func TestOwnership(t *testing.T) {
	s, tx, _ := fixture()
	_, p := s.Get(context.Background(), tx.b.PNR, httpx.UUID(), false)
	if p == nil || p.Status != 404 {
		t.Fatal("ownership")
	}
}
func TestLatePaymentRefund(t *testing.T) {
	s, tx, u := fixture()
	_, p := s.Action(context.Background(), tx.b.PNR, tx.b.User, false, "pay", "test-key", Card{})
	if p == nil || p.Kind != "hold-expired" || len(u.paths) != 2 || u.paths[1] != "/internal/v1/refunds" {
		t.Fatal("late payment not refunded")
	}
}
func TestTimeoutKeepsHeld(t *testing.T) {
	s, tx, u := fixture()
	u.down = true
	_, p := s.Action(context.Background(), tx.b.PNR, tx.b.User, false, "pay", "test-key", Card{})
	if p == nil || p.Status != 503 || tx.updates != 0 {
		t.Fatal("payment timeout changed booking")
	}
}
