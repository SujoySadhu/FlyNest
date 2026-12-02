import { authPaths } from "../routes/auth.js";
import { problem } from "../problems.js";

const publicRoutes = new Set(Object.values(authPaths));

export function fault(rate, metrics) {
  return (req, res, next) => {
    if (rate > 0 && publicRoutes.has(req.path) && Math.random() < rate) {
      metrics.faults.inc();
      return next(problem("fault-injected"));
    }
    next();
  };
}
