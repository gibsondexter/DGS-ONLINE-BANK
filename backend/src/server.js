
require('dotenv').config();

const { createApp } = require('./app');
const { createPool } = require('./db');
const { assertJwtSecret } = require('./auth');

const port = Number(process.env.PORT || 3000);

assertJwtSecret();

const pool = createPool();
const app = createApp(pool);

let server;
let shuttingDown = false;

async function start() {
  try {
    await pool.query('SELECT 1');

    // Add payout details for existing Render databases before serving requests.
    await pool.query(
      'ALTER TABLE payment_transactions ADD COLUMN IF NOT EXISTS destination_name TEXT',
    );
    await pool.query(
      'ALTER TABLE payment_transactions ADD COLUMN IF NOT EXISTS payout_provider_id TEXT',
    );
    await pool.query(
      'ALTER TABLE payment_transactions ADD COLUMN IF NOT EXISTS return_origin TEXT',
    );
    await pool.query(
      'ALTER TABLE users ADD COLUMN IF NOT EXISTS profile_picture_url TEXT',
    );
    await pool.query(
      `DROP INDEX IF EXISTS payment_transactions_one_active_withdrawal_per_plan_unique`,
    );
    await pool.query(
      `CREATE UNIQUE INDEX IF NOT EXISTS payment_transactions_one_pending_withdrawal_per_plan_unique
       ON payment_transactions (plan_id)
       WHERE transaction_type = 'withdrawal' AND status = 'pending'`,
    );

    console.log('Database connection established successfully.');
    console.log('Payment and payout schema is ready.');

    server = app.listen(port, '0.0.0.0', () => {
      console.log(
        'DGS Online Bank API listening on port ' + port + '.'
      );
    });

    server.on('error', (error) => {
      console.error('HTTP server error:', error);
      process.exit(1);
    });

  } catch (error) {
    console.error('Database connection failed:', error.message);

    await pool.end();

    process.exit(1);
  }
}

async function shutdown(signal) {
  if (shuttingDown) return;

  shuttingDown = true;

  console.log(signal + ' received. Shutting down gracefully...');

  if (server) {
    server.close(async () => {
      await pool.end();
      console.log('Server and database connections closed.');
      process.exit(0);
    });
  } else {
    await pool.end();
    process.exit(0);
  }
}

process.on('SIGTERM', () => shutdown('SIGTERM'));
process.on('SIGINT', () => shutdown('SIGINT'));

start();
