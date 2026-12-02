export interface User {
  id: string;
  email: string;
  full_name: string;
  role: "customer" | "admin";
}
export interface Airport {
  code: string;
  name: string;
  city: string;
}
export interface Fare {
  class: string;
  fare_bdt: string;
  currency: string;
  seats_left: number;
}
export interface Flight {
  flight_id: string;
  flight_no: string;
  origin: string;
  destination: string;
  departs_at: string;
  arrives_at: string;
  aircraft: string;
  status: string;
  duration_minutes: number;
  fares: Fare[];
}
export interface Passenger {
  seat_number?: string;
  full_name: string;
  date_of_birth: string;
  phone: string;
}
export interface CabinSeat {
  seat_number: string;
  class: "ECONOMY" | "BUSINESS";
  row: number;
  col: number;
  width: number;
  position: "window" | "aisle" | "middle";
  available: boolean;
}
export interface Booking {
  pnr: string;
  status: string;
  flight: Pick<
    Flight,
    | "flight_id"
    | "flight_no"
    | "origin"
    | "destination"
    | "departs_at"
    | "arrives_at"
  >;
  fare_class: string;
  seats: number;
  unit_fare_bdt: string;
  total_bdt: string;
  contact_email: string;
  passengers: Passenger[];
  hold_expires_at: string;
  refund_bdt: string | null;
  payment_ref: string | null;
  refund_preview_bdt: string | null;
}
export interface Page<T> {
  items: T[];
  page: number;
  size: number;
  total: number;
}
export interface Problem {
  title: string;
  detail: string;
  status: number;
  type: string;
  request_id?: string;
  errors?: { field: string; message: string }[];
}
export interface Session {
  access_token: string;
  user: User;
}
