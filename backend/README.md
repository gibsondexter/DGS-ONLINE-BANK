# Backend database setup

The Node API is the only application data/authentication entry point. Supabase
hosts its PostgreSQL database; the Flutter app does not connect to PostgreSQL
directly.

1. In Supabase, open **Connect** and copy a PostgreSQL connection URI. For
   local migrations, prefer the direct connection when available; otherwise
   use the shared **Session pooler** URI (port `5432`), not the transaction
   pooler.
2. Copy `.env.example` to `.env` and set `DATABASE_URL` to that URI,
   `DATABASE_SSL=true`, and the required `JWT_SECRET`. Keep `.env` and database
   credentials out of source control and out of the Flutter app.
3. If Node reports a self-signed certificate chain, download the project's
   root certificate in **Database Settings → SSL Configuration**. Save it as
   `backend/supabase-ca.crt` and set `DATABASE_SSL_CA=supabase-ca.crt`.
   Certificate verification remains enabled; do not disable it to bypass the
   error.
4. Install backend dependencies with `npm install`.
5. Apply the schema with `npm run db:migrate`.
6. Start the API with `npm start`. Startup checks the database connection
   before accepting requests; `/health` also checks database availability.

Native Flutter clients do not send browser origins. For local Flutter Web,
`CORS_ORIGINS=*` allows any local origin. For production Flutter Web, set
`CORS_ORIGINS` to the exact trusted web app origin or comma-separated origins.

The migration creates the API-owned `users`, `email_login_otps`,
`password_reset_otps`, `savings_plans`, and `payment_transactions` tables.
User authentication and row access continue through the Node API; Supabase
Auth and direct client-side table access are not enabled by this setup.

## Admin dashboard

Set the initial owner's existing account address in the server's
comma-separated `ADMIN_EMAILS` setting, restart the API, and sign in again.
This bootstrap allowlist is checked by the API; the Flutter client cannot
grant itself admin privileges. A bootstrap owner can promote other existing
accounts from the Administrators section. Promotions are stored in the
database and written to `admin_audit_logs`. Customer support can search by
name, email, or phone, inspect savings balances and successful transaction history,
filter by date range, and download a
CSV from Flutter Web. Administrator removal is not exposed in the dashboard.

## Google sign-in

Create a Google OAuth **Web application** client in Google Cloud. Add the
local Flutter origins `http://localhost` and `http://localhost:7357` to its
authorized JavaScript origins. Add the deployed web app's exact HTTPS origin
there too. If the OAuth consent screen is in testing mode, add the Google
account you are signing in with as a test user. Run Flutter with
`--dart-define=GOOGLE_CLIENT_ID=<web-client-id>` and set the same ID in
`GOOGLE_CLIENT_IDS` in the backend environment. Start Chrome with a fixed
port and explicitly point it at the local API:

```powershell
flutter run -d chrome --web-hostname localhost --web-port 7357 `
  --dart-define=API_BASE_URL=http://localhost:3000/api `
  --dart-define=GOOGLE_CLIENT_ID=<web-client-id>
```

Google ID tokens are verified by the API before a user record or session is
created. The API base URL automatically adds `/api` and converts the Android
emulator host `10.0.2.2` to `localhost` when running in Chrome.

## PayChangu return and webhook configuration

Set the Render variables to:

```text
PAYCHANGU_CALLBACK_URL=https://dgs-online-bank.onrender.com/api/paychangu/callback
PAYCHANGU_RETURN_URL=https://dgs-online-bank.onrender.com/api/paychangu/return
```

In PayChangu **Settings → API & Webhooks**, set the webhook URL to
`https://dgs-online-bank.onrender.com/api/paychangu/webhook`. Set
`PAYCHANGU_WEBHOOK_SECRET` in Render to the separate webhook/web secret shown
in that PayChangu settings area; do not copy `PAYCHANGU_SECRET_KEY` into it.
The callback and return pages only pass the transaction reference back to the
app. The app calls the authenticated transaction endpoint, which verifies the
payment with PayChangu before the API updates the savings balance.

### Payouts

Customer withdrawals use PayChangu's bank or mobile-money payout APIs from the
server. PayChangu must activate API payouts for the merchant account, complete
its KYC requirements, and have enough transferable funds in its main balance.
The customer enters the payout amount and destination; the API sends that exact
amount and reduces the savings-plan balance only after PayChangu reports a
successful payout. PayChangu's payout fee is charged according to the merchant
account's payout terms and may be deducted from the merchant's PayChangu balance.
Configure the PayChangu webhook URL above to receive payout status updates.
