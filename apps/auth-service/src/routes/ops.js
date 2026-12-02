import { checkDatabase } from "../db.js";
import { problem, route, sendProblem } from "../problems.js";

export const opsPaths = {
  health: "/healthz",
  ready: "/readyz",
  version: "/version",
  metrics: "/metrics",
};

export function addOpsRoutes(app, { config, db, lifecycle, metrics }) {
  app.get(opsPaths.health, (req, res) => res.json({ status: "ok" }));
  app.get(
    opsPaths.ready,
    route(async (req, res) => {
      if (lifecycle.ready) {
        try {
          await checkDatabase(db);
          if (lifecycle.ready)
            return res.json({ status: "ready", checks: { database: "ok" } });
        } catch {
          return sendProblem(
            req,
            res,
            problem("upstream-unavailable", { checks: { database: "failed" } }),
          );
        }
      }
      return sendProblem(req, res, problem("upstream-unavailable"));
    }),
  );
  app.get(opsPaths.version, (req, res) =>
    res.json({
      service: config.service,
      version: config.version,
      commit: config.commit,
      build_time: config.buildTime,
    }),
  );
  app.get(
    opsPaths.metrics,
    route(async (req, res) => {
      res
        .set("Content-Type", metrics.registry.contentType)
        .send(await metrics.registry.metrics());
    }),
  );
}
