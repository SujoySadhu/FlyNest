from prometheus_client import Counter, Histogram

requests = Counter(
    "http_requests_total", "HTTP requests", ["service", "method", "route", "status"]
)
duration = Histogram(
    "http_request_duration_seconds",
    "Request duration",
    ["service", "method", "route"],
    buckets=(0.01, 0.025, 0.05, 0.1, 0.25, 0.5, 1, 2.5, 5),
)
cache = Counter("flynest_search_cache_total", "Cache outcomes", ["result"])
holds = Counter("flynest_holds_total", "Hold outcomes", ["result"])
held = Counter("flynest_seats_held_total", "Seats held", ["class"])
released = Counter("flynest_seats_released_total", "Seats released", ["class"])
fault = Counter("flynest_fault_injected_total", "Injected faults")
