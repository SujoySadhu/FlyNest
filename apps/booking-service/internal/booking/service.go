package booking

import (
	"context"
	"errors"
	"flynest/booking/internal/config"
	"flynest/booking/internal/httpx"
	"flynest/booking/internal/metrics"
	"github.com/jackc/pgx/v5"
	"log/slog"
	"time"
)

type Caller interface {
	Call(context.Context, string, string, string, any, any) *httpx.Problem
}
type Publisher interface {
	Publish(context.Context, string, Booking)
}
type Pool interface {
	DB
	Begin(context.Context) (pgx.Tx, error)
	Ping(context.Context) error
}
type Service struct {
	DB      Pool
	C       config.Config
	Clients Caller
	Events  Publisher
	Log     *slog.Logger
}

func (s *Service) Get(ctx context.Context, pnr, user string, admin bool) (Booking, *httpx.Problem) {
	b, e := load(ctx, s.DB, s.C, "pnr=$1", pnr)
	if e != nil {
		return b, dbProblem(e)
	}
	if !admin && b.User != user {
		return Booking{}, dbProblem(pgx.ErrNoRows)
	}
	if issue := s.restoreSeatSnapshot(ctx, s.DB, &b); issue != nil {
		return Booking{}, issue
	}
	return b, nil
}

// Bookings created before numbered seats obtain their passenger snapshot from the original hold.
func (s *Service) restoreSeatSnapshot(ctx context.Context, db DB, b *Booking) *httpx.Problem {
	if len(b.Passengers) == 0 || b.Passengers[0].Seat != "" || (b.Status != "HELD" && b.Status != "CONFIRMED") {
		return nil
	}
	var assignment struct {
		Numbers []string `json:"seat_numbers"`
	}
	if issue := s.Clients.Call(ctx, "flight", "/internal/v1/holds/"+b.ID+"/seats", "", nil, &assignment); issue != nil {
		return issue
	}
	if len(assignment.Numbers) != len(b.Passengers) {
		return httpx.P(503, "upstream-unavailable", "Seat assignments are unavailable.")
	}
	_, err := db.Exec(ctx, `UPDATE passengers p SET seat_number=a.number
		FROM unnest($2::text[]) WITH ORDINALITY a(number,seq)
		WHERE p.booking_id=$1 AND p.seq=a.seq AND p.seat_number IS NULL`, b.ID, assignment.Numbers)
	if err != nil {
		return dbProblem(err)
	}
	for i := range b.Passengers {
		b.Passengers[i].Seat = assignment.Numbers[i]
	}
	return nil
}
func (s *Service) release(ctx context.Context, id string) *httpx.Problem {
	return s.Clients.Call(ctx, "flight", "/internal/v1/holds/"+id+"/release", id, map[string]any{}, nil)
}
func (s *Service) Create(ctx context.Context, user, key string, in Input) (Booking, int, *httpx.Problem) {
	var empty Booking
	if p := in.Validate(time.Now()); p != nil {
		return empty, 0, p
	}
	tx, e := s.DB.Begin(ctx)
	if e != nil {
		return empty, 0, dbProblem(e)
	}
	defer tx.Rollback(ctx)
	if _, e = tx.Exec(ctx, "SELECT pg_advisory_xact_lock(hashtextextended($1,0))", user+":"+key); e != nil {
		return empty, 0, dbProblem(e)
	}
	old, e := load(ctx, tx, s.C, "user_id=$1 AND idempotency_key=$2", user, key)
	if e == nil {
		if issue := s.restoreSeatSnapshot(ctx, tx, &old); issue != nil {
			return empty, 0, issue
		}
		if err := tx.Commit(ctx); err != nil {
			return empty, 0, dbProblem(err)
		}
		return old, 200, nil
	}
	if !errors.Is(e, pgx.ErrNoRows) {
		return empty, 0, dbProblem(e)
	}
	id := httpx.UUID()
	var held struct {
		Flight
		Unit    string   `json:"unit_fare_bdt"`
		Numbers []string `json:"seat_numbers"`
	}
	n := len(in.Passengers)
	request := map[string]any{"booking_id": id, "flight_id": in.Flight, "fare_class": in.Class, "seats": n}
	if in.Passengers[0].Seat != "" {
		numbers := make([]string, n)
		for i, passenger := range in.Passengers {
			numbers[i] = passenger.Seat
		}
		request["seat_numbers"] = numbers
	}
	if p := s.Clients.Call(ctx, "flight", "/internal/v1/holds", id, request, &held); p != nil {
		if p.Kind == "sold-out" {
			metrics.Bookings.WithLabelValues("sold_out").Inc()
		} else if p.Kind == "flight-not-bookable" {
			metrics.Bookings.WithLabelValues("not_bookable").Inc()
		}
		return empty, 0, p
	}
	releaseOnFailure := true
	defer func() {
		if releaseOnFailure {
			clean, cancel := context.WithTimeout(httpx.WithID(context.Background(), httpx.ID(ctx)), 10*time.Second)
			defer cancel()
			if s.release(clean, id) != nil {
				metrics.Orphans.Inc()
				s.Log.Error("Seat hold needs reconciliation", "request_id", httpx.ID(ctx), "booking_id", id, "orphan_hold", true)
			}
		}
	}()
	if len(held.Numbers) != n {
		return empty, 0, httpx.P(503, "upstream-unavailable", "Seat assignments are unavailable.")
	}
	cents, e := Poisha(held.Unit)
	if e != nil {
		return empty, 0, dbProblem(e)
	}
	var inserted bool
	for attempt := 0; attempt < 5; attempt++ {
		tag, e := tx.Exec(ctx, `INSERT INTO bookings(id,pnr,user_id,contact_email,flight_id,flight_no,origin,destination,departs_at,arrives_at,fare_class,seats,unit_fare_bdt,total_bdt,status,hold_expires_at,idempotency_key) VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14,'HELD',clock_timestamp()+$15*interval '1 second',$16) ON CONFLICT(pnr) DO NOTHING`, id, PNR(), user, in.Email, in.Flight, held.Number, held.Origin, held.Destination, held.Dep, held.Arr, in.Class, n, held.Unit, Money(cents*int64(n)), int(s.C.Hold.Seconds()), key)
		if e != nil {
			return empty, 0, dbProblem(e)
		}
		if tag.RowsAffected() == 1 {
			inserted = true
			break
		}
	}
	if !inserted {
		return empty, 0, httpx.P(500, "internal-error", "Could not allocate a booking reference.")
	}
	for i, p := range in.Passengers {
		_, e = tx.Exec(ctx, "INSERT INTO passengers(booking_id,seq,full_name,date_of_birth,phone,seat_number) VALUES($1,$2,$3,$4,$5,$6)", id, i+1, p.Name, p.DOB, p.Phone, held.Numbers[i])
		if e != nil {
			return empty, 0, dbProblem(e)
		}
	}
	b, e := load(ctx, tx, s.C, "id=$1", id)
	if e != nil {
		return empty, 0, dbProblem(e)
	}
	if e = tx.Commit(ctx); e != nil {
		return empty, 0, dbProblem(e)
	}
	releaseOnFailure = false
	metrics.Bookings.WithLabelValues("held").Inc()
	return b, 201, nil
}

type Card struct {
	Number string `json:"card_number"`
	Month  int    `json:"expiry_month"`
	Year   int    `json:"expiry_year"`
	CVC    string `json:"cvc"`
	Name   string `json:"cardholder_name"`
}

func (s *Service) refund(ctx context.Context, id, key, amount, reason string) (string, *httpx.Problem) {
	var out struct {
		Ref string `json:"refund_ref"`
	}
	p := s.Clients.Call(ctx, "payment", "/internal/v1/refunds", key, map[string]string{"payment_id": id, "amount_bdt": amount, "reason": reason}, &out)
	if p != nil {
		return "", httpx.P(503, "upstream-unavailable", "Refund service unavailable.")
	}
	metrics.Refunds.WithLabelValues(reason).Inc()
	n, _ := Poisha(amount)
	metrics.RefundAmount.Add(float64(n) / 100)
	return out.Ref, nil
}
func (s *Service) Action(ctx context.Context, pnr, user string, admin bool, action, key string, card Card) (Booking, *httpx.Problem) {
	var zero Booking
	tx, e := s.DB.Begin(ctx)
	if e != nil {
		return zero, dbProblem(e)
	}
	defer tx.Rollback(ctx)
	// Serialize customer actions, but allow the expiry job to claim the row while a payment is in flight.
	if _, e = tx.Exec(ctx, "SELECT pg_advisory_xact_lock(hashtextextended($1,0))", pnr); e != nil {
		return zero, dbProblem(e)
	}
	b, e := load(ctx, tx, s.C, "pnr=$1", pnr)
	if e != nil {
		return zero, dbProblem(e)
	}
	if !admin && b.User != user {
		return zero, dbProblem(pgx.ErrNoRows)
	}
	repeat, p := Gate(b, action, time.Now())
	if p == nil {
		if issue := s.restoreSeatSnapshot(ctx, tx, &b); issue != nil {
			return zero, issue
		}
	}
	if p != nil || repeat {
		return b, p
	}
	if action == "pay" {
		var pay struct {
			Status string
			Reason string `json:"decline_reason"`
			PID    string `json:"payment_id"`
			Ref    string `json:"payment_ref"`
		}
		p = s.Clients.Call(ctx, "payment", "/internal/v1/payments", "pay:"+b.ID+":"+key, map[string]any{"booking_id": b.ID, "amount_bdt": b.Total, "currency": "BDT", "card": map[string]any{"number": card.Number, "expiry_month": card.Month, "expiry_year": card.Year, "cvc": card.CVC, "holder_name": card.Name}}, &pay)
		if p != nil {
			if p.Status == 503 {
				metrics.Payments.WithLabelValues("unavailable").Inc()
			}
			return zero, p
		}
		if pay.Status == "DECLINED" {
			metrics.Payments.WithLabelValues("declined").Inc()
			return zero, httpx.P(402, "payment-declined", pay.Reason)
		}
		if pay.Status != "APPROVED" {
			return zero, httpx.P(409, "conflict", "Payment is no longer available.")
		}
		tag, e := tx.Exec(ctx, "UPDATE bookings SET status='CONFIRMED',payment_id=$1,payment_ref=$2,confirmed_at=clock_timestamp() WHERE id=$3 AND status='HELD' AND hold_expires_at>clock_timestamp()", pay.PID, pay.Ref, b.ID)
		if e != nil {
			return zero, dbProblem(e)
		}
		if tag.RowsAffected() == 0 {
			_, p = s.refund(ctx, pay.PID, "refund:expired:"+pay.PID, b.Total, "HOLD_EXPIRED")
			if p != nil {
				return zero, p
			}
			metrics.Payments.WithLabelValues("late_refunded").Inc()
			return zero, httpx.P(409, "hold-expired", "Your hold ended before payment completed; the payment was refunded.")
		}
		metrics.Payments.WithLabelValues("approved").Inc()
	} else {
		total, _ := Poisha(b.Total)
		fee, _ := Poisha(s.C.Fee)
		n := Refund(total, fee, time.Until(b.Flight.Dep), s.C.Cutoff)
		var ref *string
		if n > 0 {
			r, p := s.refund(ctx, *b.PID, "refund:cancel:"+b.ID, Money(n), "CUSTOMER_CANCELLATION")
			if p != nil {
				return zero, p
			}
			ref = &r
		}
		tag, e := tx.Exec(ctx, "UPDATE bookings SET status='CANCELLED',cancelled_at=clock_timestamp(),refund_bdt=$1,refund_ref=$2 WHERE id=$3 AND status='CONFIRMED' AND departs_at>clock_timestamp()", Money(n), ref, b.ID)
		if e != nil {
			return zero, dbProblem(e)
		}
		if tag.RowsAffected() == 0 {
			return zero, httpx.P(409, "conflict", "This booking cannot be cancelled.")
		}
	}
	b, e = load(ctx, tx, s.C, "id=$1", b.ID)
	if e != nil {
		return zero, dbProblem(e)
	}
	if e = tx.Commit(ctx); e != nil {
		return zero, dbProblem(e)
	}
	event := "booking.confirmed"
	metric := "confirmed"
	if action == "cancel" {
		event = "booking.cancelled"
		metric = "cancelled"
		s.reconcile(ctx, b.ID)
	}
	metrics.Bookings.WithLabelValues(metric).Inc()
	s.Events.Publish(ctx, event, b)
	return b, nil
}
func (s *Service) reconcile(ctx context.Context, id string) bool {
	if s.release(ctx, id) != nil {
		return false
	}
	_, e := s.DB.Exec(ctx, "UPDATE bookings SET seats_released=true WHERE id=$1 AND status IN ('CANCELLED','EXPIRED') AND seats_released=false", id)
	return e == nil
}
func (s *Service) Expire(ctx context.Context) error {
	start := time.Now()
	rows, e := s.DB.Query(ctx, `WITH due AS (SELECT id FROM bookings WHERE status='HELD' AND hold_expires_at<=now() ORDER BY hold_expires_at LIMIT $1 FOR UPDATE SKIP LOCKED) UPDATE bookings SET status='EXPIRED',expired_at=now() WHERE id IN (SELECT id FROM due) AND status='HELD' RETURNING id::text`, s.C.Batch)
	if e != nil {
		return e
	}
	ids, e := pgx.CollectRows(rows, pgx.RowTo[string])
	if e != nil {
		return e
	}
	for _, id := range ids {
		b, e := load(ctx, s.DB, s.C, "id=$1", id)
		if e != nil {
			return e
		}
		s.Events.Publish(ctx, "booking.expired", b)
	}
	rows, e = s.DB.Query(ctx, "SELECT id::text FROM bookings WHERE status IN ('EXPIRED','CANCELLED') AND NOT seats_released ORDER BY updated_at LIMIT $1", s.C.Batch)
	if e != nil {
		return e
	}
	pending, e := pgx.CollectRows(rows, pgx.RowTo[string])
	if e != nil {
		return e
	}
	released := 0
	for _, id := range pending {
		if s.reconcile(ctx, id) {
			released++
		}
	}
	s.Log.Info("Expiry batch finished", "request_id", httpx.ID(ctx), "expired", len(ids), "released", released, "failures", len(pending)-released, "duration_ms", time.Since(start).Milliseconds())
	return nil
}
