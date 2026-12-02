import pg from "pg";
import { setTimeout as sleep } from "node:timers/promises";

export function createDatabase(databaseUrl) {
  return new pg.Pool({
    connectionString: databaseUrl,
    max: 10,
    connectionTimeoutMillis: 1000,
    statement_timeout: 5000,
  });
}

export async function checkDatabase(db, timeoutMs = 1000) {
  let timer;
  try {
    await Promise.race([
      db.query("SELECT 1"),
      new Promise((_, reject) => {
        timer = setTimeout(
          () => reject(new Error("Database check timed out")),
          timeoutMs,
        );
      }),
    ]);
  } finally {
    clearTimeout(timer);
  }
}

export async function waitForDatabase(db) {
  const deadline = Date.now() + 30_000;
  while (Date.now() < deadline) {
    try {
      await checkDatabase(db, Math.min(1000, deadline - Date.now()));
      return;
    } catch {
      await sleep(Math.min(2000, Math.max(0, deadline - Date.now())));
    }
  }
  throw new Error("PostgreSQL was unavailable for 30 seconds");
}
