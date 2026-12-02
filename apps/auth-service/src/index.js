import { once } from "node:events";
import { resolve } from "node:path";
import { pathToFileURL } from "node:url";
import { setTimeout as sleep } from "node:timers/promises";
import { createApp } from "./app.js";
import { ConfigurationError, loadConfig } from "./config.js";
import { createDatabase, waitForDatabase } from "./db.js";
import { loadKeys } from "./keys.js";
import { createLogger } from "./middleware/logging.js";
import { createRedis } from "./redis.js";
import { seedAdmin } from "./services/adminSeed.js";
import { createUsers } from "./services/users.js";

export async function startService({
  config,
  keys,
  db,
  redis,
  logger,
  host,
  signals = process,
}) {
  const lifecycle = { ready: false };
  async function closeClients() {
    redis?.disconnect();
    await db.end();
  }
  try {
    if (config.faultRate > 0)
      logger.warn("Public auth route fault injection is enabled");
    await waitForDatabase(db);
    await seedAdmin(createUsers(db), config);
    const app = await createApp({ config, keys, db, redis, logger, lifecycle });
    const server = app.listen(config.port, host);
    await once(server, "listening");
    lifecycle.ready = true;
    logger.info("Auth service listening");
    let stopping;
    async function shutdown() {
      lifecycle.ready = false;
      signals.off("SIGTERM", onTerminate);
      logger.info("Auth service draining");
      await sleep(config.shutdownDelay * 1000);
      const closed = new Promise((resolveClose) => server.close(resolveClose));
      const timer = setTimeout(() => server.closeAllConnections(), 20_000);
      try {
        await closed;
      } finally {
        clearTimeout(timer);
        await closeClients();
      }
    }
    const stop = () => (stopping ??= shutdown());
    function onTerminate() {
      stop().catch(() => {
        logger.error("Auth service shutdown failed");
        process.exitCode = 1;
      });
    }
    signals.once("SIGTERM", onTerminate);
    return { server, stop };
  } catch (err) {
    await closeClients();
    throw err;
  }
}

async function main() {
  let logger = createLogger({
    service: "auth-service",
    version: process.env.APP_VERSION ?? "0.1.0",
    logLevel: "info",
  });
  try {
    const config = loadConfig();
    logger = createLogger(config);
    const keys = await loadKeys(config);
    const db = createDatabase(config.databaseUrl);
    db.on("error", () => logger.error("Idle PostgreSQL connection failed"));
    await startService({
      config,
      keys,
      db,
      redis: createRedis(config.redisUrl),
      logger,
    });
  } catch (err) {
    logger.error(
      err instanceof ConfigurationError
        ? err.message
        : "Auth service startup failed. Check PostgreSQL, migrations, and the listening port.",
    );
    process.exitCode = 1;
  }
}

if (
  process.argv[1] &&
  pathToFileURL(resolve(process.argv[1])).href === import.meta.url
)
  await main();
