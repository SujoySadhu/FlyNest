package main

import (
	"context"
	"flynest/booking/internal/booking"
	"flynest/booking/internal/clients"
	"flynest/booking/internal/config"
	"flynest/booking/internal/events"
	"flynest/booking/internal/httpx"
	"os"
	"os/signal"
	"syscall"
	"time"
)

func run() int {
	c, e := config.Load()
	log := httpx.Logger(c)
	if e != nil {
		log.Error("Configuration invalid", "request_id", httpx.UUID())
		return 1
	}
	ctx, cancel := signal.NotifyContext(context.Background(), syscall.SIGTERM, os.Interrupt)
	defer cancel()
	db, e := booking.Open(ctx, c.DB)
	if e != nil {
		return 1
	}
	defer db.Close()
	pub := &events.Publisher{URL: c.Rabbit, Log: log}
	defer pub.Close()
	svc := booking.Service{DB: db, C: c, Clients: clients.Clients{Flight: c.Flight, Payment: c.Payment, Token: c.Token}, Events: pub, Log: log}
	for {
		e = svc.Expire(httpx.WithID(ctx, httpx.UUID()))
		if e != nil {
			log.Error("Expiry database operation failed", "request_id", httpx.UUID())
			if c.Loop == 0 {
				return 1
			}
		}
		if c.Loop == 0 {
			return 0
		}
		select {
		case <-ctx.Done():
			return 0
		case <-time.After(c.Loop):
		}
	}
}
func main() { os.Exit(run()) }
