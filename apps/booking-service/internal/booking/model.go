package booking

import (
	"crypto/rand"
	"flynest/booking/internal/httpx"
	"fmt"
	"math/big"
	"net/mail"
	"regexp"
	"strconv"
	"strings"
	"time"
	"unicode/utf8"
)

type Passenger struct {
	Seq   int    `json:"seq"`
	Name  string `json:"full_name"`
	DOB   string `json:"date_of_birth"`
	Phone string `json:"phone"`
	Seat  string `json:"seat_number,omitempty"`
}
type Input struct {
	Flight     string      `json:"flight_id"`
	Class      string      `json:"fare_class"`
	Email      string      `json:"contact_email"`
	Passengers []Passenger `json:"passengers"`
}
type Flight struct {
	ID          string    `json:"flight_id"`
	Number      string    `json:"flight_no"`
	Origin      string    `json:"origin"`
	Destination string    `json:"destination"`
	Dep         time.Time `json:"departs_at"`
	Arr         time.Time `json:"arrives_at"`
}
type Booking struct {
	ID         string      `json:"-"`
	User       string      `json:"-"`
	PID        *string     `json:"-"`
	PNR        string      `json:"pnr"`
	Status     string      `json:"status"`
	Flight     Flight      `json:"flight"`
	Class      string      `json:"fare_class"`
	Seats      int         `json:"seats"`
	Unit       string      `json:"unit_fare_bdt"`
	Total      string      `json:"total_bdt"`
	Currency   string      `json:"currency"`
	Email      string      `json:"contact_email"`
	Passengers []Passenger `json:"passengers"`
	Expires    time.Time   `json:"hold_expires_at"`
	Ref        *string     `json:"payment_ref"`
	Refund     *string     `json:"refund_bdt"`
	Preview    *string     `json:"refund_preview_bdt"`
	Created    time.Time   `json:"created_at"`
	Confirmed  *time.Time  `json:"confirmed_at"`
	Cancelled  *time.Time  `json:"cancelled_at"`
	Expired    *time.Time  `json:"expired_at"`
}

func PNR() string {
	const chars = "ABCDEFGHJKMNPQRSTUVWXYZ23456789"
	s := "FN"
	for i := 0; i < 4; i++ {
		n, e := rand.Int(rand.Reader, big.NewInt(int64(len(chars))))
		if e != nil {
			panic(e)
		}
		s += string(chars[n.Int64()])
	}
	return s
}
func Poisha(s string) (int64, error) {
	if ok, _ := regexp.MatchString(`^[0-9]{1,10}\.[0-9]{2}$`, s); !ok {
		return 0, fmt.Errorf("invalid money")
	}
	return strconv.ParseInt(strings.ReplaceAll(s, ".", ""), 10, 64)
}
func Money(n int64) string { return fmt.Sprintf("%d.%02d", n/100, n%100) }
func Refund(total, fee int64, remaining, cutoff time.Duration) int64 {
	if remaining <= cutoff || total <= fee {
		return 0
	}
	return total - fee
}
func (i Input) Validate(now time.Time) *httpx.Problem {
	if !httpx.IsUUID(i.Flight) {
		return httpx.Invalid("flight_id")
	}
	if i.Class != "ECONOMY" && i.Class != "BUSINESS" {
		return httpx.Invalid("fare_class")
	}
	email, e := mail.ParseAddress(i.Email)
	if e != nil || email.Address != i.Email {
		return httpx.Invalid("contact_email")
	}
	if len(i.Passengers) < 1 || len(i.Passengers) > 9 {
		return httpx.Invalid("passengers")
	}
	chosen := make(map[string]bool)
	for n, p := range i.Passengers {
		prefix := fmt.Sprintf("passengers[%d].", n)
		if p.Seat != "" {
			valid, _ := regexp.MatchString(`^[1-9][0-9]{0,9}[A-F]$`, p.Seat)
			if !valid || chosen[p.Seat] {
				return httpx.Invalid(prefix + "seat_number")
			}
			chosen[p.Seat] = true
		}
		l := utf8.RuneCountInString(p.Name)
		if l < 2 || l > 80 {
			return httpx.Invalid(prefix + "full_name")
		}
		d, e := time.Parse("2006-01-02", p.DOB)
		if e != nil || d.Year() < 1900 || p.DOB >= now.UTC().Format("2006-01-02") {
			return httpx.Invalid(prefix + "date_of_birth")
		}
		if ok, _ := regexp.MatchString(`^\+8801[3-9][0-9]{8}$`, p.Phone); !ok {
			return httpx.Invalid(prefix + "phone")
		}
	}
	if len(chosen) != 0 && len(chosen) != len(i.Passengers) {
		return httpx.Invalid("passengers.seat_number")
	}
	return nil
}
func Gate(b Booking, action string, now time.Time) (repeat bool, issue *httpx.Problem) {
	if action == "pay" {
		if b.Status == "CONFIRMED" {
			return true, nil
		}
		if b.Status == "EXPIRED" || b.Status == "HELD" && !b.Expires.After(now) {
			return false, httpx.P(409, "hold-expired", "The seat hold has ended.")
		}
		if b.Status == "HELD" {
			return false, nil
		}
	} else {
		if b.Status == "CANCELLED" {
			return true, nil
		}
		if b.Status == "CONFIRMED" && b.Flight.Dep.After(now) {
			return false, nil
		}
	}
	return false, httpx.P(409, "conflict", "The booking state does not allow this action.")
}
