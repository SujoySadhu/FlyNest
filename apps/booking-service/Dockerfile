# Build stage: Go 1.27.5, pinned by digest.
FROM golang:1.27@sha256:a9a48511c94092783cd3f8021dc1588e1a8c38c7a1a1365dc14014785c9da7bc AS build
WORKDIR /src
COPY go.mod go.sum ./
RUN go mod download
COPY . .
# -trimpath removes local folder paths from the programs; -s -w drops debug symbols (smaller files).
RUN CGO_ENABLED=0 go build -trimpath -ldflags="-s -w" -o /out/api ./cmd/api && \
    CGO_ENABLED=0 go build -trimpath -ldflags="-s -w" -o /out/hold-expiry ./cmd/hold-expiry

# Final stage: distroless (no shell, no package manager), non-root, pinned by digest.
FROM gcr.io/distroless/static-debian12:nonroot@sha256:afa5c872c891853ca7fcf1f12c3edb23f7eeef36189728842dd51042ff57f7ab
ARG APP_VERSION=0.1.0
ARG GIT_COMMIT=local
ARG BUILD_TIME=1970-01-01T00:00:00Z
ENV APP_VERSION=$APP_VERSION GIT_COMMIT=$GIT_COMMIT BUILD_TIME=$BUILD_TIME
LABEL org.opencontainers.image.title="flynest-booking-service" \
      org.opencontainers.image.source="https://github.com/SujoySadhu/FlyNest" \
      org.opencontainers.image.revision=$GIT_COMMIT \
      org.opencontainers.image.version=$APP_VERSION \
      org.opencontainers.image.created=$BUILD_TIME
COPY --from=build /out /app
USER nonroot
EXPOSE 8003
CMD ["/app/api"]
