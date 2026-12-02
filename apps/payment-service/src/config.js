export class ConfigurationError extends Error {}
export function loadConfig(env = process.env) {
  const required = (name) => {
    if (!env[name]?.trim()) throw new ConfigurationError(name + " is required");
    return env[name];
  };
  function number(name, defaultValue, min, max, integer = true) {
    const value = Number(env[name] ?? defaultValue);
    if (
      !Number.isFinite(value) ||
      value < min ||
      value > max ||
      (integer && !Number.isInteger(value))
    )
      throw new ConfigurationError(name + " is invalid");
    return value;
  }
  return {
    service: env.SERVICE_NAME ?? "payment-service",
    port: number("PORT", 8004, 1, 65535),
    version: env.APP_VERSION ?? "0.1.0",
    commit: env.GIT_COMMIT ?? "local",
    buildTime: env.BUILD_TIME ?? "1970-01-01T00:00:00Z",
    logLevel: env.LOG_LEVEL ?? "info",
    databaseUrl: required("DATABASE_URL"),
    token: required("INTERNAL_API_TOKEN"),
    gateway: required("PAYMENT_GATEWAY_KEY"),
    delay: number("SLOW_CARD_DELAY_MS", 5000, 0, 2147483647),
    shutdownDelay: number("SHUTDOWN_DELAY_SECONDS", 5, 0, 2147483),
    faultRate: number("FAULT_ERROR_RATE", 0, 0, 1, false),
  };
}
