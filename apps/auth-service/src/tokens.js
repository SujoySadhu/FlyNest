import jwt from "jsonwebtoken";
import { isUuid } from "./middleware/requestId.js";
import { problem } from "./problems.js";

const issuer = "flynest-auth";
const audience = "flynest-api";

export function issueToken(user, config, keys) {
  return jwt.sign(
    { email: user.email, name: user.full_name, role: user.role },
    keys.privateKey,
    {
      algorithm: "RS256",
      keyid: config.keyId,
      issuer,
      audience,
      subject: user.id,
      expiresIn: config.ttl,
    },
  );
}

export function verifyToken(token, config, keys) {
  try {
    const { header, payload } = jwt.verify(token, keys.publicKey, {
      algorithms: ["RS256"],
      issuer,
      audience,
      clockTolerance: 30,
      complete: true,
    });
    if (
      header.kid !== config.keyId ||
      !Number.isFinite(payload.exp) ||
      !isUuid(payload.sub) ||
      !["admin", "customer"].includes(payload.role)
    )
      throw new Error();
    return payload;
  } catch {
    throw problem("unauthorized");
  }
}
