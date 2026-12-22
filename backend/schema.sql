CREATE TABLE IF NOT EXISTS users (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  email TEXT NOT NULL,
  password_hash TEXT,
  full_name TEXT NOT NULL,
  phone_number TEXT,
  profile_picture_url TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

ALTER TABLE users ALTER COLUMN password_hash DROP NOT NULL;
ALTER TABLE users
  ADD COLUMN IF NOT EXISTS role TEXT NOT NULL DEFAULT 'customer'
  CHECK (role IN ('customer', 'admin'));

CREATE UNIQUE INDEX IF NOT EXISTS users_email_lower_unique
  ON users (LOWER(email));

CREATE INDEX IF NOT EXISTS users_role_idx ON users (role);

CREATE TABLE IF NOT EXISTS email_login_otps (
  user_id UUID PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
  code_hash TEXT NOT NULL,
  expires_at TIMESTAMPTZ NOT NULL,
  attempts INTEGER NOT NULL DEFAULT 0 CHECK (attempts >= 0),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS password_reset_otps (
  user_id UUID PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
  code_hash TEXT NOT NULL,
  expires_at TIMESTAMPTZ NOT NULL,
  attempts INTEGER NOT NULL DEFAULT 0 CHECK (attempts >= 0),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS savings_plans (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  name TEXT NOT NULL,
  target_amount NUMERIC(14, 2) CHECK (target_amount IS NULL OR target_amount > 0),
  target_date DATE,
  current_balance NUMERIC(14, 2) NOT NULL DEFAULT 0 CHECK (current_balance >= 0),
  daily_amount NUMERIC(14, 2) NOT NULL DEFAULT 0 CHECK (daily_amount >= 0),
  type TEXT NOT NULL CHECK (type IN ('amountReached', 'dateReached')),
  is_locked BOOLEAN NOT NULL DEFAULT TRUE,
  ready_email_sent_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

ALTER TABLE savings_plans
  ADD COLUMN IF NOT EXISTS ready_email_sent_at TIMESTAMPTZ;

ALTER TABLE savings_plans ALTER COLUMN target_amount DROP NOT NULL;
ALTER TABLE savings_plans
  DROP CONSTRAINT IF EXISTS savings_plans_target_amount_check;
ALTER TABLE savings_plans
  ADD CONSTRAINT savings_plans_target_amount_check
  CHECK (target_amount IS NULL OR target_amount > 0);

CREATE INDEX IF NOT EXISTS savings_plans_user_created_idx
  ON savings_plans (user_id, created_at DESC);
CREATE UNIQUE INDEX IF NOT EXISTS savings_plans_one_per_user_unique
  ON savings_plans (user_id);

CREATE TABLE IF NOT EXISTS payment_transactions (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  plan_id UUID REFERENCES savings_plans(id) ON DELETE SET NULL,
  transaction_type TEXT NOT NULL DEFAULT 'deposit'
    CHECK (transaction_type IN ('deposit', 'withdrawal')),
  destination_type TEXT CHECK (destination_type IN ('bank', 'mobile_money')),
  destination_details TEXT,
  destination_name TEXT,
  payout_provider_id TEXT,
  return_origin TEXT,
  tx_ref TEXT NOT NULL UNIQUE,
  provider_reference TEXT UNIQUE,
  amount NUMERIC(14, 2) NOT NULL CHECK (amount > 0),
  currency TEXT NOT NULL CHECK (currency IN ('MWK', 'USD')),
  status TEXT NOT NULL CHECK (status IN ('pending', 'success', 'failed')),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

ALTER TABLE payment_transactions
  ADD COLUMN IF NOT EXISTS plan_id UUID REFERENCES savings_plans(id) ON DELETE SET NULL;
ALTER TABLE payment_transactions
  ADD COLUMN IF NOT EXISTS transaction_type TEXT NOT NULL DEFAULT 'deposit'
  CHECK (transaction_type IN ('deposit', 'withdrawal'));
ALTER TABLE payment_transactions
  ADD COLUMN IF NOT EXISTS destination_type TEXT
  CHECK (destination_type IN ('bank', 'mobile_money'));
ALTER TABLE payment_transactions
  ADD COLUMN IF NOT EXISTS destination_details TEXT;
ALTER TABLE payment_transactions
  ADD COLUMN IF NOT EXISTS destination_name TEXT;
ALTER TABLE payment_transactions
  ADD COLUMN IF NOT EXISTS payout_provider_id TEXT;
ALTER TABLE payment_transactions
  ADD COLUMN IF NOT EXISTS return_origin TEXT;

CREATE INDEX IF NOT EXISTS payment_transactions_user_created_idx
  ON payment_transactions (user_id, created_at DESC);
CREATE INDEX IF NOT EXISTS payment_transactions_created_status_idx
  ON payment_transactions (created_at DESC, status);
DROP INDEX IF EXISTS payment_transactions_one_active_withdrawal_per_plan_unique;
CREATE UNIQUE INDEX IF NOT EXISTS payment_transactions_one_pending_withdrawal_per_plan_unique
  ON payment_transactions (plan_id)
  WHERE transaction_type = 'withdrawal' AND status = 'pending';

CREATE TABLE IF NOT EXISTS admin_audit_logs (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  admin_user_id UUID NOT NULL REFERENCES users(id) ON DELETE RESTRICT,
  target_user_id UUID REFERENCES users(id) ON DELETE SET NULL,
  action TEXT NOT NULL,
  details JSONB NOT NULL DEFAULT '{}'::jsonb,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

ALTER TABLE admin_audit_logs
  ADD COLUMN IF NOT EXISTS target_user_id UUID REFERENCES users(id) ON DELETE SET NULL;
ALTER TABLE admin_audit_logs
  ADD COLUMN IF NOT EXISTS details JSONB NOT NULL DEFAULT '{}'::jsonb;

CREATE INDEX IF NOT EXISTS admin_audit_logs_created_idx
  ON admin_audit_logs (created_at DESC);

