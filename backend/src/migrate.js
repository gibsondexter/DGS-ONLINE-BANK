require('dotenv').config();
const fs = require('node:fs/promises');
const path = require('node:path');
const bcrypt = require('bcryptjs');
const { createPool } = require('./db');

async function seedBootstrapAdmin(pool) {
  const email = (process.env.BOOTSTRAP_ADMIN_EMAIL || '').trim().toLowerCase();
  const password = process.env.BOOTSTRAP_ADMIN_PASSWORD || '';
  const fullName = (process.env.BOOTSTRAP_ADMIN_FULL_NAME || '').trim();
  const phoneNumber = (process.env.BOOTSTRAP_ADMIN_PHONE || '').trim();

  if (!email && !password && !fullName) {
    return;
  }
  if (!email || !password || fullName.length < 3) {
    throw new Error(
      'BOOTSTRAP_ADMIN_EMAIL, BOOTSTRAP_ADMIN_PASSWORD, and BOOTSTRAP_ADMIN_FULL_NAME must all be set to seed the first admin.',
    );
  }

  const passwordHash = await bcrypt.hash(password, 12);
  const updated = await pool.query(
    `UPDATE users
     SET password_hash = $2,
         full_name = $3,
         phone_number = COALESCE(NULLIF($4, ''), phone_number),
         role = 'admin'
     WHERE LOWER(email) = LOWER($1)
     RETURNING id`,
    [email, passwordHash, fullName, phoneNumber],
  );
  if (updated.rowCount === 0) {
    await pool.query(
      `INSERT INTO users (email, password_hash, full_name, phone_number, role)
       VALUES (LOWER($1), $2, $3, NULLIF($4, ''), 'admin')`,
      [email, passwordHash, fullName, phoneNumber],
    );
  }
  console.log(`Bootstrap admin seeded successfully: ${email}`);
}

async function migrate() {
  const pool = createPool();
  try {
    const schema = await fs.readFile(path.join(__dirname, '..', 'schema.sql'), 'utf8');
    await pool.query(schema);
    console.log('Database schema applied successfully.');
    await seedBootstrapAdmin(pool);
  } finally {
    await pool.end();
  }
}

migrate().catch((error) => {
  console.error('Database migration failed:', error);
  process.exitCode = 1;
});

