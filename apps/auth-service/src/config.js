export class ConfigurationError extends Error {}

function invalid(name, reason) {
  throw new ConfigurationError(name + " " + reason);
}

export function loadConfig(env = process.env) {
  function required(name) {
    if (!env[name]?.trim()) invalid(name, "is required");
    return env[name];
  }

  function numeric(name, fallback, min, max, integer = true) {
    const raw = env[name] ?? String(fallback);
    const value = Number(raw);
    if (
      !raw.trim() ||
      !Number.isFinite(value) ||
      value < min ||
      value > max ||
      (integer && !Number.isInteger(value))
    ) {
      invalid(name, "is outside its supported range");
    }
    return value;
  }

  function url(name, raw, protocols) {
    if (!URL.canParse(raw) || !protocols.includes(new URL(raw).protocol))
      invalid(name, "has an invalid URL");
    return raw;
  }

  const databaseUrl = url("DATABASE_URL", required("DATABASE_URL"), [
    "postgres:",
    "postgresql:",
  ]);
  const keyId = required("JWT_KEY_ID");
  if (!env.JWT_PRIVATE_KEY?.trim() && !env.JWT_PRIVATE_KEY_FILE?.trim()) {
    invalid("JWT_PRIVATE_KEY or JWT_PRIVATE_KEY_FILE", "is required");
  }
  const adminEmail = required("ADMIN_EMAIL").toLowerCase();
  if (
    adminEmail.length > 254 ||
    !/^[^\s@]+@[^\s@]+\.[^\s@]+$/u.test(adminEmail)
  )
    invalid("ADMIN_EMAIL", "must be a valid email address");
  const adminFullName = env.ADMIN_FULL_NAME ?? "FlyNest Operations";
  if ([...adminFullName].length < 2 || [...adminFullName].length > 80)
    invalid("ADMIN_FULL_NAME", "must have 2 to 80 characters");
  const logLevel = env.LOG_LEVEL ?? "info";
  if (!["debug", "info", "warn", "error"].includes(logLevel))
    invalid("LOG_LEVEL", "is invalid");
  const trustProxy = env.TRUST_PROXY ?? "false";
  if (!["true", "false"].includes(trustProxy))
    invalid("TRUST_PROXY", "must be true or false");
  const buildTime = env.BUILD_TIME ?? "1970-01-01T00:00:00Z";
  if (!Number.isFinite(Date.parse(buildTime)))
    invalid("BUILD_TIME", "must be a timestamp");

  return {
    service: env.SERVICE_NAME ?? "auth-service",
    port: numeric("PORT", 8001, 1, 65535),
    version: env.APP_VERSION ?? "0.1.0",
    commit: env.GIT_COMMIT ?? "local",
    buildTime,
    logLevel,
    databaseUrl,
    redisUrl: env.REDIS_URL
      ? url("REDIS_URL", env.REDIS_URL, ["redis:", "rediss:"])
      : undefined,
    keyId,
    privateKeyPem: env.JWT_PRIVATE_KEY,
    privateKeyFile: env.JWT_PRIVATE_KEY_FILE,
    ttl: numeric("JWT_TTL_SECONDS", 3600, 1, Number.MAX_SAFE_INTEGER),
    adminEmail,
    adminPassword: required("ADMIN_PASSWORD"),
    adminFullName,
    bcryptCost: numeric("BCRYPT_COST", 12, 4, 31),
    trustProxy: trustProxy === "true",
    faultRate: numeric("FAULT_ERROR_RATE", 0, 0, 1, false),
    shutdownDelay: numeric("SHUTDOWN_DELAY_SECONDS", 5, 0, 2147483),
  };
}
