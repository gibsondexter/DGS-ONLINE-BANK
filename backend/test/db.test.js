const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { afterEach, test } = require('node:test');
const { createPool } = require('../src/db');

const originalDatabaseUrl = process.env.DATABASE_URL;
const originalDatabaseSsl = process.env.DATABASE_SSL;
const originalDatabaseSslCa = process.env.DATABASE_SSL_CA;
let temporaryDirectory;

afterEach(() => {
  if (originalDatabaseUrl === undefined) {
    delete process.env.DATABASE_URL;
  } else {
    process.env.DATABASE_URL = originalDatabaseUrl;
  }
  if (originalDatabaseSsl === undefined) {
    delete process.env.DATABASE_SSL;
  } else {
    process.env.DATABASE_SSL = originalDatabaseSsl;
  }
  if (originalDatabaseSslCa === undefined) {
    delete process.env.DATABASE_SSL_CA;
  } else {
    process.env.DATABASE_SSL_CA = originalDatabaseSslCa;
  }
  if (temporaryDirectory) {
    fs.rmSync(temporaryDirectory, { recursive: true, force: true });
    temporaryDirectory = undefined;
  }
});

test('requires a valid PostgreSQL connection URI', () => {
  delete process.env.DATABASE_URL;
  assert.throws(() => createPool(), /DATABASE_URL must be set/);

  process.env.DATABASE_URL = 'https://example.com/database';
  assert.throws(() => createPool(), /PostgreSQL protocol/);
});

test('enables certificate-verified TLS for hosted PostgreSQL', async () => {
  process.env.DATABASE_URL =
    'postgresql://test:test@db.example.com:5432/postgres';
  process.env.DATABASE_SSL = 'true';

  const pool = createPool();
  try {
    assert.equal(pool.options.ssl.rejectUnauthorized, true);
  } finally {
    await pool.end();
  }
});

test('loads a configured root CA while keeping certificate verification enabled', async () => {
  process.env.DATABASE_URL =
    'postgresql://test:test@db.example.com:5432/postgres';
  process.env.DATABASE_SSL = 'true';
  temporaryDirectory = fs.mkdtempSync(path.join(os.tmpdir(), 'dgs-db-test-'));
  const caPath = path.join(temporaryDirectory, 'root.crt');
  const certificate = 'test root certificate';
  fs.writeFileSync(caPath, certificate);
  process.env.DATABASE_SSL_CA = caPath;

  const pool = createPool();
  try {
    assert.equal(pool.options.ssl.ca, certificate);
    assert.equal(pool.options.ssl.rejectUnauthorized, true);
  } finally {
    await pool.end();
  }
});
