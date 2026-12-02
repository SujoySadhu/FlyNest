const definitions = {
  "validation-error": [
    400,
    "Validation error",
    "The request contains invalid fields.",
  ],
  unauthorized: [401, "Unauthorized", "A valid internal token is required."],
  "not-found": [404, "Not found", "Resource not found."],
  conflict: [
    409,
    "Conflict",
    "The payment cannot be refunded in its current state.",
  ],
  "idempotency-key-mismatch": [
    422,
    "Idempotency key mismatch",
    "This key was used for another payment request.",
  ],
  "upstream-unavailable": [
    503,
    "Upstream unavailable",
    "The service is not ready.",
  ],
  "fault-injected": [500, "Fault injected", "A configured fault was injected."],
  "internal-error": [500, "Internal error", "An unexpected error occurred."],
};

export class Problem extends Error {
  constructor(type, extras) {
    const [status, title, detail] = definitions[type];
    super(detail);
    Object.assign(this, { type, status, title, extras });
  }
}

export const problem = (type, extras) => new Problem(type, extras);

export function sendProblem(req, res, issue) {
  return res
    .status(issue.status)
    .type("application/problem+json")
    .json({
      type: "https://flynest.example/problems/" + issue.type,
      title: issue.title,
      status: issue.status,
      detail: issue.message,
      instance: req.path,
      request_id: req.id,
      ...issue.extras,
    });
}

// Express 4 does not forward rejected route promises to error middleware.
export const route = (handler) => (req, res, next) =>
  Promise.resolve(handler(req, res, next)).catch(next);
