import { randomBytes } from "node:crypto";
import bcrypt from "bcryptjs";
import express from "express";
import helmet from "helmet";
import { errors } from "./middleware/errors.js";
import { fault } from "./middleware/fault.js";
import { requestLogging } from "./middleware/logging.js";
import { createMetrics, observeRequests } from "./middleware/metrics.js";
import { requestId } from "./middleware/requestId.js";
import { problem } from "./problems.js";
import { addAuthRoutes } from "./routes/auth.js";
import { addJwksRoute } from "./routes/jwks.js";
import { addOpsRoutes } from "./routes/ops.js";
import { createRateLimit } from "./services/rateLimit.js";
import { createUsers } from "./services/users.js";

export async function createApp({
  config,
  db,
  redis,
  keys,
  logger,
  lifecycle,
}) {
  const app = express();
  app.disable("x-powered-by");
  app.enable("strict routing");
  app.enable("case sensitive routing");
  const metrics = createMetrics();
  const dummyHash = await bcrypt.hash(
    randomBytes(32).toString("hex"),
    config.bcryptCost,
  );
  app.use(
    requestId(config.version),
    requestLogging(logger),
    observeRequests(config.service, metrics),
  );
  app.use(
    helmet(),
    express.json({ limit: "16kb" }),
    fault(config.faultRate, metrics),
  );
  addAuthRoutes(app, {
    config,
    keys,
    metrics,
    dummyHash,
    users: createUsers(db),
    rateLimit: createRateLimit(redis, metrics),
  });
  addJwksRoute(app, keys);
  addOpsRoutes(app, { config, db, lifecycle, metrics });
  app.use((req, res, next) => next(problem("not-found")));
  app.use(errors);
  return app;
}
