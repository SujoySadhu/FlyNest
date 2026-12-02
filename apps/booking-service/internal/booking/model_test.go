package booking

import (
	"regexp"
	"testing"
	"time"
)

func TestRefund(t *testing.T) {
	for _, test := range []struct {
		hours       int
		total, want int64
	}{{25, 100000, 50000}, {24, 100000, 0}, {23, 100000, 0}, {25, 10000, 0}} {
		if got := Refund(test.total, 50000, time.Duration(test.hours)*time.Hour, 24*time.Hour); got != test.want {
			t.Fatal(test.hours, got)
		}
	}
}
func TestValidTransitions(t *testing.T) {
	now := time.Now()
	for _, action := range []string{"pay", "cancel"} {
		for _, status := range []string{"HELD", "CONFIRMED", "CANCELLED", "EXPIRED"} {
			b := Booking{Status: status, Expires: now.Add(time.Minute), Flight: Flight{Dep: now.Add(time.Hour)}}
			repeat, p := Gate(b, action, now)
			ok := action == "pay" && (status == "HELD" || status == "CONFIRMED") || action == "cancel" && (status == "CONFIRMED" || status == "CANCELLED")
			if (p == nil) != ok || repeat != (action == "pay" && status == "CONFIRMED" || action == "cancel" && status == "CANCELLED") {
				t.Fatal(action, status)
			}
		}
	}
	_, p := Gate(Booking{Status: "HELD", Expires: now}, "pay", now)
	if p == nil || p.Kind != "hold-expired" {
		t.Fatal("expiry boundary")
	}
}
func TestPNR(t *testing.T) {
	r := regexp.MustCompile("^FN[ABCDEFGHJKMNPQRSTUVWXYZ23456789]{4}$")
	for i := 0; i < 200; i++ {
		if !r.MatchString(PNR()) {
			t.Fatal("invalid PNR")
		}
	}
}

func TestSeatChoices(t *testing.T) {
	for _, test := range []struct {
		first, second string
		valid         bool
	}{{"", "", true}, {"4F", "4A", true}, {"4A", "4A", false}, {"4A", "", false}, {"0A", "4B", false}} {
		input := Input{Flight: "00000000-0000-4000-8000-000000000001", Class: "ECONOMY", Email: "tester@example.com"}
		for _, seat := range []string{test.first, test.second} {
			input.Passengers = append(input.Passengers, Passenger{Name: "Test Passenger", DOB: "1995-04-12", Phone: "+8801712345678", Seat: seat})
		}
		if (input.Validate(time.Now()) == nil) != test.valid {
			t.Errorf("unexpected validity for %q, %q", test.first, test.second)
		}
	}
}
