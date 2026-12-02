# Booking service and hold expiry

Apply flight and booking migration 0002 before starting this version. Booking requests can supply one `seat_number` per passenger (in the purchased cabin), or omit every number for automatic assignment. Booking reads copy older active seat assignments from the flight service. Cancellation and expiry use the existing idempotent release operation.

Configure the database, RabbitMQ, service URLs, token, JWT validation, hold duration, refund policy and batch interval using `.env.example`. Apply the bookings migration. Run `go mod download`, `go vet ./...`, `go test ./...`, and `go run ./cmd/api`. Run `go run ./cmd/hold-expiry` to expire unpaid holds and reconcile seat releases. Set the interval to 60 seconds for a continuously running job.
