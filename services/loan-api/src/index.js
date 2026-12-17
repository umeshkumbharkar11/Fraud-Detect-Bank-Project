'use strict';

/**
 * FraudShield loan-api (Tier 2)
 * - POST /api/applications      submit loan application → fraud-engine scoring → decision
 * - GET  /api/applications/:id  application status
 * - GET  /api/applications      recent applications (ops dashboard)
 * - POST /api/fraud-reports     QR-scam / fraud report (Step 5: customer awareness)
 * - GET  /health                liveness + DB check
 * - GET  /metrics               Prometheus text metrics
 */

const express = require('express');
const db = require('./db');
const { validateApplication, validateFraudReport, decisionToStatus } = require('./validate');

const app = express();
app.use(express.json({ limit: '64kb' }));
app.disable('x-powered-by');

const PORT = Number(process.env.PORT || 3000);
const FRAUD_ENGINE_URL = process.env.FRAUD_ENGINE_URL || 'http://fraud-engine:8000';
const NOTIFY_URL = process.env.NOTIFY_URL || 'http://notify-service:3001';

// ---- simple Prometheus counters (no extra dependency) ----
const metrics = {
  applicationsTotal: 0,
  applicationsByDecision: { APPROVE: 0, REVIEW: 0, BLOCK: 0 },
  fraudReportsTotal: 0,
  httpRequestsTotal: 0,
};
app.use((req, res, next) => {
  metrics.httpRequestsTotal += 1;
  next();
});

async function callFraudEngine(payload, clientIp) {
  const res = await fetch(`${FRAUD_ENGINE_URL}/score`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ ...payload, ipAddress: clientIp }),
    signal: AbortSignal.timeout(5000),
  });
  if (!res.ok) throw new Error(`fraud-engine responded ${res.status}`);
  return res.json(); // { riskScore, decision, flags: [...] }
}

async function notify(channel, to, subject, message) {
  // Fire-and-forget: notification failure must never fail the application.
  try {
    await fetch(`${NOTIFY_URL}/notify`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ channel, to, subject, message }),
      signal: AbortSignal.timeout(3000),
    });
  } catch (err) {
    console.error('notify failed (non-fatal):', err.message);
  }
}

async function audit(applicationId, actor, action, details) {
  try {
    await db.query(
      'INSERT INTO audit_log (application_id, actor, action, details) VALUES ($1,$2,$3,$4)',
      [applicationId, actor, action, JSON.stringify(details)]
    );
  } catch (err) {
    console.error('audit log failed (non-fatal):', err.message);
  }
}

// ---------- Submit application ----------
app.post('/api/applications', async (req, res) => {
  const errors = validateApplication(req.body);
  if (errors.length) return res.status(400).json({ error: errors.join('; ') });

  const b = req.body;
  const clientIp = (req.headers['x-forwarded-for'] || req.socket.remoteAddress || '').split(',')[0].trim();

  try {
    // 1) Upsert customer
    const customer = await db.query(
      `INSERT INTO customers (full_name, mobile, email, pan, dob, city, kyc_city, aadhaar_name)
       VALUES ($1,$2,$3,$4,$5,$6,$7,$8)
       ON CONFLICT (pan) DO UPDATE SET mobile = EXCLUDED.mobile, email = EXCLUDED.email
       RETURNING id`,
      [b.fullName.trim(), b.mobile.trim(), b.email.trim(), b.pan.trim().toUpperCase(), b.dob,
       b.city.trim(), b.kycCity.trim(), b.aadhaarName.trim()]
    );
    const customerId = customer.rows[0].id;

    // 2) Score with fraud-engine (Step 1: AI algorithms). Fail-safe: if the
    //    engine is down, route to manual review — never auto-approve blind.
    let scoring;
    try {
      scoring = await callFraudEngine(b, clientIp);
    } catch (err) {
      console.error('fraud-engine unavailable, defaulting to REVIEW:', err.message);
      scoring = { riskScore: 50, decision: 'REVIEW', flags: ['FRAUD_ENGINE_UNAVAILABLE'] };
    }
    const { status, message } = decisionToStatus(scoring.decision);

    // 3) Persist application + flags
    const appRow = await db.query(
      `INSERT INTO loan_applications
         (customer_id, amount, monthly_income, purpose, biometric_consent, ip_address, risk_score, decision, status)
       VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9) RETURNING id, created_at`,
      [customerId, Number(b.amount), Number(b.monthlyIncome), b.purpose, b.biometricConsent,
       clientIp, scoring.riskScore, scoring.decision, status]
    );
    const applicationId = appRow.rows[0].id;

    for (const flag of scoring.flags || []) {
      await db.query(
        'INSERT INTO fraud_flags (application_id, flag_code, risk_score) VALUES ($1,$2,$3)',
        [applicationId, flag, scoring.riskScore]
      );
    }
    await audit(applicationId, 'loan-api', 'APPLICATION_SCORED', scoring);

    metrics.applicationsTotal += 1;
    if (metrics.applicationsByDecision[scoring.decision] !== undefined) {
      metrics.applicationsByDecision[scoring.decision] += 1;
    }

    // 4) Notify customer (Step 5) + fraud team on BLOCK
    await notify('sms', b.mobile, 'FraudShield application update',
      `Application #${applicationId}: ${status}. Never share OTPs. Report scams on our portal.`);
    if (scoring.decision === 'BLOCK') {
      await notify('email', process.env.FRAUD_TEAM_EMAIL || 'fraud-team@example.com',
        `🚨 Fraud blocked: application #${applicationId}`,
        `Risk score ${scoring.riskScore}/100. Flags: ${(scoring.flags || []).join(', ')}`);
    }

    return res.status(201).json({
      applicationId,
      status,
      decision: scoring.decision,
      riskScore: scoring.riskScore,
      flags: scoring.flags || [],
      message,
    });
  } catch (err) {
    console.error('POST /api/applications failed:', err);
    return res.status(500).json({ error: 'Internal error while processing application' });
  }
});

// ---------- Application status ----------
app.get('/api/applications/:id', async (req, res) => {
  const id = Number(req.params.id);
  if (!Number.isInteger(id) || id <= 0) return res.status(400).json({ error: 'Invalid application id' });
  try {
    const result = await db.query(
      `SELECT id, amount, purpose, risk_score, decision, status, created_at
       FROM loan_applications WHERE id = $1`,
      [id]
    );
    if (!result.rows.length) return res.status(404).json({ error: 'Application not found' });
    const r = result.rows[0];
    return res.json({
      id: r.id, amount: r.amount, purpose: r.purpose,
      riskScore: r.risk_score, decision: r.decision, status: r.status, createdAt: r.created_at,
    });
  } catch (err) {
    console.error('GET /api/applications/:id failed:', err);
    return res.status(500).json({ error: 'Internal error' });
  }
});

// ---------- Recent applications (ops) ----------
app.get('/api/applications', async (req, res) => {
  try {
    const result = await db.query(
      `SELECT a.id, c.full_name, a.amount, a.risk_score, a.decision, a.status, a.created_at
       FROM loan_applications a JOIN customers c ON c.id = a.customer_id
       ORDER BY a.created_at DESC LIMIT 50`
    );
    return res.json({ applications: result.rows });
  } catch (err) {
    console.error('GET /api/applications failed:', err);
    return res.status(500).json({ error: 'Internal error' });
  }
});

// ---------- Fraud / QR scam report ----------
app.post('/api/fraud-reports', async (req, res) => {
  const errors = validateFraudReport(req.body);
  if (errors.length) return res.status(400).json({ error: errors.join('; ') });
  try {
    const result = await db.query(
      'INSERT INTO fraud_reports (mobile, scam_type, description) VALUES ($1,$2,$3) RETURNING id',
      [req.body.mobile.trim(), req.body.scamType.trim(), req.body.description.trim()]
    );
    metrics.fraudReportsTotal += 1;
    await audit(null, 'customer', 'FRAUD_REPORT_SUBMITTED', { reportId: result.rows[0].id, scamType: req.body.scamType });
    return res.status(201).json({ reportId: result.rows[0].id, message: 'Report recorded. Thank you for staying alert.' });
  } catch (err) {
    console.error('POST /api/fraud-reports failed:', err);
    return res.status(500).json({ error: 'Internal error' });
  }
});

// ---------- Health & metrics ----------
app.get('/health', async (req, res) => {
  try {
    await db.healthCheck();
    return res.json({ status: 'ok', service: 'loan-api', db: 'ok' });
  } catch (err) {
    return res.status(503).json({ status: 'degraded', service: 'loan-api', db: 'unreachable' });
  }
});

app.get('/metrics', (req, res) => {
  res.set('Content-Type', 'text/plain; version=0.0.4');
  res.send([
    '# HELP fraudshield_applications_total Total loan applications processed',
    '# TYPE fraudshield_applications_total counter',
    `fraudshield_applications_total ${metrics.applicationsTotal}`,
    '# HELP fraudshield_applications_by_decision Applications by fraud decision',
    '# TYPE fraudshield_applications_by_decision counter',
    `fraudshield_applications_by_decision{decision="APPROVE"} ${metrics.applicationsByDecision.APPROVE}`,
    `fraudshield_applications_by_decision{decision="REVIEW"} ${metrics.applicationsByDecision.REVIEW}`,
    `fraudshield_applications_by_decision{decision="BLOCK"} ${metrics.applicationsByDecision.BLOCK}`,
    '# HELP fraudshield_fraud_reports_total QR-scam / fraud reports submitted',
    '# TYPE fraudshield_fraud_reports_total counter',
    `fraudshield_fraud_reports_total ${metrics.fraudReportsTotal}`,
    '# HELP fraudshield_http_requests_total HTTP requests to loan-api',
    '# TYPE fraudshield_http_requests_total counter',
    `fraudshield_http_requests_total ${metrics.httpRequestsTotal}`,
    '',
  ].join('\n'));
});

app.use((req, res) => res.status(404).json({ error: 'Not found' }));

if (require.main === module) {
  app.listen(PORT, () => console.log(`loan-api listening on :${PORT}`));
}

module.exports = app;
