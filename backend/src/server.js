
require('dotenv').config();

const { createApp, notifyReadyPlans } = require('./app');
const { createPool } = require('./db');
const { assertJwtSecret } = require('./auth');

const port = Number(process.env.PORT || 3000);

assertJwtSecret();

const pool = createPool();
const app = createApp(pool);

let server;
let notificationTimer;
let shuttingDown = false;

async function start() {
  try {
    await pool.query('SELECT 1');

    // The payment return handler and deposit route both read/write this field.
    // Add it idempotently so existing Render databases pick up the return-flow
    // schema change during deploy instead of failing every new deposit.
    await pool.query(
      'ALTER TABLE payment_transactions ADD COLUMN IF NOT EXISTS return_origin TEXT',
    );

    console.log('Database connection established successfully.');
    console.log('Payment return schema is ready.');

    notifyReadyPlans(pool).catch((error) => {
      console.error('Savings-plan readiness notifications failed:', error);
    });

    notificationTimer = setInterval(() => {
      notifyReadyPlans(pool).catch((error) => {
        console.error('Savings-plan readiness notifications failed:', error);
      });
    }, 60 * 1000);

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

  if (notificationTimer) {
    clearInterval(notificationTimer);
  }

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
