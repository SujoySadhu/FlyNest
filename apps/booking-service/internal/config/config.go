package config

import (
	"fmt"
	"os"
	"strconv"
	"time"
)

type Config struct {
	Service, Version, Commit, Build, Port, DB, Token, Flight, Payment, Rabbit, JWKS, Issuer, Audience, Fee, Level string
	Hold, Cutoff, Shutdown, Loop                                                                                  time.Duration
	Batch                                                                                                         int
	Fault                                                                                                         float64
}

func Get(k, d string) string {
	if s, ok := os.LookupEnv(k); ok {
		return s
	}
	return d
}
func Load() (Config, error) {
	c := Config{Service: Get("SERVICE_NAME", "booking-service"), Version: Get("APP_VERSION", "0.1.0"), Commit: Get("GIT_COMMIT", "local"), Build: Get("BUILD_TIME", "1970-01-01T00:00:00Z"), Port: Get("PORT", "8003"), Fee: Get("CANCELLATION_FEE_BDT", "500.00"), Level: Get("LOG_LEVEL", "info"), Issuer: Get("JWT_ISSUER", "flynest-auth"), Audience: Get("JWT_AUDIENCE", "flynest-api")}
	for k, p := range map[string]*string{"DATABASE_URL": &c.DB, "INTERNAL_API_TOKEN": &c.Token, "FLIGHT_SERVICE_URL": &c.Flight, "PAYMENT_SERVICE_URL": &c.Payment, "RABBITMQ_URL": &c.Rabbit, "AUTH_JWKS_URL": &c.JWKS} {
		*p = os.Getenv(k)
		if *p == "" {
			return c, fmt.Errorf("%s is required", k)
		}
	}
	for _, v := range []struct {
		k, d string
		p    *time.Duration
		unit time.Duration
	}{{"HOLD_DURATION_SECONDS", "900", &c.Hold, time.Second}, {"REFUND_CUTOFF_HOURS", "24", &c.Cutoff, time.Hour}, {"SHUTDOWN_DELAY_SECONDS", "5", &c.Shutdown, time.Second}, {"EXPIRY_LOOP_INTERVAL_SECONDS", "0", &c.Loop, time.Second}} {
		n, e := strconv.Atoi(Get(v.k, v.d))
		if e != nil || n < 0 {
			return c, fmt.Errorf("invalid %s", v.k)
		}
		*v.p = time.Duration(n) * v.unit
	}
	var e error
	c.Batch, e = strconv.Atoi(Get("EXPIRY_BATCH_SIZE", "200"))
	if e != nil || c.Batch < 1 {
		return c, fmt.Errorf("invalid EXPIRY_BATCH_SIZE")
	}
	c.Fault, e = strconv.ParseFloat(Get("FAULT_ERROR_RATE", "0"), 64)
	if e != nil || c.Fault < 0 || c.Fault > 1 {
		return c, fmt.Errorf("invalid FAULT_ERROR_RATE")
	}
	return c, nil
}
