import { Problem, problem, sendProblem } from "../problems.js";

export function errors(err, req, res, next) {
  if (res.headersSent) return next(err);
  if (err instanceof Problem) return sendProblem(req, res, err);
  if (err.type && err.status >= 400 && err.status < 500) {
    return sendProblem(
      req,
      res,
      problem("validation-error", {
        errors: [{ field: "body", message: "must be valid JSON within 16 KB" }],
      }),
    );
  }
  req.log.error("Unexpected request error");
  return sendProblem(req, res, problem("internal-error"));
}
