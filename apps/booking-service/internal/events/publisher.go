package events

import (
	"context"
	"encoding/json"
	"errors"
	"flynest/booking/internal/booking"
	"flynest/booking/internal/httpx"
	"flynest/booking/internal/metrics"
	amqp "github.com/rabbitmq/amqp091-go"
	"log/slog"
	"sync"
	"time"
)

type Publisher struct {
	URL  string
	Log  *slog.Logger
	mu   sync.Mutex
	conn *amqp.Connection
}

func (p *Publisher) Connect() error {
	p.mu.Lock()
	defer p.mu.Unlock()
	if p.conn != nil && !p.conn.IsClosed() {
		return nil
	}
	c, e := amqp.DialConfig(p.URL, amqp.Config{Dial: amqp.DefaultDial(2 * time.Second)})
	if e != nil {
		return e
	}
	ch, e := c.Channel()
	if e != nil {
		c.Close()
		return e
	}
	defer ch.Close()
	for name, kind := range map[string]string{"flynest.events": "topic", "flynest.dlx": "direct"} {
		if e = ch.ExchangeDeclare(name, kind, true, false, false, false, nil); e != nil {
			c.Close()
			return e
		}
	}
	_, e = ch.QueueDeclare("notifications.email", true, false, false, false, amqp.Table{"x-dead-letter-exchange": "flynest.dlx", "x-dead-letter-routing-key": "notifications.email"})
	if e == nil {
		_, e = ch.QueueDeclare("notifications.dlq", true, false, false, false, nil)
	}
	if e == nil {
		e = ch.QueueBind("notifications.email", "booking.*", "flynest.events", false, nil)
	}
	if e == nil {
		e = ch.QueueBind("notifications.dlq", "notifications.email", "flynest.dlx", false, nil)
	}
	if e != nil {
		c.Close()
		return e
	}
	p.conn = c
	return nil
}
func (p *Publisher) Ready() bool {
	p.mu.Lock()
	defer p.mu.Unlock()
	return p.conn != nil && !p.conn.IsClosed()
}
func (p *Publisher) Close() {
	p.mu.Lock()
	defer p.mu.Unlock()
	if p.conn != nil {
		p.conn.Close()
	}
}
func (p *Publisher) send(ctx context.Context, kind string, msg amqp.Publishing) error {
	if e := p.Connect(); e != nil {
		return e
	}
	p.mu.Lock()
	ch, e := p.conn.Channel()
	p.mu.Unlock()
	if e != nil {
		return e
	}
	defer ch.Close()
	if e = ch.Confirm(false); e != nil {
		return e
	}
	confirm, e := ch.PublishWithDeferredConfirmWithContext(ctx, "flynest.events", kind, false, false, msg)
	if e != nil {
		return e
	}
	ok, e := confirm.WaitContext(ctx)
	if e != nil {
		return e
	}
	if !ok {
		return errors.New("message rejected")
	}
	return nil
}
func (p *Publisher) Publish(ctx context.Context, kind string, b booking.Booking) {
	id := httpx.UUID()
	names := []map[string]string{}
	for _, passenger := range b.Passengers {
		names = append(names, map[string]string{"full_name": passenger.Name})
	}
	data := map[string]any{"booking_id": b.ID, "pnr": b.PNR, "user_id": b.User, "contact_email": b.Email, "flight_no": b.Flight.Number, "origin": b.Flight.Origin, "destination": b.Flight.Destination, "departs_at": b.Flight.Dep, "arrives_at": b.Flight.Arr, "fare_class": b.Class, "seats": b.Seats, "total_bdt": b.Total, "refund_bdt": b.Refund, "currency": "BDT", "passengers": names}
	body, _ := json.Marshal(map[string]any{"event_id": id, "event_type": kind, "event_version": 1, "occurred_at": time.Now().UTC(), "request_id": httpx.ID(ctx), "data": data})
	for i, delay := range []time.Duration{0, 500 * time.Millisecond, time.Second, 2 * time.Second} {
		if i > 0 {
			time.Sleep(delay)
		}
		c, cancel := context.WithTimeout(context.Background(), 5*time.Second)
		e := p.send(c, kind, amqp.Publishing{ContentType: "application/json", DeliveryMode: 2, MessageId: id, Type: kind, Body: body})
		cancel()
		if e == nil {
			metrics.Events.WithLabelValues(kind, "ok").Inc()
			return
		}
	}
	metrics.Events.WithLabelValues(kind, "failed").Inc()
	p.Log.Error("Booking event publication failed", "request_id", httpx.ID(ctx), "booking_id", b.ID, "event_type", kind)
}
