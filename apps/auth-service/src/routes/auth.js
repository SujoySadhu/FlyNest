import { body, validationResult } from "express-validator";
import { authenticate } from "../middleware/authenticate.js";
import { problem, route } from "../problems.js";
import { comparePassword, hashPassword } from "../services/passwords.js";
import { issueToken } from "../tokens.js";

export const authPaths = {
  register: "/api/v1/auth/register",
  login: "/api/v1/auth/login",
  me: "/api/v1/auth/me",
};

function emailRule() {
  return body("email")
    .isString()
    .bail()
    .isLength({ max: 254 })
    .isEmail()
    .withMessage("must be a valid email address")
    .bail()
    .toLowerCase();
}

function validate(req, res, next) {
  const errors = validationResult(req).array({ onlyFirstError: true });
  if (!errors.length) return next();
  return next(
    problem("validation-error", {
      errors: errors.map(({ path, msg }) => ({ field: path, message: msg })),
    }),
  );
}

export function addAuthRoutes(
  app,
  { config, keys, users, rateLimit, metrics, dummyHash },
) {
  app.post(
    authPaths.register,
    emailRule(),
    body("password")
      .isString()
      .bail()
      .isLength({ min: 8, max: 72 })
      .matches(/\p{L}/u)
      .matches(/\d/)
      .withMessage("must contain a letter and a digit"),
    body("full_name")
      .isString()
      .bail()
      .isLength({ min: 2, max: 80 })
      .matches(/^(?:\p{L}\p{M}*|[ .'-])+$/u)
      .withMessage("contains unsupported characters"),
    validate,
    route(async (req, res) => {
      const { email, password, full_name } = req.body;
      const hash = await hashPassword(password, config.bcryptCost);
      const user = await users.createCustomer(email, full_name, hash);
      if (!user) throw problem("email-taken");
      metrics.registrations.inc();
      res.status(201).json(user);
    }),
  );

  app.post(
    authPaths.login,
    emailRule(),
    body("password").isString().bail().notEmpty(),
    validate,
    route(async (req, res) => {
      const { email, password } = req.body;
      const forwarded =
        config.trustProxy && req.get("X-Forwarded-For")?.split(",")[0].trim();
      const limit = rateLimit(
        forwarded || req.socket.remoteAddress,
        email,
        req.log,
      );
      const seconds = await limit.blockedSeconds();
      if (seconds > 0) {
        metrics.logins.inc({ result: "rate_limited" });
        res.set("Retry-After", String(seconds));
        throw problem("rate-limited");
      }
      const row = await users.credentials(email);
      const matches = await comparePassword(
        password,
        row?.password_hash ?? dummyHash,
      );
      if (!row || !matches) {
        await limit.failed();
        metrics.logins.inc({ result: "invalid_credentials" });
        throw problem("invalid-credentials");
      }
      const user = {
        id: row.id,
        email: row.email,
        full_name: row.full_name,
        role: row.role,
      };
      const token = issueToken(user, config, keys);
      await limit.succeeded();
      metrics.logins.inc({ result: "success" });
      res.json({
        access_token: token,
        token_type: "Bearer",
        expires_in: config.ttl,
        user,
      });
    }),
  );

  app.get(
    authPaths.me,
    authenticate(config, keys),
    route(async (req, res) => {
      const user = await users.profile(req.identity.sub);
      if (!user) throw problem("unauthorized");
      res.json(user);
    }),
  );
}
