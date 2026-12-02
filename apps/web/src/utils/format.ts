export function money(value: string, quantity = 1) {
  const [taka, fraction = "00"] = value.split(".");
  const poisha = (BigInt(taka) * 100n + BigInt(fraction)) * BigInt(quantity);
  return (
    "৳" +
    (poisha / 100n).toLocaleString("en-US") +
    "." +
    (poisha % 100n).toString().padStart(2, "0")
  );
}
export function dateTime(s: string) {
  return new Intl.DateTimeFormat("en-GB", {
    timeZone: "Asia/Dhaka",
    weekday: "short",
    day: "2-digit",
    month: "short",
    year: "numeric",
    hour: "2-digit",
    minute: "2-digit",
    hour12: false,
  }).format(new Date(s));
}
export function dhakaDate(offset = 0) {
  const now = new Date(Date.now() + offset * 86400000);
  return new Intl.DateTimeFormat("en-CA", {
    timeZone: "Asia/Dhaka",
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
  }).format(now);
}
export function time(s: string) {
  return new Intl.DateTimeFormat("en-GB", {
    timeZone: "Asia/Dhaka",
    hour: "2-digit",
    minute: "2-digit",
  }).format(new Date(s));
}
