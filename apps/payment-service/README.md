# Simulated payment gateway

Node.js 22. Apply the numbered migrations to the payments database and supply the variables in `.env.example`. The gateway key signs payment references. The internal token authenticates booking-service requests. Run `npm ci`, `npm run lint`, `npm test`, and `npm start`. Payment and refund POSTs require an Idempotency-Key. Only published test cards simulate payments.

Every merge to `main` that changes this folder is tested, scanned, signed and released to DEV by Jenkins (T3.1.2).
