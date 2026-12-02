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
export async function api<T>(
  path: string,
  opts: { method?: string; body?: unknown; key?: string } = {},
): Promise<T> {
  const id = crypto.randomUUID();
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
export function submissionKey() {
  let signature = "",
    key = "";
  return async (body: unknown) => {
    const digest = Array.from(
      new Uint8Array(
        await crypto.subtle.digest(
          "SHA-256",
          new TextEncoder().encode(JSON.stringify(body)),
        ),
      ),
    ).join(".");
    if (digest !== signature) {
      signature = digest;
      key = crypto.randomUUID();
    }
    return key;
  };
}
