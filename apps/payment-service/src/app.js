import express from "express";
import { createMetrics, observeRequests } from "./middleware/metrics.js";
import { requestId } from "./middleware/requestId.js";
import { requestLogging } from "./middleware/logging.js";
import { errors } from "./middleware/errors.js";
import { addOpsRoutes } from "./routes/ops.js";
import { addPayments } from "./routes/payments.js";
import { storage } from "./store.js";
import { problem } from "./problems.js";

export function createApp({
  config,
  db,
  logger,
  lifecycle,
  store = storage(db),
}) {
  const app = express(),
    metrics = createMetrics();
  app.disable("x-powered-by");
  app.use(
    requestId(config.version),
    requestLogging(logger),
    observeRequests(config.service, metrics),
    express.json({ limit: "16kb" }),
  );
  addPayments(app, { config, store, metrics });
  addOpsRoutes(app, { config, db, lifecycle, metrics });
  app.use((req, res, next) => next(problem("not-found")));
  app.use(errors);
  return app;
}
