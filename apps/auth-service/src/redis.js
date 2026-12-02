import Redis from "ioredis";

export function createRedis(url) {
  if (!url) return null;
  const redis = new Redis(url, {
    lazyConnect: true,
    connectTimeout: 200,
    commandTimeout: 200,
    enableOfflineQueue: false,
    maxRetriesPerRequest: 0,
    autoResendUnfulfilledCommands: false,
    retryStrategy: () => 1000,
  });
  // Request-level bypass warnings carry the request ID and omit connection details.
  redis.on("error", () => {});
  return redis;
}
