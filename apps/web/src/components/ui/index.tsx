import type {
  ButtonHTMLAttributes,
  HTMLAttributes,
  InputHTMLAttributes,
  ReactNode,
} from "react";

const buttonStyles = {
  primary: "btn-primary",
  secondary: "btn-secondary",
  danger: "btn-danger",
};

export function Button({
  variant = "secondary",
  className = "",
  ...props
}: ButtonHTMLAttributes<HTMLButtonElement> & {
  variant?: keyof typeof buttonStyles;
}) {
  return (
    <button
      className={["btn", buttonStyles[variant], className].join(" ")}
      {...props}
    />
  );
}

export function Card({
  className = "",
  ...props
}: HTMLAttributes<HTMLDivElement>) {
  return <div className={"card " + className} {...props} />;
}

export function Input(props: InputHTMLAttributes<HTMLInputElement>) {
  return <input {...props} className={"field " + (props.className || "")} />;
}

const statusColors: Record<string, string> = {
  CONFIRMED: "bg-success-soft text-success",
  SCHEDULED: "bg-success-soft text-success",
  HELD: "bg-warning-soft text-warning",
  DELAYED: "bg-warning-soft text-warning",
  CANCELLED: "bg-danger-soft text-danger",
  EXPIRED: "bg-quiet-soft text-quiet",
};
export function Badge({
  status,
  reference,
}: {
  status: string;
  reference?: string;
}) {
  const color = statusColors[status] ?? "bg-quiet-soft text-quiet";
  return (
    <span
      className={"badge " + color + (reference ? " font-mono text-base" : "")}
    >
      {reference ? reference + " · " + status : status}
    </span>
  );
}

export function PageHeader({
  title,
  children,
}: {
  title: ReactNode;
  children?: ReactNode;
}) {
  return (
    <div className="page-heading">
      <h1>{title}</h1>
      {children && <p className="mt-2 text-secondary">{children}</p>}
    </div>
  );
}

export function Skeleton() {
  return (
    <Card role="status" className="space-y-4 motion-safe:animate-pulse">
      <span className="sr-only">Loading…</span>
      <div aria-hidden="true" className="h-3 w-1/4 rounded-full bg-line" />
      <div
        aria-hidden="true"
        className="h-5 w-2/3 rounded-full bg-quiet-soft"
      />
      <div aria-hidden="true" className="h-3 w-1/2 rounded-full bg-line" />
    </Card>
  );
}

const steps = ["Passengers", "Payment", "Confirmed"] as const;
export function BookingSteps({ current }: { current: (typeof steps)[number] }) {
  return (
    <ol className="booking-steps" aria-label="Booking progress">
      {steps.map((label, i) => (
        <li
          key={label}
          aria-current={current === label ? "step" : undefined}
          className={
            i <= steps.indexOf(current) ? "text-accent" : "text-secondary"
          }
        >
          <span className="step-number">{i + 1}</span>
          {label}
        </li>
      ))}
    </ol>
  );
}
