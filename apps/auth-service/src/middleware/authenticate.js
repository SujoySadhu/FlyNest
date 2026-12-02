import { verifyToken } from "../tokens.js";
import { problem } from "../problems.js";

export function authenticate(config, keys) {
  return (req, res, next) => {
    const match = /^Bearer ([^\s]+)$/i.exec(req.get("Authorization") ?? "");
    if (!match) return next(problem("unauthorized"));
    req.identity = verifyToken(match[1], config, keys);
    next();
  };
}
