import { useState, FormEvent } from "react";
import {
  Link,
  useLocation,
  useNavigate,
  useSearchParams,
} from "react-router-dom";
import { api, save } from "../api/client";
import type { Session, Problem } from "../api/types";
import { ErrorBanner, FieldError, asProblem } from "../components/UI";
import { Button, Card, Input, PageHeader } from "../components/ui/index";
export function Account({ register = false }: { register?: boolean }) {
  const [q] = useSearchParams(),
    nav = useNavigate(),
    loc = useLocation();
  const [busy, setBusy] = useState(false),
    [error, setError] = useState<Problem | null>(null);
  const [showPassword, setShowPassword] = useState(false);
  const next = q.get("next") || "/";
  const safe =
    next.startsWith("/") && !next.startsWith("//") && !next.includes("\\")
      ? next
      : "/";
  async function submit(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const values = Object.fromEntries(new FormData(e.currentTarget));
    setBusy(true);
    setError(null);
    try {
      if (register)
        await api("/auth/register", { method: "POST", body: values });
      const session = await api<Session>("/auth/login", {
        method: "POST",
        body: { email: values.email, password: values.password },
      });
      save({ access_token: session.access_token, user: session.user });
      nav(safe, { replace: true, state: loc.state });
    } catch (e) {
      setError(asProblem(e));
    } finally {
      setBusy(false);
    }
  }
  return (
    <section className="mx-auto max-w-md py-2 sm:py-6">
      <Card>
        <PageHeader title={register ? "Create an account" : "Log in"} />
        <form className="stack" onSubmit={submit}>
          <ErrorBanner error={error} />
          {register && (
            <label>
              Full name
              <Input
                name="full_name"
                required
                minLength={2}
                maxLength={80}
                autoComplete="name"
              />
              <FieldError error={error} field="full_name" />
            </label>
          )}
          <label>
            Email
            <Input
              name="email"
              type="email"
              required
              maxLength={254}
              autoComplete="email"
            />
            <FieldError error={error} field="email" />
          </label>
          <label>
            Password
            <Input
              name="password"
              id="account-password"
              type={showPassword ? "text" : "password"}
              required
              minLength={register ? 8 : 1}
              maxLength={register ? 72 : undefined}
              pattern={
                register ? "(?=.*[a-zA-Z])(?=.*[0-9]).{8,72}" : undefined
              }
              autoComplete={register ? "new-password" : "current-password"}
            />
            <FieldError error={error} field="password" />
          </label>
          <label className="show-password">
            <input
              type="checkbox"
              aria-controls="account-password"
              checked={showPassword}
              onChange={(e) => setShowPassword(e.target.checked)}
            />
            Show password
          </label>
          <Button disabled={busy} variant="primary">
            {busy ? "Submitting…" : register ? "Create account" : "Log in"}
          </Button>
          <Link
            className="text-center text-sm font-semibold"
            state={loc.state}
            to={
              (register ? "/login" : "/register") +
              "?next=" +
              encodeURIComponent(safe)
            }
          >
            {register
              ? "Already registered? Log in"
              : "Create a FlyNest account"}
          </Link>
        </form>
      </Card>
    </section>
  );
}
