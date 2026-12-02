const definitions = {
  "validation-error": [
    400,
    "Validation error",
    "The request contains invalid fields.",
  ],
  unauthorized: [401, "Unauthorized", "A valid bearer token is required."],
  "invalid-credentials": [
    401,
    "Invalid credentials",
    "The email or password is incorrect.",
  ],
  "not-found": [404, "Not found", "The requested resource was not found."],
  "email-taken": [409, "Email taken", "This email is already registered."],
  "rate-limited": [
    429,
    "Rate limited",
    "Too many login attempts. Try again later.",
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
