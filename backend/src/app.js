const bcrypt = require('bcryptjs');
const cors = require('cors');
const {
  createHmac,
  randomUUID,
  timingSafeEqual,
} = require('node:crypto');
const express = require('express');
const { rateLimit } = require('express-rate-limit');
const helmet = require('helmet');
const { OAuth2Client } = require('google-auth-library');
const { z } = require('zod');
const { createToken, requireAuth } = require('./auth');
const googleOAuthClient = new OAuth2Client();

const signUpSchema = z.object({
  email: z.string().trim().email().max(254),
  password: z.string().min(8).max(128),
  full_name: z.string().trim().min(3).max(120),
  phone_number: z.string().trim().min(7).max(32),
});

const signInSchema = z.object({
  email: z.string().trim().email().max(254),
  password: z.string().min(1).max(128),
});

const googleSignInSchema = z.object({
  id_token: z.string().min(1).max(8192),
});

const verifyOtpSchema = z.object({
  email: z.string().trim().email().max(254),
  code: z.string().regex(/^\d{6}$/),
});

const resetPasswordSchema = z.object({
  email: z.string().trim().email().max(254),
  code: z.string().regex(/^\d{6}$/),
  new_password: z.string().min(8).max(128),
});

const savingsPlanSchema = z.object({
  name: z.string().trim().min(1).max(100),
  target_amount: z.union([
    z.coerce.number().finite().positive(),
    z.null(),
  ]).optional(),
  target_date: z.string().date().nullable().optional(),
  daily_amount: z.coerce.number().finite().nonnegative().default(0),
  type: z.enum(['amountReached', 'dateReached']),
}).superRefine((plan, context) => {
  if (plan.type === 'amountReached' && plan.target_amount == null) {
    context.addIssue({
      code: 'custom',
      path: ['target_amount'],
      message: 'A target amount is required for amount-based plans.',
    });
  }
  if (plan.type === 'dateReached' && !plan.target_date) {
    context.addIssue({
      code: 'custom',
      path: ['target_date'],
      message: 'A target date is required for date-based plans.',
    });
  }
});

const depositSchema = z.object({
  amount: z.coerce.number().int().positive().max(100000000),
  plan_id: z.string().uuid(),
});

const withdrawalSchema = z.object({
  plan_id: z.string().uuid(),
  amount: z.coerce.number().int().positive().max(100000000),
  destination_type: z.enum(['bank', 'mobile_money']),
  destination_details: z.string().trim().min(5).max(160),
  destination_name: z.string().trim().min(2).max(120).optional(),
  payout_provider_id: z.string().uuid(),
}).superRefine((withdrawal, context) => {
  if (
    withdrawal.destination_type === 'mobile_money' &&
    !/^(?:\+265|0)?\d{9}$/.test(withdrawal.destination_details.replace(/[\s-]/g, ''))
  ) {
    context.addIssue({
      code: 'custom',
      path: ['destination_details'],
      message: 'Enter a valid Malawi mobile money number.',
    });
  }
});

const paymentWebhookSchema = z.object({
  tx_ref: z.string().min(1).max(128).optional(),
  charge_id: z.string().min(1).max(128).optional(),
  event_type: z.string().max(64).optional(),
}).refine((payload) => payload.tx_ref || payload.charge_id);

const paymentReturnSchema = z.object({
  tx_ref: z.string().uuid(),
  status: z.string().max(32).optional(),
  dgs_origin: z.string().url().optional(),
});

const adminDateQuerySchema = z.object({
  date: z.string().date(),
});

const adminCustomerStatementQuerySchema = z.object({
  from_date: z.string().date().optional(),
  to_date: z.string().date().optional(),
}).refine(
  ({ from_date: fromDate, to_date: toDate }) =>
    !fromDate || !toDate || fromDate <= toDate,
  { message: 'from_date must not be after to_date.' },
);

const adminPromotionSchema = z.object({
  email: z.string().trim().email().max(254),
});

const adminPasswordResetSchema = z.object({
  email: z.string().trim().email().max(254),
  new_password: z.string().min(8).max(128),
});

const adminListQuerySchema = z.object({
  limit: z.coerce.number().int().min(1).max(100).default(50),
  offset: z.coerce.number().int().min(0).default(0),
});

const adminCustomersQuerySchema = adminListQuerySchema.extend({
  search: z.string().trim().max(254).optional(),
});

function getAdminEmails() {
  return new Set(
    (process.env.ADMIN_EMAILS || '')
      .split(',')
      .map((email) => email.trim().toLowerCase())
      .filter(Boolean),
  );
}

function isAdminEmail(email) {
  return getAdminEmails().has(String(email || '').toLowerCase());
}

function isAdminUser(user) {
  return user?.role === 'admin' || isAdminEmail(user?.email);
}

function hashOtp(code) {
  return createHmac('sha256', process.env.JWT_SECRET).update(code).digest('hex');
}

async function verifyGoogleIdentityToken(idToken) {
  const clientIds = (process.env.GOOGLE_CLIENT_IDS || '')
    .split(',')
    .map((clientId) => clientId.trim())
    .filter(Boolean);
  if (clientIds.length === 0) {
    throw configurationError('Google sign-in is not configured on the server.');
  }

  let payload;
  try {
    const ticket = await googleOAuthClient.verifyIdToken({
      idToken,
      audience: clientIds,
    });
    payload = ticket.getPayload();
  } catch {
    const error = new Error('Google identity token is invalid or expired.');
    error.statusCode = 401;
    throw error;
  }

  if (
    !payload ||
    !payload.sub ||
    !payload.email ||
    payload.email_verified !== true
  ) {
    const error = new Error('A verified Google email address is required.');
    error.statusCode = 401;
    throw error;
  }
  return payload;
}

function configurationError(message) {
  const error = new Error(message);
  error.statusCode = 503;
  return error;
}

async function initiatePayChanguPayment({
  amount,
  txRef,
  email,
  fullName,
  returnOrigin,
}) {
  const {
    PAYCHANGU_SECRET_KEY: secretKey,
    PAYCHANGU_CALLBACK_URL: callbackUrl,
    PAYCHANGU_RETURN_URL: returnUrl,
  } = process.env;
  if (!secretKey || !callbackUrl || !returnUrl) {
    throw configurationError('PayChangu checkout is not configured on the server.');
  }
  for (const paymentUrl of [callbackUrl, returnUrl]) {
    try {
      if (new URL(paymentUrl).protocol !== 'https:') {
        throw new Error();
      }
    } catch {
      throw configurationError('PayChangu callback and return URLs must use HTTPS.');
    }
  }

  const [firstName = 'Customer', ...lastNameParts] = fullName.trim().split(/\s+/);
  const callback = new URL(callbackUrl);
  const returnPage = new URL(returnUrl);
  if (returnOrigin) {
    callback.searchParams.set('dgs_origin', returnOrigin);
    returnPage.searchParams.set('dgs_origin', returnOrigin);
  }
  const response = await fetch('https://api.paychangu.com/payment', {
    method: 'POST',
    headers: {
      Accept: 'application/json',
      Authorization: `Bearer ${secretKey}`,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({
      amount: String(amount),
      currency: 'MWK',
      email,
      first_name: firstName,
      ...(lastNameParts.length > 0
        ? { last_name: lastNameParts.join(' ') }
        : {}),
      callback_url: callback.toString(),
      return_url: returnPage.toString(),
      tx_ref: txRef,
      customization: {
        title: 'DGS Online Bank deposit',
        description: 'Deposit to your DGS Online Bank account',
      },
    }),
    signal: AbortSignal.timeout(15000),
  });
  const payload = await response.json();
  if (!response.ok || payload.status !== 'success') {
    throw new Error('PayChangu could not start this payment. Please try again.');
  }

  const checkoutUrl = payload.data?.checkout_url;
  const returnedTxRef = payload.data?.data?.tx_ref;
  let parsedCheckoutUrl;
  try {
    parsedCheckoutUrl = new URL(checkoutUrl);
  } catch {
    throw new Error('PayChangu returned an invalid checkout link.');
  }
  if (
    parsedCheckoutUrl.protocol !== 'https:' ||
    !['checkout.paychangu.com', 'test-checkout.paychangu.com'].includes(
      parsedCheckoutUrl.hostname,
    ) ||
    returnedTxRef !== txRef
  ) {
    throw new Error('PayChangu returned invalid checkout details.');
  }

  return checkoutUrl;
}

async function verifyPayChanguPayment(txRef) {
  const secretKey = process.env.PAYCHANGU_SECRET_KEY;
  if (!secretKey) {
    throw configurationError('PayChangu checkout is not configured on the server.');
  }

  const response = await fetch(
    `https://api.paychangu.com/verify-payment/${encodeURIComponent(txRef)}`,
    {
      headers: {
        Accept: 'application/json',
        Authorization: `Bearer ${secretKey}`,
      },
      signal: AbortSignal.timeout(15000),
    },
  );
  const payload = await response.json();
  if (!response.ok || payload.status !== 'success' || !payload.data) {
    throw new Error('PayChangu could not verify this payment yet.');
  }
  return payload.data;
}

async function getPayChanguPayoutOptions() {
  const [banksResponse, operatorsResponse] = await Promise.all([
    fetch('https://api.paychangu.com/direct-charge/payouts/supported-banks?currency=MWK', {
      headers: { Accept: 'application/json' },
      signal: AbortSignal.timeout(15000),
    }),
    fetch('https://api.paychangu.com/mobile-money/', {
      headers: { Accept: 'application/json' },
      signal: AbortSignal.timeout(15000),
    }),
  ]);
  const [banks, operators] = await Promise.all([
    banksResponse.json(),
    operatorsResponse.json(),
  ]);
  if (!banksResponse.ok || !operatorsResponse.ok ||
      banks.status !== 'success' || operators.status !== 'success') {
    throw new Error('PayChangu payout destinations are unavailable.');
  }
  return {
    banks: (banks.data || []).map(({ uuid, name }) => ({ id: uuid, name })),
    mobile_money: (operators.data || [])
      .filter((operator) =>
        operator.supports_withdrawals === true &&
        ['airtel money', 'tnm mpamba'].includes(String(operator.name).toLowerCase()))
      .map(({ ref_id, name }) => ({ id: ref_id, name })),
  };
}

async function initiatePayChanguPayout({
  amount,
  chargeId,
  type,
  providerId,
  destinationDetails,
  destinationName,
  email,
}) {
  const secretKey = process.env.PAYCHANGU_SECRET_KEY;
  if (!secretKey) {
    const error = configurationError('PayChangu payouts are not configured on the server.');
    error.definitive = true;
    throw error;
  }
  const isBank = type === 'bank';
  const body = isBank
    ? {
        payout_method: 'bank_transfer',
        bank_uuid: providerId,
        amount: String(amount),
        charge_id: chargeId,
        bank_account_name: destinationName,
        bank_account_number: destinationDetails,
        email,
      }
    : {
        mobile: destinationDetails,
        mobile_money_operator_ref_id: providerId,
        amount: String(amount),
        charge_id: chargeId,
        email,
      };
  const response = await fetch(
    isBank
      ? 'https://api.paychangu.com/direct-charge/payouts/initialize'
      : 'https://api.paychangu.com/mobile-money/payouts/initialize',
    {
      method: 'POST',
      headers: {
        Accept: 'application/json',
        Authorization: `Bearer ${secretKey}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify(body),
      signal: AbortSignal.timeout(20000),
    },
  );
  const payload = await response.json();
  if (!response.ok || payload.status !== 'success') {
    const error = new Error('PayChangu could not submit this payout. Check payout access and available balance.');
    error.definitive = true;
    throw error;
  }
  return payload.data?.transaction || payload.data;
}

async function verifyPayChanguPayout(chargeId, type) {
  const secretKey = process.env.PAYCHANGU_SECRET_KEY;
  if (!secretKey) throw configurationError('PayChangu payouts are not configured on the server.');
  const path = type === 'bank'
    ? `/direct-charge/transactions/${encodeURIComponent(chargeId)}/details`
    : `/mobile-money/payments/${encodeURIComponent(chargeId)}/details`;
  const response = await fetch(`https://api.paychangu.com${path}`, {
    headers: {
      Accept: 'application/json',
      Authorization: `Bearer ${secretKey}`,
    },
    signal: AbortSignal.timeout(15000),
  });
  const payload = await response.json();
  if (!response.ok || !payload.data) {
    throw new Error('PayChangu could not verify this payout yet.');
  }
  return payload.data;
}

function isValidWebhookSignature(rawBody, signature, secret) {
  if (typeof signature !== 'string' || !/^[a-f0-9]{64}$/i.test(signature)) {
    return false;
  }
  const expected = createHmac('sha256', secret).update(rawBody).digest();
  const provided = Buffer.from(signature, 'hex');
  return provided.length === expected.length && timingSafeEqual(expected, provided);
}

function parsePayChanguReturn(req) {
  const params = { ...req.query, ...(req.body || {}) };
  return paymentReturnSchema.safeParse({
    tx_ref: params?.tx_ref,
    status: params?.status,
    dgs_origin: params?.dgs_origin,
  });
}

function renderPayChanguReturnPage(res, txRef, providerStatus) {
  const status = ['success', 'failed', 'pending'].includes(providerStatus)
    ? providerStatus
    : 'pending';
  const appLink = new URL('dgs-online-bank://payment-return');
  appLink.searchParams.set('tx_ref', txRef);
  appLink.searchParams.set('status', status);
  const escapedLink = appLink.toString().replaceAll('&', '&amp;').replaceAll('"', '&quot;');

  res.set('Cache-Control', 'no-store');
  return res.status(200).type('html').send(`<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Return to DGS Online Bank</title></head><body>
<main><h1>Payment update received</h1>
<p>Return to DGS Online Bank to check the verified payment status. This page does not confirm or credit a deposit.</p>
<p><a href="${escapedLink}">Return to DGS Online Bank</a></p>
<p>You can close this page and return to the app if the link does not open it.</p></main>
</body></html>`);
}

function createApp(
  pool,
  {
    verifyGoogleToken = verifyGoogleIdentityToken,
    initiatePayment = initiatePayChanguPayment,
    verifyPayment = verifyPayChanguPayment,
    payoutOptions = getPayChanguPayoutOptions,
    initiatePayout = initiatePayChanguPayout,
    verifyPayout = verifyPayChanguPayout,
  } = {},
) {
  const app = express();
  const configuredOrigins = (process.env.CORS_ORIGINS || '')
    .split(',')
    .map((origin) => origin.trim())
    .filter(Boolean);
  const allowAllOrigins = configuredOrigins.includes('*');

  function trustedBrowserOrigin(origin) {
    if (!origin) return null;
    try {
      const parsed = new URL(origin);
      const localHost = ['localhost', '127.0.0.1', '[::1]'].includes(
        parsed.hostname,
      );
      const isAllowed = configuredOrigins.includes(origin) || localHost;
      if (
        parsed.origin !== origin ||
        (parsed.protocol !== 'https:' &&
          !(localHost && parsed.protocol === 'http:')) ||
        !isAllowed
      ) {
        return null;
      }
      return parsed.origin;
    } catch {
      return null;
    }
  }

  app.disable('x-powered-by');
  app.set('trust proxy', 1);
  app.use(helmet());
  app.use(cors({
    origin(origin, callback) {
      let isLocalDevelopmentOrigin = false;
      if (origin) {
        try {
          const hostname = new URL(origin).hostname;
          isLocalDevelopmentOrigin = [
            'localhost',
            '127.0.0.1',
            '[::1]',
          ].includes(hostname);
        } catch {
          isLocalDevelopmentOrigin = false;
        }
      }
      if (
        !origin ||
        allowAllOrigins ||
        configuredOrigins.includes(origin) ||
        isLocalDevelopmentOrigin
      ) {
        return callback(null, true);
      }
      return callback(new Error('Origin is not allowed by CORS.'));
    },
  }));

  app.post(
    '/api/paychangu/webhook',
    express.raw({ type: 'application/json', limit: '32kb' }),
    async (req, res, next) => {
      const webhookSecret = process.env.PAYCHANGU_WEBHOOK_SECRET;
      if (!webhookSecret) {
        return res.status(503).json({ error: 'Payment webhook is not configured.' });
      }
      if (!Buffer.isBuffer(req.body)) {
        return res.status(400).json({ error: 'Webhook payload must be JSON.' });
      }
      if (!isValidWebhookSignature(req.body, req.get('signature'), webhookSecret)) {
        return res.status(401).json({ error: 'Invalid payment webhook signature.' });
      }

      let webhookPayload;
      try {
        webhookPayload = JSON.parse(req.body.toString());
      } catch {
        return res.status(400).json({ error: 'Invalid payment webhook JSON.' });
      }
      const parsed = paymentWebhookSchema.safeParse(webhookPayload);
      if (!parsed.success) {
        return res.status(400).json({ error: 'Invalid payment webhook payload.' });
      }

      try {
        const transactionResult = await pool.query(
          `SELECT id, tx_ref, amount, currency, status, transaction_type,
                  destination_type, plan_id
           FROM payment_transactions
           WHERE tx_ref = $1`,
          [parsed.data.tx_ref || parsed.data.charge_id],
        );
        const transaction = transactionResult.rows[0];
        if (!transaction) {
          return res.status(404).json({ error: 'Payment transaction not found.' });
        }
        if (transaction.transaction_type === 'withdrawal') {
          await verifyAndUpdatePayout(pool, verifyPayout, transaction);
        } else {
          await verifyAndUpdatePayment(pool, verifyPayment, transaction);
        }
        return res.status(200).json({ success: true });
      } catch (error) {
        return next(error);
      }
    },
  );
  app.use(express.json({ limit: '2mb' }));
  app.use(express.urlencoded({ extended: false, limit: '32kb' }));

  const handlePayChanguReturn = async (req, res, next) => {
    const parsed = parsePayChanguReturn(req);
    if (!parsed.success) {
      return res.status(400).type('text/plain').send('Invalid PayChangu return details.');
    }
    try {
      const returnOrigin = trustedBrowserOrigin(parsed.data.dgs_origin);
      if (returnOrigin) {
        const appUrl = new URL(returnOrigin);
        appUrl.searchParams.set('payment_tx_ref', parsed.data.tx_ref);
        const providerStatus = ['success', 'failed', 'pending'].includes(
          parsed.data.status,
        )
          ? parsed.data.status
          : 'pending';
        appUrl.searchParams.set('payment_status', providerStatus);
        res.set('Cache-Control', 'no-store');
        return res.redirect(303, appUrl.toString());
      }
      return renderPayChanguReturnPage(
        res,
        parsed.data.tx_ref,
        parsed.data.status,
      );
    } catch (error) {
      return next(error);
    }
  };
  app.route('/api/paychangu/callback')
    .get(handlePayChanguReturn)
    .post(handlePayChanguReturn);
  app.route('/api/paychangu/return')
    .get(handlePayChanguReturn)
    .post(handlePayChanguReturn);

  app.get('/health', async (_req, res, next) => {
    try {
      await pool.query('SELECT 1');
      return res.json({ status: 'ok' });
    } catch (error) {
      return next(error);
    }
  });

  const authRateLimit = rateLimit({
    windowMs: 15 * 60 * 1000,
    limit: 20,
    standardHeaders: 'draft-7',
    legacyHeaders: false,
  });
  const authRouter = express.Router();
  authRouter.use(authRateLimit);

  authRouter.post('/signup', async (req, res, next) => {
    const parsed = signUpSchema.safeParse(req.body);
    if (!parsed.success) {
      return res.status(400).json({ error: 'Invalid sign-up details.', details: parsed.error.flatten() });
    }

    try {
      const {
        email,
        password,
        full_name: fullName,
        phone_number: phoneNumber,
      } = parsed.data;
      const passwordHash = await bcrypt.hash(password, 12);
      const result = await pool.query(
        `INSERT INTO users (email, password_hash, full_name, phone_number)
         VALUES (LOWER($1), $2, $3, $4)
         ON CONFLICT DO NOTHING
         RETURNING id, email, full_name, phone_number, profile_picture_url, created_at, role`,
        [email, passwordHash, fullName, phoneNumber],
      );
      if (result.rowCount === 0) {
        return res.status(409).json({ error: 'An account with that email already exists.' });
      }

      const user = toUserJson(result.rows[0]);
      return res.status(201).json({ user });
    } catch (error) {
      return next(error);
    }
  });

  authRouter.post('/google', async (req, res, next) => {
    const parsed = googleSignInSchema.safeParse(req.body);
    if (!parsed.success) {
      return res.status(400).json({ error: 'A Google identity token is required.' });
    }

    try {
      const identity = await verifyGoogleToken(parsed.data.id_token);
      const email = identity.email.trim().toLowerCase();
      const fullName =
        typeof identity.name === 'string' && identity.name.trim()
          ? identity.name.trim().slice(0, 120)
          : email.split('@')[0];

      const insertResult = await pool.query(
        `INSERT INTO users (email, password_hash, full_name)
         VALUES (LOWER($1), NULL, $2)
         ON CONFLICT DO NOTHING
         RETURNING id, email, full_name, phone_number, profile_picture_url, created_at, role`,
        [email, fullName],
      );
      let user = insertResult.rows[0];
      if (!user) {
        const existingResult = await pool.query(
          `SELECT id, email, full_name, phone_number, profile_picture_url, created_at, role
           FROM users WHERE LOWER(email) = LOWER($1)`,
          [email],
        );
        user = existingResult.rows[0];
      }
      if (!user) {
        throw new Error('Could not create or retrieve the Google account.');
      }

      const userJson = toUserJson(user);
      return res.json({ user: userJson, token: createToken(user.id) });
    } catch (error) {
      if (error.statusCode === 401) {
        return res.status(401).json({ error: error.message });
      }
      return next(error);
    }
  });

  authRouter.post('/login', async (req, res, next) => {
    const parsed = signInSchema.safeParse(req.body);
    if (!parsed.success) {
      return res.status(400).json({ error: 'Invalid sign-in details.' });
    }

    try {
      const { email, password } = parsed.data;
      const result = await pool.query(
        `SELECT id, email, password_hash, full_name, phone_number, profile_picture_url, created_at, role
         FROM users WHERE LOWER(email) = LOWER($1)`,
        [email],
      );
      const row = result.rows[0];
      if (
        !row ||
        !row.password_hash ||
        !(await bcrypt.compare(password, row.password_hash))
      ) {
        return res.status(401).json({ error: 'Invalid email or password.' });
      }

      const user = toUserJson(row);
      return res.json({ user, token: createToken(user.id) });
    } catch (error) {
      return next(error);
    }
  });

  authRouter.post('/verify-otp', async (req, res, next) => {
    const parsed = verifyOtpSchema.safeParse(req.body);
    if (!parsed.success) {
      return res.status(400).json({ error: 'Enter a valid email and 6-digit code.' });
    }

    try {
      const { email, code } = parsed.data;
      const result = await pool.query(
        `SELECT u.id, u.email, u.full_name, u.phone_number, u.profile_picture_url,
                u.created_at, u.role,
                otp.code_hash, otp.attempts, otp.expires_at
         FROM email_login_otps otp
         JOIN users u ON u.id = otp.user_id
         WHERE LOWER(u.email) = LOWER($1)`,
        [email],
      );
      const row = result.rows[0];
      if (!row || row.attempts >= 5 || new Date(row.expires_at) <= new Date()) {
        return res.status(401).json({ error: 'The code is invalid or expired. Sign in again to get a new code.' });
      }

      const submittedHash = Buffer.from(hashOtp(code), 'hex');
      const storedHash = Buffer.from(row.code_hash, 'hex');
      if (
        storedHash.length !== submittedHash.length ||
        !timingSafeEqual(storedHash, submittedHash)
      ) {
        await pool.query(
          `UPDATE email_login_otps
           SET attempts = attempts + 1
           WHERE user_id = $1 AND attempts < 5`,
          [row.id],
        );
        return res.status(401).json({ error: 'The code is invalid or expired. Sign in again to get a new code.' });
      }

      const consumed = await pool.query(
        `DELETE FROM email_login_otps
         WHERE user_id = $1 AND code_hash = $2
           AND expires_at > NOW() AND attempts < 5
         RETURNING user_id`,
        [row.id, hashOtp(code)],
      );
      if (consumed.rowCount !== 1) {
        return res.status(401).json({ error: 'The code is invalid or expired. Sign in again to get a new code.' });
      }

      const user = toUserJson(row);
      return res.json({ user, token: createToken(user.id) });
    } catch (error) {
      return next(error);
    }
  });

  authRouter.post('/forgot-password', async (req, res, next) => {
    return res.status(410).json({
      error: 'Email password resets are temporarily unavailable. Contact an administrator for help.',
    });
  });

  authRouter.post('/reset-password', async (req, res, next) => {
    const parsed = resetPasswordSchema.safeParse(req.body);
    if (!parsed.success) {
      return res.status(400).json({
        error: 'Enter a valid email, 6-digit reset code, and password of at least 8 characters.',
      });
    }

    try {
      const { email, code, new_password: newPassword } = parsed.data;
      const result = await pool.query(
        `SELECT u.id, reset.code_hash, reset.attempts, reset.expires_at
         FROM password_reset_otps reset
         JOIN users u ON u.id = reset.user_id
         WHERE LOWER(u.email) = LOWER($1)`,
        [email],
      );
      const reset = result.rows[0];
      const invalidCodeMessage =
        'The reset code is invalid or expired. Request a new code and try again.';
      if (
        !reset ||
        reset.attempts >= 5 ||
        new Date(reset.expires_at) <= new Date()
      ) {
        return res.status(401).json({ error: invalidCodeMessage });
      }

      const submittedHash = Buffer.from(hashOtp(code), 'hex');
      const storedHash = Buffer.from(reset.code_hash, 'hex');
      if (
        storedHash.length !== submittedHash.length ||
        !timingSafeEqual(storedHash, submittedHash)
      ) {
        await pool.query(
          `UPDATE password_reset_otps
           SET attempts = attempts + 1
           WHERE user_id = $1 AND attempts < 5`,
          [reset.id],
        );
        return res.status(401).json({ error: invalidCodeMessage });
      }

      const passwordHash = await bcrypt.hash(newPassword, 12);
      const updated = await pool.query(
        `WITH consumed AS (
           DELETE FROM password_reset_otps
           WHERE user_id = $1 AND code_hash = $2
             AND expires_at > NOW() AND attempts < 5
           RETURNING user_id
         ),
         updated AS (
           UPDATE users SET password_hash = $3
           FROM consumed
           WHERE users.id = consumed.user_id
           RETURNING users.id
         ),
         cleared_login_codes AS (
           DELETE FROM email_login_otps
           USING updated
           WHERE email_login_otps.user_id = updated.id
           RETURNING email_login_otps.user_id
         )
         SELECT id FROM updated`,
        [reset.id, hashOtp(code), passwordHash],
      );
      if (updated.rowCount !== 1) {
        return res.status(401).json({ error: invalidCodeMessage });
      }

      return res.json({ message: 'Password updated successfully.' });
    } catch (error) {
      return next(error);
    }
  });

  authRouter.post('/logout', (_req, res) => res.json({ success: true }));

  authRouter.get('/me', requireAuth, async (req, res, next) => {
    try {
      const result = await pool.query(
        `SELECT id, email, full_name, phone_number, profile_picture_url, created_at, role
         FROM users WHERE id = $1`,
        [req.userId],
      );
      if (result.rowCount === 0) {
        return res.status(401).json({ error: 'Account no longer exists.' });
      }
      return res.json({ user: toUserJson(result.rows[0]) });
    } catch (error) {
      return next(error);
    }
  });

  authRouter.post('/update-phone', requireAuth, async (req, res, next) => {
    const parsed = z.object({ phone_number: z.string().trim().min(3).max(32) }).safeParse(req.body);
    if (!parsed.success) {
      return res.status(400).json({ error: 'Invalid phone number.' });
    }

    try {
      const result = await pool.query(
        `UPDATE users SET phone_number = $1 WHERE id = $2
         RETURNING id, email, full_name, phone_number, profile_picture_url, created_at, role`,
        [parsed.data.phone_number, req.userId],
      );
      if (result.rowCount === 0) {
        return res.status(404).json({ error: 'Account not found.' });
      }
      return res.json({ user: toUserJson(result.rows[0]) });
    } catch (error) {
      return next(error);
    }
  });

  authRouter.post('/update-profile-picture', requireAuth, async (req, res, next) => {
    const parsed = z.object({
      profile_picture_url: z.union([
        z.string().trim().url().max(2048).refine((value) => /^https?:\/\//i.test(value)),
        z.string().max(1500000).regex(/^data:image\/(jpeg|png|webp);base64,[A-Za-z0-9+/]+={0,2}$/),
        z.null(),
      ]),
    }).safeParse(req.body);
    if (!parsed.success) {
      return res.status(400).json({ error: 'Enter a valid profile picture URL.' });
    }

    try {
      const result = await pool.query(
        `UPDATE users SET profile_picture_url = $1 WHERE id = $2
         RETURNING id, email, full_name, phone_number, profile_picture_url, created_at, role`,
        [parsed.data.profile_picture_url, req.userId],
      );
      if (result.rowCount === 0) {
        return res.status(404).json({ error: 'Account not found.' });
      }
      return res.json({ user: toUserJson(result.rows[0]) });
    } catch (error) {
      return next(error);
    }
  });
  app.use('/api/auth', authRouter);

  const adminRouter = express.Router();
  adminRouter.use(requireAuth, async (req, res, next) => {
    try {
      const result = await pool.query(
        'SELECT email, role FROM users WHERE id = $1',
        [req.userId],
      );
      if (!isAdminUser(result.rows[0])) {
        return res.status(403).json({ error: 'Admin access is not enabled for this account.' });
      }
      return next();
    } catch (error) {
      return next(error);
    }
  });

  adminRouter.get('/admins', async (req, res, next) => {
    try {
      await recordAdminAccess(pool, req.userId, 'admins.listed');
      const result = await pool.query(
        `SELECT id, email, full_name, created_at, role
         FROM users
         WHERE role = 'admin' OR LOWER(email) = ANY($1::text[])
         ORDER BY created_at ASC`,
        [Array.from(getAdminEmails())],
      );
      return res.json({
        data: result.rows.map((row) => ({
          id: row.id,
          email: row.email,
          full_name: row.full_name,
          created_at: row.created_at,
          role: 'admin',
          is_bootstrap_admin: isAdminEmail(row.email),
        })),
      });
    } catch (error) {
      return next(error);
    }
  });

  adminRouter.post('/admins', async (req, res, next) => {
    const parsed = adminPromotionSchema.safeParse(req.body);
    if (!parsed.success) {
      return res.status(400).json({ error: 'Enter the email of an existing account.' });
    }

    try {
      const result = await pool.query(
        `UPDATE users
         SET role = 'admin'
         WHERE LOWER(email) = LOWER($1)
           AND role <> 'admin'
           AND LOWER(email) <> ALL($2::text[])
         RETURNING id, email, full_name, created_at, role`,
        [parsed.data.email, Array.from(getAdminEmails())],
      );
      const admin = result.rows[0];
      if (!admin) {
        const existing = await pool.query(
          `SELECT id, email, role FROM users WHERE LOWER(email) = LOWER($1)`,
          [parsed.data.email],
        );
        if (!existing.rows[0]) {
          return res.status(404).json({ error: 'No account exists with that email.' });
        }
        return res.status(409).json({ error: 'That account already has admin access.' });
      }

      await recordAdminAccess(pool, req.userId, 'admin.promoted', admin.id);
      return res.status(201).json({
        data: {
          id: admin.id,
          email: admin.email,
          full_name: admin.full_name,
          created_at: admin.created_at,
          role: 'admin',
          is_bootstrap_admin: false,
        },
      });
    } catch (error) {
      return next(error);
    }
  });

  adminRouter.post('/reset-password', async (req, res, next) => {
    const parsed = adminPasswordResetSchema.safeParse(req.body);
    if (!parsed.success) {
      return res.status(400).json({
        error: 'Enter a valid account email and a new password of at least 8 characters.',
      });
    }

    try {
      const passwordHash = await bcrypt.hash(parsed.data.new_password, 12);
      const updated = await pool.query(
        `UPDATE users
         SET password_hash = $2
         WHERE LOWER(email) = LOWER($1)
         RETURNING id, email`,
        [parsed.data.email, passwordHash],
      );
      const user = updated.rows[0];
      if (!user) {
        return res.status(404).json({ error: 'No account exists with that email.' });
      }

      await pool.query(
        'DELETE FROM email_login_otps WHERE user_id = $1',
        [user.id],
      );
      await pool.query(
        'DELETE FROM password_reset_otps WHERE user_id = $1',
        [user.id],
      );
      await recordAdminAccess(
        pool,
        req.userId,
        'customer.password_reset',
        user.id,
      );
      return res.json({
        message: 'The account password was reset successfully.',
        email: user.email,
      });
    } catch (error) {
      return next(error);
    }
  });

  adminRouter.get('/overview', async (req, res, next) => {
    try {
      await recordAdminAccess(pool, req.userId, 'overview.viewed');
      const result = await pool.query(
        `SELECT
           (SELECT COUNT(*) FROM users)::int AS account_count,
           (SELECT COUNT(*) FROM users
             WHERE created_at >= NOW() - INTERVAL '7 days')::int AS new_accounts_7d,
           (SELECT COUNT(*) FROM savings_plans)::int AS savings_plan_count,
           (SELECT COUNT(*) FROM payment_transactions
             WHERE status = 'success')::int AS completed_transactions,
           COALESCE((SELECT SUM(amount) FROM payment_transactions
             WHERE status = 'success'), 0) AS completed_volume`,
      );
      const row = result.rows[0];
      return res.json({
        data: {
          account_count: Number(row.account_count),
          new_accounts_7d: Number(row.new_accounts_7d),
          savings_plan_count: Number(row.savings_plan_count),
          completed_transactions: Number(row.completed_transactions),
          completed_volume: Number(row.completed_volume),
        },
      });
    } catch (error) {
      return next(error);
    }
  });

  adminRouter.get('/customers', async (req, res, next) => {
    const parsed = adminCustomersQuerySchema.safeParse(req.query);
    if (!parsed.success) {
      return res.status(400).json({ error: 'Invalid customer list pagination.' });
    }

    try {
      await recordAdminAccess(pool, req.userId, 'customers.listed');
      const result = await pool.query(
        `SELECT u.id, u.email, u.full_name, u.phone_number, u.created_at, u.role,
                (SELECT COUNT(*) FROM savings_plans sp
                 WHERE sp.user_id = u.id)::int AS savings_plan_count
         FROM users u
         WHERE $3::text IS NULL
            OR u.email ILIKE '%' || $3 || '%'
            OR u.full_name ILIKE '%' || $3 || '%'
            OR COALESCE(u.phone_number, '') ILIKE '%' || $3 || '%'
         ORDER BY u.created_at DESC
         LIMIT $1 OFFSET $2`,
        [parsed.data.limit, parsed.data.offset, parsed.data.search || null],
      );
      return res.json({
        data: result.rows.map((row) => ({
          id: row.id,
          email: row.email,
          full_name: row.full_name,
          phone_number: row.phone_number,
          created_at: row.created_at,
          savings_plan_count: Number(row.savings_plan_count),
          role: isAdminUser(row) ? 'admin' : 'customer',
        })),
      });
    } catch (error) {
      return next(error);
    }
  });

  adminRouter.get('/customers/:id/statement', async (req, res, next) => {
    const query = adminCustomerStatementQuerySchema.safeParse(req.query);
    if (!query.success) {
      return res.status(400).json({ error: 'Invalid statement date range.' });
    }

    try {
      const customerResult = await pool.query(
        `SELECT id, email, full_name, phone_number, created_at, role
         FROM users WHERE id = $1`,
        [req.params.id],
      );
      const customer = customerResult.rows[0];
      if (!customer) {
        return res.status(404).json({ error: 'Customer account not found.' });
      }

      const plansResult = await pool.query(
        `SELECT id, name, target_amount, target_date, current_balance,
                daily_amount, type, created_at
         FROM savings_plans WHERE user_id = $1
         ORDER BY created_at DESC`,
        [customer.id],
      );
      await recordAdminAccess(
        pool,
        req.userId,
        'customer.statement_viewed',
        customer.id,
      );
      const transactionsResult = await pool.query(
        `SELECT id, tx_ref, amount, currency, status, transaction_type,
                plan_id, destination_type, destination_details,
                created_at, updated_at
         FROM payment_transactions
         WHERE user_id = $1
           AND status = 'success'
           AND ($2::date IS NULL OR (created_at AT TIME ZONE 'Africa/Blantyre')::date >= $2::date)
           AND ($3::date IS NULL OR (created_at AT TIME ZONE 'Africa/Blantyre')::date <= $3::date)
         ORDER BY created_at DESC`,
        [customer.id, query.data.from_date || null, query.data.to_date || null],
      );
      const transactions = transactionsResult.rows.map(toTransactionJson);
      return res.json({
        data: {
          customer: {
            id: customer.id,
            email: customer.email,
            full_name: customer.full_name,
            phone_number: customer.phone_number,
            created_at: customer.created_at,
            role: isAdminUser(customer) ? 'admin' : 'customer',
          },
          plans: plansResult.rows.map(toSavingsPlanJson),
          statement: {
            transaction_count: transactions.length,
            successful_transaction_count: transactions.filter(
              (transaction) => transaction.status === 'success',
            ).length,
            successful_deposit_total: transactions
              .filter((transaction) =>
                transaction.status === 'success' &&
                transaction.transaction_type === 'deposit')
              .reduce((total, transaction) => total + transaction.amount, 0),
            successful_withdrawal_total: transactions
              .filter((transaction) =>
                transaction.status === 'success' &&
                transaction.transaction_type === 'withdrawal')
              .reduce((total, transaction) => total + transaction.amount, 0),
            net_total: transactions.reduce(
              (total, transaction) =>
                total + (transaction.status !== 'success'
                  ? 0
                  : transaction.transaction_type === 'withdrawal'
                    ? -transaction.amount
                    : transaction.amount),
              0,
            ),
            current_savings_balance: plansResult.rows.reduce(
              (total, plan) => total + Number(plan.current_balance),
              0,
            ),
            transactions,
          },
        },
      });
    } catch (error) {
      return next(error);
    }
  });

  adminRouter.post('/customers/:customerId/plans/:planId', async (req, res, next) => {
    const parsed = savingsPlanSchema.safeParse(req.body);
    if (!parsed.success) {
      return res.status(400).json({ error: 'Invalid savings plan details.', details: parsed.error.flatten() });
    }

    try {
      const customerResult = await pool.query(
        `SELECT id FROM users WHERE id = $1
         AND role <> 'admin' AND LOWER(email) <> ALL($2::text[])`,
        [req.params.customerId, Array.from(getAdminEmails())],
      );
      if (customerResult.rowCount === 0) {
        return res.status(404).json({ error: 'Customer account not found.' });
      }

      const pendingWithdrawal = await pool.query(
        `SELECT 1 FROM payment_transactions
         WHERE plan_id = $1 AND transaction_type = 'withdrawal' AND status = 'pending'
         LIMIT 1`,
        [req.params.planId],
      );
      if (pendingWithdrawal.rowCount > 0) {
        return res.status(409).json({ error: 'This plan cannot be edited while a withdrawal is pending.' });
      }

      const updated = await pool.query(
        `UPDATE savings_plans
         SET name = $1, target_amount = $2, target_date = $3,
             daily_amount = $4, type = $5
         WHERE id = $6 AND user_id = $7
         RETURNING id, user_id, name, target_amount, target_date,
                   current_balance, daily_amount, type, is_locked, created_at`,
        [
          parsed.data.name,
          parsed.data.target_amount,
          parsed.data.target_date || null,
          parsed.data.daily_amount,
          parsed.data.type,
          req.params.planId,
          req.params.customerId,
        ],
      );
      if (updated.rowCount === 0) {
        return res.status(404).json({ error: 'Savings plan not found for this customer.' });
      }
      await recordAdminAccess(
        pool,
        req.userId,
        'customer.plan_updated',
        req.params.customerId,
      );
      return res.json({ data: toSavingsPlanJson(updated.rows[0]) });
    } catch (error) {
      return next(error);
    }
  });

  adminRouter.get('/transactions', async (req, res, next) => {
    const parsed = adminListQuerySchema.safeParse(req.query);
    if (!parsed.success) {
      return res.status(400).json({ error: 'Invalid transaction list pagination.' });
    }

    try {
      await recordAdminAccess(pool, req.userId, 'transactions.listed');
      const result = await pool.query(
        `SELECT t.id, t.tx_ref, t.amount, t.currency, t.status,
                t.transaction_type,
                t.created_at, t.updated_at, u.email, u.full_name
         FROM payment_transactions t
         JOIN users u ON u.id = t.user_id
         WHERE t.status = 'success'
         ORDER BY t.created_at DESC
         LIMIT $1 OFFSET $2`,
        [parsed.data.limit, parsed.data.offset],
      );
      return res.json({
        data: result.rows.map((row) => ({
          ...toTransactionJson(row),
          customer_email: row.email,
          customer_name: row.full_name,
        })),
      });
    } catch (error) {
      return next(error);
    }
  });

  adminRouter.get('/withdrawals', async (req, res, next) => {
    try {
      await recordAdminAccess(pool, req.userId, 'withdrawals.listed');
      const duePlans = await pool.query(
        `SELECT sp.id, sp.name, sp.type, sp.target_amount, sp.target_date,
                sp.current_balance, u.full_name AS customer_name,
                u.email AS customer_email
         FROM savings_plans sp
         JOIN users u ON u.id = sp.user_id
         WHERE (
           (sp.type = 'dateReached'
             AND sp.target_date BETWEEN (NOW() AT TIME ZONE 'Africa/Blantyre')::date
                                    AND ((NOW() AT TIME ZONE 'Africa/Blantyre')::date + 30))
           OR (sp.type = 'amountReached' AND sp.current_balance >= sp.target_amount)
         )
         AND sp.current_balance > 0
         AND NOT EXISTS (
           SELECT 1 FROM payment_transactions t
           WHERE t.plan_id = sp.id AND t.transaction_type = 'withdrawal'
             AND t.status = 'pending'
         )
         ORDER BY sp.target_date NULLS FIRST, sp.created_at ASC`,
      );
      return res.json({
        data: {
          due_plans: duePlans.rows.map((row) => ({
            id: row.id,
            plan_name: row.name,
            customer_name: row.customer_name,
            customer_email: row.customer_email,
            current_balance: Number(row.current_balance),
            target_amount: row.target_amount == null ? null : Number(row.target_amount),
            target_date: row.target_date,
            type: row.type,
          })),
        },
      });
    } catch (error) {
      return next(error);
    }
  });

  adminRouter.get('/reports/daily', async (req, res, next) => {
    const parsed = adminDateQuerySchema.safeParse(req.query);
    if (!parsed.success) {
      return res.status(400).json({ error: 'Enter a valid report date.' });
    }

    try {
      await recordAdminAccess(pool, req.userId, 'transactions.daily_reported');
      const totalsResult = await pool.query(
        `SELECT
           COUNT(*)::int AS successful_count,
           COALESCE(SUM(amount) FILTER (WHERE transaction_type = 'deposit'), 0) AS successful_deposit_total,
           COALESCE(SUM(amount) FILTER (WHERE transaction_type = 'withdrawal'), 0) AS successful_withdrawal_total
         FROM payment_transactions
         WHERE status = 'success'
           AND ((created_at AT TIME ZONE 'Africa/Blantyre')::date = $1::date
             OR (updated_at AT TIME ZONE 'Africa/Blantyre')::date = $1::date)`,
        [parsed.data.date],
      );
      const transactionsResult = await pool.query(
        `SELECT t.id, t.tx_ref, t.amount, t.currency, t.status,
                t.transaction_type,
                t.created_at, t.updated_at, u.email, u.full_name
         FROM payment_transactions t
         JOIN users u ON u.id = t.user_id
         WHERE t.status = 'success'
           AND ((t.created_at AT TIME ZONE 'Africa/Blantyre')::date = $1::date
            OR (t.status = 'success'
                AND (t.updated_at AT TIME ZONE 'Africa/Blantyre')::date = $1::date))
         ORDER BY t.updated_at DESC
         LIMIT 500`,
        [parsed.data.date],
      );
      const totals = totalsResult.rows[0];
      return res.json({
        data: {
          date: parsed.data.date,
          successful_count: Number(totals.successful_count),
          successful_deposit_total: Number(totals.successful_deposit_total),
          successful_withdrawal_total: Number(totals.successful_withdrawal_total),
          successful_net_total:
            Number(totals.successful_deposit_total) -
            Number(totals.successful_withdrawal_total),
          transactions: transactionsResult.rows.map((row) => ({
            ...toTransactionJson(row),
            customer_email: row.email,
            customer_name: row.full_name,
          })),
        },
      });
    } catch (error) {
      return next(error);
    }
  });

  adminRouter.get('/audit', async (req, res, next) => {
    const parsed = adminListQuerySchema.safeParse(req.query);
    if (!parsed.success) {
      return res.status(400).json({ error: 'Invalid audit list pagination.' });
    }

    try {
      await recordAdminAccess(pool, req.userId, 'audit.listed');
      const result = await pool.query(
        `SELECT a.id, a.action, a.created_at, u.email AS admin_email,
                target.email AS target_email
         FROM admin_audit_logs a
         JOIN users u ON u.id = a.admin_user_id
         LEFT JOIN users target ON target.id = a.target_user_id
         ORDER BY a.created_at DESC
         LIMIT $1 OFFSET $2`,
        [parsed.data.limit, parsed.data.offset],
      );
      return res.json({
        data: result.rows.map((row) => ({
          id: String(row.id),
          action: row.action,
          created_at: row.created_at,
          admin_email: row.admin_email,
          target_email: row.target_email,
        })),
      });
    } catch (error) {
      return next(error);
    }
  });
  app.use('/api/admin', adminRouter);

  const savingsRouter = express.Router();
  savingsRouter.use(requireAuth);
  savingsRouter.get('/plans/:userId', async (req, res, next) => {
    if (req.params.userId !== req.userId) {
      return res.status(403).json({ error: 'You cannot access another user’s savings plans.' });
    }

    try {
      const result = await pool.query(
        `SELECT id, user_id, name, target_amount, target_date, current_balance,
                daily_amount, type, is_locked, ready_email_sent_at, created_at,
                EXISTS (
                  SELECT 1 FROM payment_transactions t
                  WHERE t.plan_id = savings_plans.id
                    AND t.transaction_type = 'withdrawal'
                    AND t.status = 'pending'
                ) AS withdrawal_requested,
                CASE
                  WHEN type = 'amountReached' THEN current_balance >= target_amount
                  WHEN type = 'dateReached'
                    THEN target_date <= (NOW() AT TIME ZONE 'Africa/Blantyre')::date
                  ELSE FALSE
                END AS withdrawal_ready
         FROM savings_plans WHERE user_id = $1 ORDER BY created_at DESC`,
        [req.userId],
      );
      return res.json({ data: result.rows.map(toSavingsPlanJson) });
    } catch (error) {
      return next(error);
    }
  });

  savingsRouter.post('/plans', async (req, res, next) => {
    const parsed = savingsPlanSchema.safeParse(req.body);
    if (!parsed.success) {
      return res.status(400).json({ error: 'Invalid savings plan.', details: parsed.error.flatten() });
    }

    try {
      const plan = parsed.data;
      const existingPlan = await pool.query(
        'SELECT id FROM savings_plans WHERE user_id = $1 LIMIT 1',
        [req.userId],
      );
      if (existingPlan.rowCount > 0) {
        return res.status(409).json({
          error: 'Each account can have only one savings plan.',
        });
      }

      const result = await pool.query(
        `INSERT INTO savings_plans
           (user_id, name, target_amount, target_date, daily_amount, type)
         VALUES ($1, $2, $3, $4, $5, $6)
         RETURNING id, user_id, name, target_amount, target_date, current_balance,
                   daily_amount, type, is_locked, created_at`,
        [req.userId, plan.name, plan.target_amount, plan.target_date || null, plan.daily_amount, plan.type],
      );
      return res.status(201).json({ data: toSavingsPlanJson(result.rows[0]) });
    } catch (error) {
      if (
        error.code === '23505' &&
        error.constraint === 'savings_plans_one_per_user_unique'
      ) {
        return res.status(409).json({
          error: 'Each account can have only one savings plan.',
        });
      }
      return next(error);
    }
  });
  app.use('/api/savings', savingsRouter);

  const transactionsRouter = express.Router();
  transactionsRouter.use(requireAuth);
  transactionsRouter.get('/payout-options', async (_req, res, next) => {
    try {
      return res.json({ data: await payoutOptions() });
    } catch (error) {
      return next(error);
    }
  });
  transactionsRouter.get('/', async (req, res, next) => {
    try {
      const result = await pool.query(
        `SELECT id, tx_ref, amount, currency, status, transaction_type,
                plan_id, destination_type, destination_details,
                created_at, updated_at
         FROM payment_transactions
         WHERE user_id = $1
         ORDER BY created_at DESC
         LIMIT 100`,
        [req.userId],
      );
      return res.json({ data: result.rows.map(toTransactionJson) });
    } catch (error) {
      return next(error);
    }
  });

  transactionsRouter.get('/by-reference/:txRef', async (req, res, next) => {
    const parsedReference = z.string().uuid().safeParse(req.params.txRef);
    if (!parsedReference.success) {
      return res.status(400).json({ error: 'Invalid transaction reference.' });
    }

    try {
      const result = await pool.query(
        `SELECT id, tx_ref, amount, currency, status, transaction_type,
                plan_id, destination_type, destination_details,
                created_at, updated_at
         FROM payment_transactions
         WHERE tx_ref = $1 AND user_id = $2`,
        [parsedReference.data, req.userId],
      );
      const transaction = result.rows[0];
      if (!transaction) {
        return res.status(404).json({ error: 'Transaction not found.' });
      }
      if (
        transaction.status === 'pending' &&
        transaction.transaction_type === 'deposit'
      ) {
        await verifyAndUpdatePayment(pool, verifyPayment, transaction);
        const refreshed = await pool.query(
          `SELECT id, tx_ref, amount, currency, status, transaction_type,
                  plan_id, destination_type, destination_details,
                  created_at, updated_at
           FROM payment_transactions
           WHERE id = $1 AND user_id = $2`,
          [transaction.id, req.userId],
        );
        return res.json({ data: toTransactionJson(refreshed.rows[0]) });
      }
      if (transaction.status === 'pending' && transaction.transaction_type === 'withdrawal') {
        await verifyAndUpdatePayout(pool, verifyPayout, transaction);
        const refreshed = await pool.query(
          `SELECT id, tx_ref, amount, currency, status, transaction_type,
                  plan_id, destination_type, destination_details,
                  created_at, updated_at
           FROM payment_transactions WHERE id = $1 AND user_id = $2`,
          [transaction.id, req.userId],
        );
        return res.json({ data: toTransactionJson(refreshed.rows[0]) });
      }
      return res.json({ data: toTransactionJson(transaction) });
    } catch (error) {
      return next(error);
    }
  });

  transactionsRouter.post('/deposit', async (req, res, next) => {
    const parsed = depositSchema.safeParse(req.body);
    if (!parsed.success) {
      return res.status(400).json({ error: 'Enter a valid whole-number deposit amount.' });
    }

    try {
      const userResult = await pool.query(
        'SELECT email, full_name FROM users WHERE id = $1',
        [req.userId],
      );
      const user = userResult.rows[0];
      if (!user) {
        return res.status(401).json({ error: 'Account no longer exists.' });
      }

      const planResult = await pool.query(
        'SELECT id FROM savings_plans WHERE id = $1 AND user_id = $2',
        [parsed.data.plan_id, req.userId],
      );
      if (!planResult.rows[0]) {
        return res.status(404).json({ error: 'Savings plan not found.' });
      }

      const txRef = randomUUID();
      const transactionResult = await pool.query(
        `INSERT INTO payment_transactions
           (user_id, plan_id, transaction_type, tx_ref, amount, currency,
            status)
         VALUES ($1, $2, 'deposit', $3, $4, 'MWK', 'pending')
         RETURNING id, tx_ref, amount, currency, status, transaction_type,
                   plan_id, created_at, updated_at`,
        [req.userId, parsed.data.plan_id, txRef, parsed.data.amount],
      );

      const checkoutUrl = await initiatePayment({
        amount: parsed.data.amount,
        txRef,
        email: user.email,
        fullName: user.full_name,
        returnOrigin: trustedBrowserOrigin(req.get('origin')),
      });

      return res.status(201).json({
        data: {
          ...toTransactionJson(transactionResult.rows[0]),
          checkout_url: checkoutUrl,
        },
      });
    } catch (error) {
      return next(error);
    }
  });

  transactionsRouter.get('/:id', async (req, res, next) => {
    try {
      const result = await pool.query(
        `SELECT id, tx_ref, amount, currency, status, transaction_type,
                plan_id, destination_type, destination_details,
                created_at, updated_at
         FROM payment_transactions
         WHERE id = $1 AND user_id = $2`,
        [req.params.id, req.userId],
      );
      const transaction = result.rows[0];
      if (!transaction) {
        return res.status(404).json({ error: 'Transaction not found.' });
      }
      if (
        transaction.status === 'pending' &&
        transaction.transaction_type === 'deposit'
      ) {
        await verifyAndUpdatePayment(pool, verifyPayment, transaction);
        const refreshed = await pool.query(
          `SELECT id, tx_ref, amount, currency, status, transaction_type,
                  plan_id, destination_type, destination_details,
                  created_at, updated_at
           FROM payment_transactions WHERE id = $1 AND user_id = $2`,
          [req.params.id, req.userId],
        );
        return res.json({ data: toTransactionJson(refreshed.rows[0]) });
      }
      if (transaction.status === 'pending' && transaction.transaction_type === 'withdrawal') {
        await verifyAndUpdatePayout(pool, verifyPayout, transaction);
        const refreshed = await pool.query(
          `SELECT id, tx_ref, amount, currency, status, transaction_type,
                  plan_id, destination_type, destination_details,
                  created_at, updated_at
           FROM payment_transactions WHERE id = $1 AND user_id = $2`,
          [req.params.id, req.userId],
        );
        return res.json({ data: toTransactionJson(refreshed.rows[0]) });
      }
      return res.json({ data: toTransactionJson(transaction) });
    } catch (error) {
      return next(error);
    }
  });
  app.use('/api/transactions', transactionsRouter);

  transactionsRouter.post('/withdraw', async (req, res, next) => {
    const parsed = withdrawalSchema.safeParse(req.body);
    if (!parsed.success) {
      return res.status(400).json({
        error: 'Choose a valid payout method and enter valid payout details.',
      });
    }

    try {
      const availableDestinations = await payoutOptions();
      const destinationList = parsed.data.destination_type === 'bank'
        ? availableDestinations.banks
        : availableDestinations.mobile_money;
      if (!destinationList.some((destination) => destination.id === parsed.data.payout_provider_id)) {
        return res.status(400).json({ error: 'Choose a supported PayChangu payout destination.' });
      }
      const planResult = await pool.query(
        `SELECT id, current_balance, type, target_amount, target_date,
                CASE
                  WHEN type = 'amountReached' THEN current_balance >= target_amount
                  WHEN type = 'dateReached'
                    THEN target_date <= (NOW() AT TIME ZONE 'Africa/Blantyre')::date
                  ELSE FALSE
                END AS withdrawal_ready
         FROM savings_plans
         WHERE id = $1 AND user_id = $2`,
        [parsed.data.plan_id, req.userId],
      );
      const plan = planResult.rows[0];
      if (!plan) {
        return res.status(404).json({ error: 'Savings plan not found.' });
      }
      if (
        !plan.withdrawal_ready ||
        Number(plan.current_balance) <= 0 ||
        parsed.data.amount > Number(plan.current_balance)
      ) {
        return res.status(409).json({
          error: 'This amount is above the available balance or the plan is not ready.',
        });
      }

      const existing = await pool.query(
        `SELECT id FROM payment_transactions
         WHERE plan_id = $1 AND transaction_type = 'withdrawal'
           AND status = 'pending'
         LIMIT 1`,
        [plan.id],
      );
      if (existing.rows[0]) {
        return res.status(409).json({
          error: 'A withdrawal for this savings plan has already been requested.',
        });
      }

      const txRef = randomUUID();
      const result = await pool.query(
        `INSERT INTO payment_transactions
           (user_id, plan_id, transaction_type, destination_type,
            destination_details, destination_name, payout_provider_id,
            tx_ref, amount, currency, status)
         VALUES ($1, $2, 'withdrawal', $3, $4, $5, $6, $7, $8, 'MWK', 'pending')
         RETURNING id, tx_ref, amount, currency, status, transaction_type,
                   plan_id, destination_type, destination_details,
                   created_at, updated_at`,
        [
          req.userId,
          plan.id,
          parsed.data.destination_type,
          parsed.data.destination_details,
          parsed.data.destination_name || null,
          parsed.data.payout_provider_id,
          txRef,
          parsed.data.amount,
        ],
      );
      let payout;
      try {
        const userResult = await pool.query(
          'SELECT email FROM users WHERE id = $1',
          [req.userId],
        );
        payout = await initiatePayout({
          amount: parsed.data.amount,
          chargeId: txRef,
          type: parsed.data.destination_type,
          providerId: parsed.data.payout_provider_id,
          destinationDetails: parsed.data.destination_details,
          destinationName: parsed.data.destination_name,
          email: userResult.rows[0]?.email,
        });
      } catch (payoutError) {
        // A network timeout can happen after PayChangu accepted a transfer. Keep
        // the request pending so it can be verified and never submit it twice.
        if (payoutError.definitive) {
          await pool.query(
            `UPDATE payment_transactions SET status = 'failed', updated_at = NOW()
             WHERE id = $1 AND status = 'pending'`,
            [result.rows[0].id],
          );
          return res.status(502).json({ error: payoutError.message });
        }
        console.error('PayChangu payout submission needs status verification:', payoutError.message);
        return res.status(202).json({
          data: toTransactionJson(result.rows[0]),
          message: 'Payout submitted or awaiting PayChangu status confirmation. Refresh the transaction shortly.',
        });
      }

      if (payout?.ref_id) {
        await pool.query(
          `UPDATE payment_transactions SET provider_reference = $1
           WHERE id = $2 AND status = 'pending'`,
          [String(payout.ref_id), result.rows[0].id],
        );
      }
        await verifyAndUpdatePayout(pool, verifyPayout, {
        ...result.rows[0],
        destination_type: parsed.data.destination_type,
      });
      const updated = await pool.query(
        `SELECT id, tx_ref, amount, currency, status, transaction_type,
                plan_id, destination_type, destination_details,
                created_at, updated_at
         FROM payment_transactions WHERE id = $1 AND user_id = $2`,
        [result.rows[0].id, req.userId],
      );
      return res.status(201).json({
        data: toTransactionJson(updated.rows[0]),
        message: updated.rows[0].status === 'success'
          ? 'PayChangu confirmed the payout.'
          : 'PayChangu accepted the payout and it is awaiting confirmation.',
      });
    } catch (error) {
      if (
        error.code === '23505' &&
        error.constraint ===
          'payment_transactions_one_pending_withdrawal_per_plan_unique'
      ) {
        return res.status(409).json({
          error: 'A withdrawal for this savings plan has already been requested.',
        });
      }
      return next(error);
    }
  });

  app.use((error, _req, res, _next) => {
    console.error(error);
    if (error.type === 'entity.parse.failed') {
      return res.status(400).json({ error: 'Request body must contain valid JSON.' });
    }
    if (error.statusCode === 503) {
      return res.status(503).json({ error: error.message });
    }
    return res.status(500).json({ error: 'An unexpected server error occurred.' });
  });

  return app;
}

async function verifyAndUpdatePayment(pool, verifyPayment, transaction) {
  const payment = await verifyPayment(transaction.tx_ref);
  if (
    payment.tx_ref !== transaction.tx_ref ||
    payment.currency !== transaction.currency ||
    Number(payment.amount) !== Number(transaction.amount)
  ) {
    throw new Error('PayChangu transaction details do not match the recorded payment.');
  }

  const status = ['success', 'failed'].includes(payment.status)
    ? payment.status
    : 'pending';
  await pool.query(
    `WITH updated_transaction AS (
       UPDATE payment_transactions
       SET status = $1, provider_reference = $2, updated_at = NOW()
       WHERE id = $3 AND status = 'pending'
       RETURNING plan_id, amount, status
     )
     UPDATE savings_plans
     SET current_balance = current_balance + updated_transaction.amount
     FROM updated_transaction
     WHERE savings_plans.id = updated_transaction.plan_id
       AND updated_transaction.status = 'success'`,
    [status, payment.reference || null, transaction.id],
  );
}

async function verifyAndUpdatePayout(
  pool,
  verifyPayout,
  transaction,
) {
  const payout = await verifyPayout(transaction.tx_ref, transaction.destination_type);
  if (
    (payout.charge_id && payout.charge_id !== transaction.tx_ref) ||
    Number(payout.amount) !== Number(transaction.amount)
  ) {
    throw new Error('PayChangu payout details do not match the recorded withdrawal.');
  }
  const rawStatus = String(payout.status || '').toLowerCase();
  const status = ['success', 'successful', 'completed'].includes(rawStatus)
    ? 'success'
    : ['failed', 'cancelled', 'canceled'].includes(rawStatus)
      ? 'failed'
      : 'pending';
  await pool.query(
    `WITH target_plan AS (
       SELECT id, current_balance FROM savings_plans
       WHERE id = $4 FOR UPDATE
     ), updated_transaction AS (
       UPDATE payment_transactions
       SET status = $1, updated_at = NOW()
       WHERE id = $2 AND status = 'pending'
         AND ($1 <> 'success' OR EXISTS (
           SELECT 1 FROM target_plan WHERE current_balance >= $3
         ))
       RETURNING plan_id, amount, status
     )
     UPDATE savings_plans
     SET current_balance = current_balance - updated_transaction.amount
     FROM updated_transaction
     WHERE savings_plans.id = updated_transaction.plan_id
       AND updated_transaction.status = 'success'`,
    [status, transaction.id, transaction.amount, transaction.plan_id],
  );
}

function toTransactionJson(row) {
  return {
    id: row.id,
    reference: row.tx_ref,
    amount: Number(row.amount),
    currency: row.currency,
    status: row.status,
    transaction_type: row.transaction_type || 'deposit',
    plan_id: row.plan_id || null,
    destination_type: row.destination_type || null,
    destination_details: row.destination_details || null,
    created_at: row.created_at,
    updated_at: row.updated_at,
    ...(row.checkout_url ? { checkout_url: row.checkout_url } : {}),
  };
}

function toUserJson(row) {
  return {
    id: row.id,
    email: row.email,
    full_name: row.full_name,
    phone_number: row.phone_number,
    profile_picture_url: row.profile_picture_url || null,
    created_at: row.created_at,
    role: isAdminUser(row) ? 'admin' : 'customer',
  };
}

async function recordAdminAccess(pool, adminUserId, action, targetUserId = null) {
  await pool.query(
    `INSERT INTO admin_audit_logs (admin_user_id, action, target_user_id)
     VALUES ($1, $2, $3)`,
    [adminUserId, action, targetUserId],
  );
}

function toSavingsPlanJson(row) {
  return {
    ...row,
    target_amount: row.target_amount == null ? null : Number(row.target_amount),
    current_balance: Number(row.current_balance),
    daily_amount: Number(row.daily_amount),
    withdrawal_ready: row.withdrawal_ready ?? (
      row.type === 'amountReached'
        ? Number(row.current_balance) >= Number(row.target_amount)
        : row.target_date
          ? new Date(row.target_date) <= new Date(new Date().toDateString())
          : false
    ),
    withdrawal_requested: Boolean(row.withdrawal_requested),
    target_date: row.target_date
      ? new Date(row.target_date).toISOString().slice(0, 10)
      : null,
  };
}

module.exports = { createApp };

