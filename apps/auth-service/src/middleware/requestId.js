import { randomUUID } from "node:crypto";

export function isUuid(value) {
  return (
    typeof value === "string" &&
    (value === "00000000-0000-0000-0000-000000000000" ||
      value.toLowerCase() === "ffffffff-ffff-ffff-ffff-ffffffffffff" ||
      /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(
        value,
      ))
  );
}

export function requestId(version) {
  return (req, res, next) => {
    const incoming = req.get("X-Request-ID");
    req.id = isUuid(incoming) ? incoming : randomUUID();
    res.set({ "X-Request-ID": req.id, "X-Service-Version": version });
    next();
  };
}
