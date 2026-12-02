import {
  Counter,
  Histogram,
  Registry,
  collectDefaultMetrics,
} from "prom-client";
import { opsPaths } from "../routes/ops.js";

const operations = new Set(Object.values(opsPaths));
const paths = new Set([
  ...operations,
  "/internal/v1/payments",
  "/internal/v1/refunds",
]);

export function createMetrics() {
  const registry = new Registry();
  collectDefaultMetrics({ register: registry });
  const registers = [registry];
  const counter = (name, help, labelNames = []) =>
    new Counter({ name, help, labelNames, registers });
  return {
    registry,
    payments: counter("flynest_payments_total", "Payment outcomes", ["result"]),
    declines: counter(
      "flynest_payment_decline_reasons_total",
      "Decline reasons",
      ["reason"],
    ),
    refunds: counter("flynest_refunds_total", "Refunds", ["reason"]),
    replays: counter("flynest_idempotent_replays_total", "Replays", [
      "endpoint",
    ]),
    faults: counter("flynest_fault_injected_total", "Injected HTTP faults"),
    requests: counter("http_requests_total", "Completed HTTP requests", [
      "service",
      "method",
      "route",
      "status",
    ]),
    duration: new Histogram({
      name: "http_request_duration_seconds",
      help: "HTTP request duration in seconds",
      labelNames: ["service", "method", "route"],
      buckets: [0.01, 0.025, 0.05, 0.1, 0.25, 0.5, 1, 2.5, 5],
      registers,
    }),
  };
}

export function observeRequests(service, metrics) {
  return (req, res, next) => {
    const start = process.hrtime.bigint();
    // Only known route templates may enter a log line or metric label, even on parser errors.
    const route = paths.has(req.path)
      ? req.path
      : /^\/internal\/v1\/payments\/[^/]+$/.test(req.path)
        ? "/internal/v1/payments/{payment_id}"
        : "unmatched";
    res.once("finish", () => {
      const seconds = Number(process.hrtime.bigint() - start) / 1e9;
      const labels = { service, method: req.method, route };
      if (route !== opsPaths.metrics) {
        metrics.requests.inc({ ...labels, status: res.statusCode });
        metrics.duration.observe(labels, seconds);
      }
      const level = operations.has(route) ? "debug" : "info";
      req.log[level](
        {
          method: req.method,
          route,
          status: res.statusCode,
          duration_ms: seconds * 1000,
        },
        "Request completed",
      );
    });
    next();
  };
}
