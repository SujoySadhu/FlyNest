import { createHash } from "node:crypto";

// Read both counters and their remaining windows as one snapshot.
const blockedFor = `
local wait = 0
for _, key in ipairs(KEYS) do
  if tonumber(redis.call('GET', key) or '0') >= 5 then
    wait = math.max(wait, redis.call('PTTL', key))
  end
end
return math.ceil(wait / 1000)`;

const recordFailure = `
for _, key in ipairs(KEYS) do
  if redis.call('INCR', key) == 1 then
    redis.call('EXPIRE', key, 60)
  end
end
return 1`;

export function createRateLimit(redis, metrics) {
  let connecting;
  return function forLogin(ip, email, log) {
    const ipKey = "rl:login:ip:" + ip;
    const emailKey =
      "rl:login:email:" + createHash("sha256").update(email).digest("hex");
    let bypassed = false;
    async function attempt(command) {
      if (bypassed) return 0;
      let timer;
      try {
        // Share the initial lazy connection between concurrent first requests.
        if (redis?.status === "wait")
          connecting = redis.connect().finally(() => {
            connecting = undefined;
          });
        if (!redis) throw new Error();
        const timeout = new Promise((_, reject) => {
          timer = setTimeout(() => reject(new Error()), 200);
        });
        if (connecting) await Promise.race([connecting, timeout]);
        return await Promise.race([command(), timeout]);
      } catch {
        bypassed = true;
        metrics.bypassed.inc();
        log.warn("Login rate limit bypassed because Redis is unavailable");
        return 0;
      } finally {
        clearTimeout(timer);
      }
    }
    return {
      blockedSeconds: () =>
        attempt(() => redis.eval(blockedFor, 2, ipKey, emailKey)),
      failed: () =>
        attempt(() => redis.eval(recordFailure, 2, ipKey, emailKey)),
      succeeded: () => attempt(() => redis.del(emailKey)),
    };
  };
}
