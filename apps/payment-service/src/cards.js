import { createHash, randomInt } from "node:crypto";
import { problem } from "./problems.js";

export function invalid(field, message) {
  return problem("validation-error", { errors: [{ field, message }] });
}
export function amount(value) {
  if (
    typeof value !== "string" ||
    !/^(0|[1-9]\d{0,9})\.\d{2}$/.test(value) ||
    BigInt(value.replace(".", "")) === 0n
  )
    throw invalid(
      "amount_bdt",
      "must be a positive BDT amount with two decimals",
    );
  return BigInt(value.replace(".", ""));
}
export function reference(prefix) {
  const alphabet = "ABCDEFGHJKMNPQRSTUVWXYZ23456789";
  return (
    prefix +
    "-" +
    Array.from({ length: 10 }, () => alphabet[randomInt(alphabet.length)]).join(
      "",
    )
  );
}
export function hashPayment(body, last4) {
  return createHash("sha256")
    .update([body.booking_id, body.amount_bdt, body.currency, last4].join("|"))
    .digest("hex");
}
export function cardNumber(card) {
  const number =
    typeof card?.number === "string" ? card.number.replaceAll(" ", "") : "";
  if (!/^\d{13,19}$/.test(number))
    throw invalid("card.number", "invalid card number");
  return number;
}
export function decide(card, now = new Date()) {
  const number = cardNumber(card);
  let sum = 0;
  [...number].reverse().forEach((char, i) => {
    let digit = Number(char);
    if (i % 2) {
      digit *= 2;
      if (digit > 9) digit -= 9;
    }
    sum += digit;
  });
  if (sum % 10) throw invalid("card.number", "invalid checksum");
  if (
    !Number.isInteger(card.expiry_month) ||
    card.expiry_month < 1 ||
    card.expiry_month > 12
  )
    throw invalid("card.expiry_month", "must be 1–12");
  if (!Number.isInteger(card.expiry_year) || card.expiry_year < 1)
    throw invalid("card.expiry_year", "must be a year");
  if (typeof card.cvc !== "string" || !/^\d{3}$/.test(card.cvc))
    throw invalid("card.cvc", "must have three digits");
  if (
    typeof card.holder_name !== "string" ||
    [...card.holder_name].length < 2 ||
    [...card.holder_name].length > 80
  )
    throw invalid("card.holder_name", "must have 2–80 characters");
  let reason = null;
  if (
    card.expiry_year * 12 + card.expiry_month <
    now.getUTCFullYear() * 12 + now.getUTCMonth() + 1
  )
    reason = "expired_card";
  else if (number === "4000000000000002") reason = "card_declined";
  else if (number === "4000000000009995") reason = "insufficient_funds";
  else if (!["4242424242424242", "4000000000000259"].includes(number))
    reason = "unsupported_test_card";
  return {
    status: reason ? "DECLINED" : "APPROVED",
    decline_reason: reason,
    card_last4: number.slice(-4),
    card_brand: number.startsWith("4") ? "visa" : "unknown",
    slow: number === "4000000000000259",
  };
}
