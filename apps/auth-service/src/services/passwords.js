import { createHash } from "node:crypto";
import bcrypt from "bcryptjs";

// The API counts characters. bcrypt counts bytes, so a valid Unicode password
// can exceed its limit. Tag these hashes to distinguish the two input formats.
const longPasswordTag = "bcrypt-sha256:";

function digest(password) {
  return createHash("sha256").update(password, "utf8").digest("base64");
}

export async function hashPassword(password, cost) {
  if (!bcrypt.truncates(password)) return bcrypt.hash(password, cost);
  return longPasswordTag + (await bcrypt.hash(digest(password), cost));
}

export async function comparePassword(password, stored) {
  if (stored.startsWith(longPasswordTag)) {
    return bcrypt.compare(
      digest(password),
      stored.slice(longPasswordTag.length),
    );
  }
  const matches = await bcrypt.compare(password, stored);
  return matches && !bcrypt.truncates(password);
}
