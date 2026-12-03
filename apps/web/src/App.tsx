import { useEffect, useState, type ReactNode } from "react";
import {
  BrowserRouter,
  Routes,
  Route,
  Link,
  NavLink,
  Navigate,
  useLocation,
} from "react-router-dom";
import { session, save, bookingVersion } from "./api/client";
import { Search, Results, FlightPage } from "./pages/Search";
import { Account } from "./pages/Accounts";
import { Passengers, BookingPage, Payment, Trips } from "./pages/Booking";
import { Admin } from "./pages/Admin";
import { Button } from "./components/ui/index";
function Guard({
  children,
  admin = false,
}: {
  children: ReactNode;
  admin?: boolean;
}) {
  const loc = useLocation(),
    user = session()?.user;
  if (!user)
    return (
      <Navigate
        replace
        state={loc.state}
        to={"/login?next=" + encodeURIComponent(loc.pathname + loc.search)}
      />
    );
  if (admin && user.role !== "admin")
    return <p>Administrator access required.</p>;
  return children;
}
function Layout() {
  const [auth, set] = useState(session),
    [v, version] = useState(bookingVersion);
  useEffect(() => {
    const change = () => set(session()),
      build = () => version(bookingVersion);
    window.addEventListener("flynest-session", change);
    window.addEventListener("flynest-version", build);
    return () => {
      window.removeEventListener("flynest-session", change);
      window.removeEventListener("flynest-version", build);
    };
  }, []);
  return (
    <>
      <header className="border-b border-line bg-surface">
        <div className="shell flex flex-wrap items-center justify-between gap-x-6 gap-y-1 py-3 sm:py-4">
          <Link className="brand" to="/">
            Fly<span>Nest</span>
          </Link>
          <nav className="site-nav" aria-label="Main navigation">
            <NavLink to="/">Search</NavLink>
            <NavLink to="/my-trips">My trips</NavLink>
            {auth?.user.role === "admin" && (
              <>
                <NavLink to="/admin/flights">Admin flights</NavLink>
                <NavLink to="/admin/bookings">Admin bookings</NavLink>
              </>
            )}
            {auth ? (
              <>
                <span className="max-w-48 truncate text-secondary">
                  {auth.user.full_name}
                </span>
                <Button onClick={() => save(null)}>Log out</Button>
              </>
            ) : (
              <NavLink
                className="rounded-lg border border-control px-4"
                to="/login"
              >
                Log in
              </NavLink>
            )}
          </nav>
        </div>
      </header>
      <main className="shell flex-1 py-6 sm:py-10">
        <Routes>
          <Route path="/" element={<Search />} />
          <Route path="/search" element={<Results />} />
          <Route path="/flights/:flightId" element={<FlightPage />} />
          <Route path="/login" element={<Account key="login" />} />
          <Route
            path="/register"
            element={<Account key="register" register />}
          />
          <Route
            path="/book/:flightId"
            element={
              <Guard>
                <Passengers />
              </Guard>
            }
          />
          <Route
            path="/bookings/:pnr"
            element={
              <Guard>
                <BookingPage />
              </Guard>
            }
          />
          <Route
            path="/bookings/:pnr/pay"
            element={
              <Guard>
                <Payment />
              </Guard>
            }
          />
          <Route
            path="/my-trips"
            element={
              <Guard>
                <Trips />
              </Guard>
            }
          />
          <Route
            path="/admin/flights"
            element={
              <Guard admin>
                <Admin key="flights" />
              </Guard>
            }
          />
          <Route
            path="/admin/bookings"
            element={
              <Guard admin>
                <Admin key="bookings" bookings />
              </Guard>
            }
          />
          <Route
            path="*"
            element={
              <>
                <h1>Page not found</h1>
                <Link to="/">Search flights</Link>
              </>
            }
          />
        </Routes>
      </main>
      <footer className="border-t border-line bg-surface">
        <div className="shell flex flex-wrap items-center justify-between gap-2 py-5 text-xs text-secondary">
          <b>FlyNest demo — no real tickets</b>
          <span>
            Web {import.meta.env.VITE_APP_VERSION || "0.1.0"} ·{" "}
            {import.meta.env.VITE_GIT_COMMIT || "local"}
            {v && " · Booking " + v}
          </span>
        </div>
      </footer>
    </>
  );
}
export default function App() {
  return (
    <BrowserRouter>
      <Layout />
    </BrowserRouter>
  );
}
