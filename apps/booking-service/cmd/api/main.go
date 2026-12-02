package main

import (
	"context"
	"errors"
	"flynest/booking/internal/auth"
	"flynest/booking/internal/booking"
	"flynest/booking/internal/clients"
	"flynest/booking/internal/config"
	"flynest/booking/internal/events"
	"flynest/booking/internal/handlers"
	"flynest/booking/internal/httpx"
	"net/http"
	"os"
	"os/signal"
	"syscall"
	"time"
)

func main() {
	if len(os.Args) == 2 && os.Args[1] == "--healthcheck" {
		client := http.Client{Timeout: 2 * time.Second}
		r, e := client.Get("http://127.0.0.1:" + config.Get("PORT", "8003") + "/readyz")
		if e != nil {
			os.Exit(1)
		}
		r.Body.Close()
		if r.StatusCode != 200 {
			os.Exit(1)
		}
		return
	}
	c, e := config.Load()
	log := httpx.Logger(c)
	id := httpx.UUID()
	if e != nil {
		log.Error("Configuration invalid", "request_id", id, "detail", e.Error())
		os.Exit(1)
	}
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	db, e := booking.Open(ctx, c.DB)
	if e != nil {
		log.Error("Database configuration invalid", "request_id", id)
		os.Exit(1)
	}
	defer db.Close()
	pub := &events.Publisher{URL: c.Rabbit, Log: log}
	defer pub.Close()
	keys := &auth.Keys{URL: c.JWKS, Issuer: c.Issuer, Audience: c.Audience}
	go keys.Run(ctx)
	go func() {
		for {
			_ = pub.Connect()
			select {
			case <-ctx.Done():
				return
			case <-time.After(5 * time.Second):
			}
		}
	}()
	svc := &booking.Service{DB: db, C: c, Clients: clients.Clients{Flight: c.Flight, Payment: c.Payment, Token: c.Token}, Events: pub, Log: log}
	api := &handlers.API{Service: svc, Keys: keys, Events: pub}
	server := http.Server{Addr: ":" + c.Port, Handler: api.Handler(), ReadHeaderTimeout: 5 * time.Second}
	if c.Fault > 0 {
		log.Warn("Fault injection enabled", "request_id", id)
	}
	signals := make(chan os.Signal, 1)
	signal.Notify(signals, syscall.SIGTERM, os.Interrupt)
	done := make(chan error, 1)
	go func() { done <- server.ListenAndServe() }()
	select {
	case e := <-done:
		if !errors.Is(e, http.ErrServerClosed) {
			log.Error("Listener failed", "request_id", id)
			os.Exit(1)
		}
	case <-signals:
		api.Draining.Store(true)
		time.Sleep(c.Shutdown)
		drain, stop := context.WithTimeout(context.Background(), 20*time.Second)
		defer stop()
		_ = server.Shutdown(drain)
		cancel()
	}
}
