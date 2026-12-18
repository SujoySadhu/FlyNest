import type { Problem, Session } from "./types";
const base = import.meta.env.VITE_API_BASE || "/api/v1";
let current: Session | null = null;
try {
  current = JSON.parse(sessionStorage.getItem("flynest.session") ?? "null");
} catch {
  sessionStorage.removeItem("flynest.session");
}
export function session() {
  return current;
}
export function save(value: Session | null) {
  current = value;
  if (value) sessionStorage.setItem("flynest.session", JSON.stringify(value));
  else sessionStorage.removeItem("flynest.session");
  window.dispatchEvent(new Event("flynest-session"));
}
export let bookingVersion = "";
export class Failure extends Error {
  constructor(readonly problem: Problem) {
    super(problem.detail);
  }
}
// A random version-4 UUID, for request IDs and idempotency keys.
// crypto.randomUUID() exists only on secure pages (HTTPS or localhost), and DEV is plain
// HTTP on 192.168.56.10, so the UUID is built from crypto.getRandomValues(), which works on
// every page. The services accept only well-formed UUIDs, so the version and variant are set.
export function newId() {
  const bytes = crypto.getRandomValues(new Uint8Array(16));
  bytes[6] = (bytes[6] & 0x0f) | 0x40; // version 4
  bytes[8] = (bytes[8] & 0x3f) | 0x80; // standard variant
  const hex = Array.from(bytes, (b) => b.toString(16).padStart(2, "0")).join(
    "",
  );
  return [
    hex.slice(0, 8),
    hex.slice(8, 12),
    hex.slice(12, 16),
    hex.slice(16, 20),
    hex.slice(20),
  ].join("-");
}
export async function api<T>(
  path: string,
  opts: { method?: string; body?: unknown; key?: string } = {},
): Promise<T> {
  const id = newId();
  const headers: Record<string, string> = { "X-Request-ID": id };
  if (opts.body !== undefined) headers["Content-Type"] = "application/json";
  if (current) headers.Authorization = "Bearer " + current.access_token;
  if (opts.key) headers["Idempotency-Key"] = opts.key;
  let res: Response;
  try {
    res = await fetch(base + path, {
      method: opts.method ?? "GET",
      headers,
      body: opts.body === undefined ? undefined : JSON.stringify(opts.body),
    });
  } catch {
    throw new Failure({
      status: 0,
      title: "Connection interrupted",
      detail: "Check your connection and try again.",
      type: "network",
      request_id: id,
    });
  }
  if (/^\/(admin\/)?bookings/.test(path)) {
    bookingVersion = res.headers.get("X-Service-Version") ?? bookingVersion;
    window.dispatchEvent(new Event("flynest-version"));
  }
  if (!res.ok) {
    const problem: Problem = await res.json().catch(() => ({
      title: "Request failed",
      detail: "Please try again.",
      status: res.status,
      type: "unknown",
      request_id: id,
    }));
    if (res.status === 401 && path !== "/auth/login") {
      save(null);
      window.location.assign(
        "/login?next=" +
          encodeURIComponent(location.pathname + location.search),
      );
    }
    throw new Failure(problem);
  }
  return res.json();
}
// One idempotency key per form content: sending the same form again (a retry) reuses the key,
// so the server does not create a second booking; a changed form gets a new key.
export function submissionKey() {
  let lastBody = "";
  let key = "";
  return async (body: unknown) => {
    const text = JSON.stringify(body);
    if (text !== lastBody) {
      lastBody = text;
      key = newId();
    }
    return key;
  };
}
