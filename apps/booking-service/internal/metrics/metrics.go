package metrics

import (
	"github.com/prometheus/client_golang/prometheus"
	"github.com/prometheus/client_golang/prometheus/promauto"
)

func counter(name string, labels ...string) *prometheus.CounterVec {
	return promauto.NewCounterVec(prometheus.CounterOpts{Name: name, Help: name}, labels)
}

var Requests = counter("http_requests_total", "service", "method", "route", "status")
var Duration = promauto.NewHistogramVec(prometheus.HistogramOpts{Name: "http_request_duration_seconds", Help: "Request duration", Buckets: []float64{.01, .025, .05, .1, .25, .5, 1, 2.5, 5}}, []string{"service", "method", "route"})
var Bookings = counter("flynest_bookings_total", "result")
var Payments = counter("flynest_payments_attempts_total", "result")
var Refunds = counter("flynest_refunds_total", "reason")
var RefundAmount = promauto.NewCounter(prometheus.CounterOpts{Name: "flynest_refund_amount_bdt_total", Help: "Refunded taka"})
var Events = counter("flynest_events_published_total", "type", "result")
var Upstream = promauto.NewHistogramVec(prometheus.HistogramOpts{Name: "flynest_upstream_request_duration_seconds", Help: "Upstream times"}, []string{"target"})
var Fault = promauto.NewCounter(prometheus.CounterOpts{Name: "flynest_fault_injected_total", Help: "Faults injected"})
var Orphans = promauto.NewCounter(prometheus.CounterOpts{Name: "flynest_orphan_holds_total", Help: "Unreleased orphan holds"})
