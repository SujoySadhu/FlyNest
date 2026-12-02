import {
  Counter,
  Histogram,
  Registry,
  collectDefaultMetrics,
} from "prom-client";
import { authPaths } from "../routes/auth.js";
import { jwksPath } from "../routes/jwks.js";
import { opsPaths } from "../routes/ops.js";

const operations = new Set(Object.values(opsPaths));
const paths = new Set([...operations, ...Object.values(authPaths), jwksPath]);

export function createMetrics() {
  const registry = new Registry();
  collectDefaultMetrics({ register: registry });
  const registers = [registry];
  const counter = (name, help, labelNames = []) =>
    new Counter({ name, help, labelNames, registers });
  const logins = counter("flynest_login_attempts_total", "Login outcomes", [
    "result",
  ]);
  for (const result of ["success", "invalid_credentials", "rate_limited"])
    logins.inc({ result }, 0);
  return {
    registry,
    logins,
    registrations: counter(
      "flynest_registrations_total",
      "Customer registrations",
    ),
    bypassed: counter(
      "flynest_rate_limit_bypassed_total",
      "Login requests that bypassed Redis",
    ),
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
    const route = paths.has(req.path) ? req.path : "unmatched";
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
