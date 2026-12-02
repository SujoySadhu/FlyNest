package booking

import (
	"context"
	"errors"
	"flynest/booking/internal/config"
	"flynest/booking/internal/httpx"
	"fmt"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgxpool"
	"time"
)

type DB interface {
	QueryRow(context.Context, string, ...any) pgx.Row
	Query(context.Context, string, ...any) (pgx.Rows, error)
	Exec(context.Context, string, ...any) (pgconn.CommandTag, error)
}

func Open(ctx context.Context, url string) (*pgxpool.Pool, error) {
	c, e := pgxpool.ParseConfig(url)
	if e != nil {
		return nil, e
	}
	c.MaxConns = 10
	c.MinConns = 1
	c.ConnConfig.RuntimeParams["statement_timeout"] = "5000"
	c.ConnConfig.RuntimeParams["timezone"] = "UTC"
	return pgxpool.NewWithConfig(ctx, c)
}

const columns = `id::text,user_id::text,payment_id::text,pnr,status,flight_id::text,flight_no,origin,destination,departs_at,arrives_at,fare_class,seats,unit_fare_bdt::text,total_bdt::text,currency,contact_email,hold_expires_at,payment_ref,refund_bdt::text,created_at,confirmed_at,cancelled_at,expired_at`

func load(ctx context.Context, q DB, c config.Config, where string, args ...any) (Booking, error) {
	var b Booking
	e := q.QueryRow(ctx, "SELECT "+columns+" FROM bookings WHERE "+where, args...).Scan(&b.ID, &b.User, &b.PID, &b.PNR, &b.Status, &b.Flight.ID, &b.Flight.Number, &b.Flight.Origin, &b.Flight.Destination, &b.Flight.Dep, &b.Flight.Arr, &b.Class, &b.Seats, &b.Unit, &b.Total, &b.Currency, &b.Email, &b.Expires, &b.Ref, &b.Refund, &b.Created, &b.Confirmed, &b.Cancelled, &b.Expired)
	if e != nil {
		return b, e
	}
	rows, e := q.Query(ctx, "SELECT seq,full_name,to_char(date_of_birth,'YYYY-MM-DD'),phone,coalesce(seat_number,'') FROM passengers WHERE booking_id=$1 ORDER BY seq", b.ID)
	if e != nil {
		return b, e
	}
	defer rows.Close()
	for rows.Next() {
		var p Passenger
		if e = rows.Scan(&p.Seq, &p.Name, &p.DOB, &p.Phone, &p.Seat); e != nil {
			return b, e
		}
		b.Passengers = append(b.Passengers, p)
	}
	if b.Status == "CONFIRMED" {
		t, _ := Poisha(b.Total)
		fee, _ := Poisha(c.Fee)
		preview := Money(Refund(t, fee, time.Until(b.Flight.Dep), c.Cutoff))
		b.Preview = &preview
	}
	return b, rows.Err()
}
func dbProblem(e error) *httpx.Problem {
	if errors.Is(e, pgx.ErrNoRows) {
		return httpx.P(404, "not-found", "Booking not found.")
	}
	return httpx.P(500, "internal-error", "Booking operation failed.")
}

type Filters struct {
	User, PNR, Status, Flight, Date string
	Page, Size                      int
	Admin                           bool
}

func (s *Service) List(ctx context.Context, f Filters) (map[string]any, *httpx.Problem) {
	where := "true"
	args := []any{}
	for _, pair := range [][2]string{{"user_id", f.User}, {"pnr", f.PNR}, {"status", f.Status}, {"flight_no", f.Flight}, {"(departs_at AT TIME ZONE 'Asia/Dhaka')::date", f.Date}} {
		if pair[1] != "" {
			args = append(args, pair[1])
			where += fmt.Sprintf(" AND %s=$%d", pair[0], len(args))
		}
	}
	var total int
	if e := s.DB.QueryRow(ctx, "SELECT count(*) FROM bookings WHERE "+where, args...).Scan(&total); e != nil {
		return nil, dbProblem(e)
	}
	args = append(args, f.Size, (f.Page-1)*f.Size)
	rows, e := s.DB.Query(ctx, "SELECT pnr FROM bookings WHERE "+where+fmt.Sprintf(" ORDER BY created_at DESC,id LIMIT $%d OFFSET $%d", len(args)-1, len(args)), args...)
	if e != nil {
		return nil, dbProblem(e)
	}
	pnrs, e := pgx.CollectRows(rows, pgx.RowTo[string])
	if e != nil {
		return nil, dbProblem(e)
	}
	items := []any{}
	for _, pnr := range pnrs {
		b, e := load(ctx, s.DB, s.C, "pnr=$1", pnr)
		if e != nil {
			return nil, dbProblem(e)
		}
		if issue := s.restoreSeatSnapshot(ctx, s.DB, &b); issue != nil {
			return nil, issue
		}
		items = append(items, View(b, f.Admin))
	}
	return map[string]any{"items": items, "total": total, "page": f.Page, "size": f.Size}, nil
}
func View(b Booking, admin bool) any {
	if admin {
		return struct {
			Booking
			ID   string `json:"booking_id"`
			User string `json:"user_id"`
		}{b, b.ID, b.User}
	}
	return b
}
