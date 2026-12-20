# DGS Online Bank

## Render API

The Node.js API lives in `backend/` and uses PostgreSQL. It implements the
authentication, savings-plan, deposit, and admin-reporting routes used by the
Flutter app. Deposits are credited to a selected savings plan only after
PayChangu verification. Eligible customers can submit a withdrawal request to a
bank account or mobile money destination; requests remain pending until an
actual payout is confirmed. A PayChangu disbursement integration is not yet
configured, so the API does not claim to send withdrawal funds.

Savings plan readiness notifications are sent by email when an amount target or
withdrawal date is reached. The API checks for newly eligible plans once per
minute, so configure the SMTP environment variables for these notifications.
Customer statements include successful transactions only; pending withdrawals
are not shown as paid.

### Run locally

1. Install Node.js 20 or newer and PostgreSQL.
2. In `backend/`, copy `.env.example` to `.env` and set `DATABASE_URL` and a
   random `JWT_SECRET` of at least 32 characters.
3. Run `npm install`, `npm run db:migrate`, then `npm test`.
4. Start the API with `npm run dev`. The health check is at
   `http://localhost:3000/health`.
5. Run the Flutter app with
   `flutter run --dart-define=API_BASE_URL=http://10.0.2.2:3000/api` when using
   the Android emulator. For a physical device or another platform, set
   `API_BASE_URL` to an address reachable from that device.

### Deploy to Render

1. Create a Render PostgreSQL database and a Web Service from this repository.
2. Set the Web Service **Root Directory** to `backend`, **Build Command** to
   `npm install`, and **Start Command** to `npm start`.
3. Add `DATABASE_URL` from the Render database and a unique, random
   `JWT_SECRET` (at least 32 characters) as service environment variables.
4. Set the pre-deploy command to `npm run db:migrate` so the schema is applied
   before each deployment. Do not expose the database or JWT secret to Flutter.
5. Build the Flutter app with
   `flutter build <platform> --dart-define=API_BASE_URL=https://<service>.onrender.com/api`.

The Render health check path is `/health`. The API has a 1-hour bearer token,
rate-limited sign-up/login routes, and restricts savings-plan reads/writes to
the authenticated account.

The first administrator can be seeded through the migration environment variables
`BOOTSTRAP_ADMIN_EMAIL`, `BOOTSTRAP_ADMIN_FULL_NAME`, and
`BOOTSTRAP_ADMIN_PASSWORD`. Set `ADMIN_EMAILS` to the same owner email so it is
recognized as a bootstrap administrator. Existing account emails can then be
promoted from the Flutter admin dashboard under **Administrators**.
