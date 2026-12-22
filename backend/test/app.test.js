const assert = require('node:assert/strict');
const { once } = require('node:events');
const { createHmac } = require('node:crypto');
const { after, test } = require('node:test');
const { createApp } = require('../src/app');

process.env.JWT_SECRET = 'test-secret-that-is-long-enough-to-sign-tokens';
process.env.CORS_ORIGINS = '*';

const users = new Map();
const plans = [];
const emailOtps = new Map();
const passwordResetOtps = new Map();
const paymentTransactions = [];
const adminAuditLogs = [];
let passwordResetCode;
const pool = {
  async query(sql, values = []) {
    if (sql.includes('INSERT INTO users')) {
      const email = values[0].toLowerCase();
      if (users.has(email)) {
        return { rowCount: 0, rows: [] };
      }

      const isGoogleSignup = sql.includes('VALUES (LOWER($1), NULL, $2)');
      const user = {
        id: `user-${users.size + 1}`,
        email,
        password_hash: isGoogleSignup ? null : values[1],
        full_name: isGoogleSignup ? values[1] : values[2],
        phone_number: isGoogleSignup ? null : values[3],
        role: 'customer',
        created_at: new Date('2026-01-01T00:00:00.000Z'),
      };
      users.set(email, user);
      return { rowCount: 1, rows: [user] };
    }

    if (sql.includes('INSERT INTO email_login_otps')) {
      emailOtps.set(values[0], {
        code_hash: values[1],
        attempts: 0,
        expires_at: new Date(Date.now() + 10 * 60 * 1000),
      });
      return { rowCount: 1, rows: [] };
    }

    if (sql.includes('INSERT INTO password_reset_otps')) {
      passwordResetOtps.set(values[0], {
        code_hash: values[1],
        attempts: 0,
        expires_at: new Date(Date.now() + 10 * 60 * 1000),
      });
      return { rowCount: 1, rows: [] };
    }

    if (sql.includes('FROM users u')) {
      return { rowCount: 0, rows: [] };
    }

    if (sql.includes('SELECT u.id, u.email')) {
      const user = [...users.values()].find(
        (candidate) => candidate.email === values[0].toLowerCase(),
      );
      const otp = user && emailOtps.get(user.id);
      return {
        rowCount: otp ? 1 : 0,
        rows: otp ? [{ ...user, ...otp }] : [],
      };
    }

    if (sql.includes('UPDATE email_login_otps')) {
      const otp = emailOtps.get(values[0]);
      if (otp) otp.attempts += 1;
      return { rowCount: otp ? 1 : 0, rows: [] };
    }

    if (sql.includes('UPDATE password_reset_otps')) {
      const reset = passwordResetOtps.get(values[0]);
      if (reset) reset.attempts += 1;
      return { rowCount: reset ? 1 : 0, rows: [] };
    }

    if (sql.includes('SELECT u.id, reset.code_hash')) {
      const user = [...users.values()].find(
        (candidate) => candidate.email === values[0].toLowerCase(),
      );
      const reset = user && passwordResetOtps.get(user.id);
      return {
        rowCount: reset ? 1 : 0,
        rows: reset ? [{ id: user.id, ...reset }] : [],
      };
    }

    if (sql.includes('WITH consumed AS')) {
      const reset = passwordResetOtps.get(values[0]);
      const user = [...users.values()].find(
        (candidate) => candidate.id === values[0],
      );
      if (
        reset &&
        user &&
        reset.code_hash === values[1] &&
        reset.attempts < 5 &&
        reset.expires_at > new Date()
      ) {
        passwordResetOtps.delete(values[0]);
        emailOtps.delete(values[0]);
        user.password_hash = values[2];
        return { rowCount: 1, rows: [{ id: user.id }] };
      }
      return { rowCount: 0, rows: [] };
    }

    if (sql.includes('DELETE FROM email_login_otps')) {
      const otp = emailOtps.get(values[0]);
      const matches = otp && (values.length === 1 || otp.code_hash === values[1]);
      if (matches) emailOtps.delete(values[0]);
      return { rowCount: matches ? 1 : 0, rows: [] };
    }

    if (sql.includes('DELETE FROM password_reset_otps')) {
      const matches = passwordResetOtps.has(values[0]);
      passwordResetOtps.delete(values[0]);
      return { rowCount: matches ? 1 : 0, rows: [] };
    }

    if (sql.includes('UPDATE users') && sql.includes('password_hash = $2')) {
      const user = [...users.values()].find(
        (candidate) => candidate.email === values[0].toLowerCase(),
      );
      if (!user) return { rowCount: 0, rows: [] };
      user.password_hash = values[1];
      emailOtps.delete(user.id);
      passwordResetOtps.delete(user.id);
      return { rowCount: 1, rows: [{ id: user.id, email: user.email }] };
    }

    if (sql.includes('INSERT INTO payment_transactions')) {
      const transaction = {
        id: `transaction-${paymentTransactions.length + 1}`,
        user_id: values[0],
        plan_id: values[1],
        transaction_type: sql.includes("'withdrawal'") ? 'withdrawal' : 'deposit',
        destination_type: sql.includes("'withdrawal'") ? values[2] : null,
        destination_details: sql.includes("'withdrawal'") ? values[3] : null,
        tx_ref: sql.includes("'withdrawal'") ? values[4] : values[2],
        amount: sql.includes("'withdrawal'") ? values[5] : values[3],
        currency: 'MWK',
        status: 'pending',
        provider_reference: null,
        created_at: new Date(),
        updated_at: new Date(),
      };
      paymentTransactions.push(transaction);
      return { rowCount: 1, rows: [transaction] };
    }

    if (sql.includes('INSERT INTO admin_audit_logs')) {
      adminAuditLogs.push({
        admin_user_id: values[0],
        action: values[1],
        target_user_id: values[2],
        created_at: new Date(),
      });
      return { rowCount: 1, rows: [] };
    }

    if (sql.includes("SET role = 'admin'")) {
      const user = users.get(values[0].toLowerCase());
      const bootstrapEmails = values[1];
      if (!user || user.role === 'admin' || bootstrapEmails.includes(user.email)) {
        return { rowCount: 0, rows: [] };
      }
      user.role = 'admin';
      return { rowCount: 1, rows: [user] };
    }

    if (sql.includes("WHERE role = 'admin'")) {
      const bootstrapEmails = values[0];
      const admins = [...users.values()].filter(
        (user) => user.role === 'admin' || bootstrapEmails.includes(user.email),
      );
      return { rowCount: admins.length, rows: admins };
    }

    if (sql.includes('FROM admin_audit_logs')) {
      const rows = adminAuditLogs.map((entry, index) => {
        const admin = [...users.values()].find(
          (user) => user.id === entry.admin_user_id,
        );
        const target = [...users.values()].find(
          (user) => user.id === entry.target_user_id,
        );
        return {
          id: index + 1,
          action: entry.action,
          created_at: entry.created_at,
          admin_email: admin?.email,
          target_email: target?.email ?? null,
        };
      });
      return { rowCount: rows.length, rows };
    }

    if (sql.includes('AS account_count')) {
      return {
        rowCount: 1,
        rows: [{
          account_count: users.size,
          new_accounts_7d: 0,
          savings_plan_count: plans.length,
          pending_transactions: paymentTransactions.filter((item) => item.status === 'pending').length,
          completed_transactions: paymentTransactions.filter((item) => item.status === 'success').length,
          completed_volume: paymentTransactions
            .filter((item) => item.status === 'success')
            .reduce((sum, item) => sum + item.amount, 0),
        }],
      };
    }

    if (sql.includes('UPDATE payment_transactions')) {
      const transaction = paymentTransactions.find(
        (candidate) => candidate.id === values[2],
      );
      if (transaction && transaction.status === 'pending') {
        transaction.status = values[0];
        transaction.provider_reference = values[1];
        if (transaction.status === 'success' && transaction.transaction_type === 'deposit') {
          const plan = plans.find((candidate) => candidate.id === transaction.plan_id);
          if (plan) plan.current_balance += transaction.amount;
        }
      }
      return { rowCount: transaction ? 1 : 0, rows: [] };
    }

    if (
      sql.includes('FROM payment_transactions') &&
      !sql.includes('FROM savings_plans')
    ) {
      const [idOrUser, userId] = values;
      const matches = paymentTransactions.filter((transaction) => {
        if (sql.includes('WHERE tx_ref')) {
          return transaction.tx_ref === idOrUser;
        }
        if (sql.includes('WHERE id = $1 AND user_id = $2')) {
          return transaction.id === idOrUser && transaction.user_id === userId;
        }
        return transaction.user_id === idOrUser;
      });
      return { rowCount: matches.length, rows: matches };
    }

    if (sql.includes('FROM users WHERE LOWER(email)')) {
      const user = users.get(values[0].toLowerCase());
      return { rowCount: user ? 1 : 0, rows: user ? [user] : [] };
    }

    if (sql.includes('FROM users WHERE id')) {
      const user = [...users.values()].find((candidate) => candidate.id === values[0]);
      return { rowCount: user ? 1 : 0, rows: user ? [user] : [] };
    }

    if (sql.includes('INSERT INTO savings_plans')) {
      const plan = {
        id: '00000000-0000-4000-8000-000000000001',
        user_id: values[0],
        name: values[1],
        target_amount: values[2],
        target_date: values[3],
        current_balance: 0,
        daily_amount: values[4],
        type: values[5],
        is_locked: true,
        created_at: new Date('2026-01-02T00:00:00.000Z'),
      };
      plans.push(plan);
      return { rowCount: 1, rows: [plan] };
    }

    if (sql.includes('FROM savings_plans')) {
      if (sql.includes('WHERE id = $1 AND user_id = $2')) {
        const plan = plans.find(
          (candidate) =>
            candidate.id === values[0] && candidate.user_id === values[1],
        );
        if (!plan) return { rowCount: 0, rows: [] };
        const withdrawalRequested = paymentTransactions.some(
          (transaction) =>
            transaction.plan_id === plan.id &&
            transaction.transaction_type === 'withdrawal' &&
            ['pending', 'success'].includes(transaction.status),
        );
        return {
          rowCount: 1,
          rows: [{
            ...plan,
            withdrawal_ready:
              plan.type === 'amountReached'
                ? plan.current_balance >= plan.target_amount
                : false,
            withdrawal_requested: withdrawalRequested,
          }],
        };
      }
      const userPlans = plans.filter((plan) => plan.user_id === values[0]);
      return { rowCount: userPlans.length, rows: userPlans };
    }

    if (sql.includes('SELECT 1')) {
      return { rowCount: 1, rows: [{ '?column?': 1 }] };
    }

    throw new Error(`Unexpected query: ${sql}`);
  },
};

const server = createApp(pool, {
  sendPasswordResetCode: async (_email, code) => {
    passwordResetCode = code;
  },
  verifyGoogleToken: async (idToken) => {
    if (idToken !== 'valid-google-id-token') {
      const error = new Error('Google identity token is invalid or expired.');
      error.statusCode = 401;
      throw error;
    }
    return {
      sub: 'google-subject-1',
      email: 'google.person@example.com',
      email_verified: true,
      name: 'Google Person',
    };
  },
  initiatePayment: async ({ amount, txRef, email, fullName, returnOrigin }) => {
    assert.equal(amount, 2500);
    assert.equal(email, 'person@example.com');
    assert.equal(fullName, 'Test Person');
    assert.equal(returnOrigin, 'http://localhost:7357');
    return `https://test-checkout.paychangu.com/${txRef}`;
  },
  verifyPayment: async (txRef) => ({
    tx_ref: txRef,
    amount: 2500,
    currency: 'MWK',
    status: 'success',
    reference: 'provider-ref-1',
  }),
}).listen(0);
const serverReady = once(server, 'listening');
after(async () => {
  await serverReady;
  await new Promise((resolve, reject) => {
    server.close((error) => (error ? reject(error) : resolve()));
  });
});

async function request(path, options = {}) {
  await serverReady;
  const { port } = server.address();
  return fetch(`http://127.0.0.1:${port}${path}`, options);
}

test('authenticates users and protects their savings plans', async () => {
  const allowedOriginResponse = await request('/health', {
    headers: { origin: 'http://localhost:65213' },
  });

  assert.equal(allowedOriginResponse.status, 200);
  assert.equal(
    allowedOriginResponse.headers.get('access-control-allow-origin'),
    'http://localhost:65213',
  );

  const signupResponse = await request('/api/auth/signup', {
    method: 'POST',
    headers: { 'content-type': 'application/json' },
    body: JSON.stringify({
      email: 'person@example.com',
      password: 'a-secure-password',
      full_name: 'Test Person',
      phone_number: '+265991234567',
    }),
  });
  assert.equal(signupResponse.status, 201);
  const signupBody = await signupResponse.json();
  const { user } = signupBody;
  assert.equal(user.id, 'user-1');
  assert.equal(user.full_name, 'Test Person');
  assert.equal(user.phone_number, '+265991234567');
  assert.equal(Object.hasOwn(signupBody, 'token'), false);
  assert.equal(Object.hasOwn(user, 'password_hash'), false);

  const googleResponse = await request('/api/auth/google', {
    method: 'POST',
    headers: { 'content-type': 'application/json' },
    body: JSON.stringify({ id_token: 'valid-google-id-token' }),
  });
  assert.equal(googleResponse.status, 200);
  const googleAccount = await googleResponse.json();
  assert.equal(googleAccount.user.email, 'google.person@example.com');
  assert.equal(googleAccount.user.full_name, 'Google Person');
  assert.equal(typeof googleAccount.token, 'string');

  const invalidGoogleResponse = await request('/api/auth/google', {
    method: 'POST',
    headers: { 'content-type': 'application/json' },
    body: JSON.stringify({ id_token: 'invalid-google-id-token' }),
  });
  assert.equal(invalidGoogleResponse.status, 401);

  const unknownResetResponse = await request('/api/auth/forgot-password', {
    method: 'POST',
    headers: { 'content-type': 'application/json' },
    body: JSON.stringify({ email: 'unknown@example.com' }),
  });
  assert.equal(unknownResetResponse.status, 200);
  assert.match((await unknownResetResponse.json()).message, /If an account exists/);
  assert.equal(passwordResetCode, undefined);

  const forgotPasswordResponse = await request('/api/auth/forgot-password', {
    method: 'POST',
    headers: { 'content-type': 'application/json' },
    body: JSON.stringify({ email: 'person@example.com' }),
  });
  assert.equal(forgotPasswordResponse.status, 200);
  assert.match(passwordResetCode, /^\d{6}$/);

  const wrongResetCode = passwordResetCode === '000000' ? '000001' : '000000';
  const wrongResetResponse = await request('/api/auth/reset-password', {
    method: 'POST',
    headers: { 'content-type': 'application/json' },
    body: JSON.stringify({
      email: 'person@example.com',
      code: wrongResetCode,
      new_password: 'a-new-secure-password',
    }),
  });
  assert.equal(wrongResetResponse.status, 401);

  const resetPasswordResponse = await request('/api/auth/reset-password', {
    method: 'POST',
    headers: { 'content-type': 'application/json' },
    body: JSON.stringify({
      email: 'person@example.com',
      code: passwordResetCode,
      new_password: 'a-new-secure-password',
    }),
  });
  assert.equal(resetPasswordResponse.status, 200);

  const loginResponse = await request('/api/auth/login', {
    method: 'POST',
    headers: { 'content-type': 'application/json' },
    body: JSON.stringify({
      email: 'person@example.com',
      password: 'a-new-secure-password',
    }),
  });
  assert.equal(loginResponse.status, 200);
  const loggedIn = await loginResponse.json();
  const { token } = loggedIn;
  assert.equal(typeof token, 'string');
  assert.equal(loggedIn.user.role, 'customer');

  const unverifiedResponse = await request('/api/savings/plans/user-1');
  assert.equal(unverifiedResponse.status, 401);

  const authenticatedPlansResponse = await request('/api/savings/plans/user-1', {
    headers: { authorization: `Bearer ${token}` },
  });
  assert.equal(authenticatedPlansResponse.status, 200);

  const originalAdminEmails = process.env.ADMIN_EMAILS;
  try {
    process.env.ADMIN_EMAILS = 'another.person@example.com';
    const deniedAdminResponse = await request('/api/admin/overview', {
      headers: { authorization: `Bearer ${token}` },
    });
    assert.equal(deniedAdminResponse.status, 403);

    process.env.ADMIN_EMAILS = ' PERSON@example.com ';
    const adminOverviewResponse = await request('/api/admin/overview', {
      headers: { authorization: `Bearer ${token}` },
    });
    assert.equal(adminOverviewResponse.status, 200);
    const adminOverview = await adminOverviewResponse.json();
    assert.equal(adminOverview.data.account_count, users.size);

    const promotionResponse = await request('/api/admin/admins', {
      method: 'POST',
      headers: {
        'content-type': 'application/json',
        authorization: `Bearer ${token}`,
      },
      body: JSON.stringify({ email: 'google.person@example.com' }),
    });
    assert.equal(promotionResponse.status, 201);
    const promotedAdmin = await promotionResponse.json();
    assert.equal(promotedAdmin.data.role, 'admin');

    const promotedAdminOverview = await request('/api/admin/overview', {
      headers: { authorization: `Bearer ${googleAccount.token}` },
    });
    assert.equal(promotedAdminOverview.status, 200);

    const adminListResponse = await request('/api/admin/admins', {
      headers: { authorization: `Bearer ${token}` },
    });
    assert.equal(adminListResponse.status, 200);
    assert.equal((await adminListResponse.json()).data.length, 2);

    const resetResponse = await request('/api/admin/reset-password', {
      method: 'POST',
      headers: {
        'content-type': 'application/json',
        authorization: `Bearer ${token}`,
      },
      body: JSON.stringify({
        email: 'google.person@example.com',
        new_password: 'TemporaryPass123!',
      }),
    });
    assert.equal(resetResponse.status, 200);

    for (const endpoint of [
      '/api/admin/customers?limit=100',
      '/api/admin/transactions?limit=100',
      '/api/admin/audit?limit=100',
    ]) {
      const response = await request(endpoint, {
        headers: { authorization: `Bearer ${token}` },
      });
      assert.equal(response.status, 200, endpoint);
      assert.ok(Array.isArray((await response.json()).data));
    }
  } finally {
    if (originalAdminEmails === undefined) {
      delete process.env.ADMIN_EMAILS;
    } else {
      process.env.ADMIN_EMAILS = originalAdminEmails;
    }
  }

  const unauthenticatedResponse = await request('/api/savings/plans/user-1');
  assert.equal(unauthenticatedResponse.status, 401);

  const createPlanResponse = await request('/api/savings/plans', {
    method: 'POST',
    headers: {
      'content-type': 'application/json',
      authorization: `Bearer ${token}`,
    },
    body: JSON.stringify({
      name: 'Emergency fund',
      target_amount: 500,
      type: 'amountReached',
    }),
  });
  assert.equal(createPlanResponse.status, 201);
  const { data: createdPlan } = await createPlanResponse.json();
  assert.equal(createdPlan.user_id, user.id);
  assert.equal(createdPlan.current_balance, 0);

  const secondPlanResponse = await request('/api/savings/plans', {
    method: 'POST',
    headers: {
      'content-type': 'application/json',
      authorization: `Bearer ${token}`,
    },
    body: JSON.stringify({
      name: 'Second goal',
      target_amount: 900,
      type: 'amountReached',
    }),
  });
  assert.equal(secondPlanResponse.status, 409);

  const otherUserResponse = await request('/api/savings/plans/someone-else', {
    headers: { authorization: `Bearer ${token}` },
  });
  assert.equal(otherUserResponse.status, 403);

  const plansResponse = await request('/api/savings/plans/user-1', {
    headers: { authorization: `Bearer ${token}` },
  });
  assert.equal(plansResponse.status, 200);
  assert.equal((await plansResponse.json()).data.length, 1);

  const invalidDepositResponse = await request('/api/transactions/deposit', {
    method: 'POST',
    headers: {
      'content-type': 'application/json',
      authorization: `Bearer ${token}`,
    },
    body: JSON.stringify({ amount: 0 }),
  });
  assert.equal(invalidDepositResponse.status, 400);

  const depositResponse = await request('/api/transactions/deposit', {
    method: 'POST',
    headers: {
      'content-type': 'application/json',
      authorization: `Bearer ${token}`,
      origin: 'http://localhost:7357',
    },
    body: JSON.stringify({
      amount: 2500,
      plan_id: '00000000-0000-4000-8000-000000000001',
    }),
  });
  assert.equal(depositResponse.status, 201);
  const { data: deposit } = await depositResponse.json();
  assert.equal(deposit.status, 'pending');
  assert.match(deposit.checkout_url, /^https:\/\/test-checkout\.paychangu\.com\//);

  const returnPageResponse = await request(
    `/api/paychangu/return?tx_ref=${encodeURIComponent(deposit.reference)}&status=failed&dgs_origin=${encodeURIComponent('http://localhost:7357')}`,
    { redirect: 'manual' },
  );
  assert.equal(returnPageResponse.status, 303);
  const webReturn = new URL(returnPageResponse.headers.get('location'));
  assert.equal(webReturn.origin, 'http://localhost:7357');
  assert.equal(webReturn.searchParams.get('payment_tx_ref'), deposit.reference);

  const returnedTransactionResponse = await request(
    `/api/transactions/by-reference/${deposit.reference}`,
    { headers: { authorization: `Bearer ${token}` } },
  );
  assert.equal(returnedTransactionResponse.status, 200);
  assert.equal((await returnedTransactionResponse.json()).data.status, 'success');
  assert.equal(plans[0].current_balance, 2500);

  const transactionResponse = await request(
    `/api/transactions/${deposit.id}`,
    { headers: { authorization: `Bearer ${token}` } },
  );
  assert.equal(transactionResponse.status, 200);
  assert.equal((await transactionResponse.json()).data.status, 'success');
  assert.equal(plans[0].current_balance, 2500);

  const historyResponse = await request('/api/transactions', {
    headers: { authorization: `Bearer ${token}` },
  });
  assert.equal(historyResponse.status, 200);
  assert.equal((await historyResponse.json()).data.length, 1);

  const withdrawalResponse = await request('/api/transactions/withdraw', {
    method: 'POST',
    headers: {
      'content-type': 'application/json',
      authorization: `Bearer ${token}`,
    },
    body: JSON.stringify({
      plan_id: '00000000-0000-4000-8000-000000000001',
      destination_type: 'mobile_money',
      destination_details: '+265991234567',
    }),
  });
  assert.equal(withdrawalResponse.status, 201);
  const withdrawal = await withdrawalResponse.json();
  assert.equal(withdrawal.data.status, 'pending');
  assert.equal(withdrawal.data.transaction_type, 'withdrawal');

  process.env.PAYCHANGU_WEBHOOK_SECRET = 'test-webhook-secret';
  const webhookBody = JSON.stringify({ tx_ref: deposit.reference });
  const signature = createHmac('sha256', process.env.PAYCHANGU_WEBHOOK_SECRET)
    .update(webhookBody)
    .digest('hex');
  const invalidSignatureResponse = await request('/api/paychangu/webhook', {
    method: 'POST',
    headers: { 'content-type': 'application/json', signature: 'invalid' },
    body: webhookBody,
  });
  assert.equal(invalidSignatureResponse.status, 401);

  const webhookResponse = await request('/api/paychangu/webhook', {
    method: 'POST',
    headers: {
      'content-type': 'application/json',
      signature,
    },
    body: webhookBody,
  });
  assert.equal(webhookResponse.status, 200);
});
