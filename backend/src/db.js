```javascript
const { Pool } = require('pg');
const fs = require('node:fs');
const path = require('node:path');

function createPool() {
  const connectionString = process.env.DATABASE_URL;

  if (!connectionString) {
    throw new Error('DATABASE_URL must be set.');
  }

  let databaseUrl;

  try {
    databaseUrl = new URL(connectionString);
  } catch {
    throw new Error(
      'DATABASE_URL must be a valid PostgreSQL connection URI.'
    );
  }

  if (!['postgres:', 'postgresql:'].includes(databaseUrl.protocol)) {
    throw new Error('DATABASE_URL must use the PostgreSQL protocol.');
  }

  const sslEnabled = process.env.DATABASE_SSL === 'true';
  const sslCa = (process.env.DATABASE_SSL_CA || '').trim();

  let ssl;

  if (sslEnabled) {
    ssl = {
      rejectUnauthorized: true,
    };

    if (sslCa) {
      if (sslCa.includes('BEGIN CERTIFICATE')) {
        // Certificate supplied directly through Render environment variables.
        ssl.ca = sslCa.replace(/\\n/g, '\n');
      } else {
        // Certificate supplied through a local file path.
        const resolvedCaPath = path.isAbsolute(sslCa)
          ? sslCa
          : path.resolve(process.cwd(), sslCa);

        if (!fs.existsSync(resolvedCaPath)) {
          throw new Error(
            'Database SSL certificate not found: ' + resolvedCaPath
          );
        }

        ssl.ca = fs.readFileSync(resolvedCaPath, 'utf8');
      }
    }
  }

  return new Pool({
    connectionString,
    ...(sslEnabled ? { ssl } : {}),
    connectionTimeoutMillis: 15000,
    idleTimeoutMillis: 30000,
    max: 10,
  });
}

module.exports = { createPool };
```