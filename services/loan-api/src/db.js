'use strict';

// PostgreSQL pool (Tier 3 — RDS in AWS, postgres container locally).
// Config is 100% env-based; in AWS the password comes from Secrets Manager
// injected as an env var by the deploy step — never hard-coded.

const { Pool } = require('pg');

const pool = new Pool({
  host: process.env.DB_HOST || 'localhost',
  port: Number(process.env.DB_PORT || 5432),
  database: process.env.DB_NAME || 'fraudshield',
  user: process.env.DB_USER || 'fraudshield_app',
  password: process.env.DB_PASSWORD || 'change-me-local-only',
  max: 10,
  idleTimeoutMillis: 30000,
  connectionTimeoutMillis: 5000,
  // RDS in production: set DB_SSL=true (RDS CA bundle / require TLS)
  ssl: process.env.DB_SSL === 'true' ? { rejectUnauthorized: false } : undefined,
});

pool.on('error', (err) => {
  console.error('Unexpected DB pool error:', err.message);
});

async function query(text, params) {
  return pool.query(text, params);
}

async function healthCheck() {
  await pool.query('SELECT 1');
  return true;
}

module.exports = { pool, query, healthCheck };
