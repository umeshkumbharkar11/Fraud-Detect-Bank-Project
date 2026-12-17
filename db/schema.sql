-- ============================================================
-- FraudShield database schema (Tier 3 — PostgreSQL / RDS)
-- Applied automatically by docker-compose (initdb) locally.
-- In AWS, run once against RDS via a bastion/SSM session:
--   psql -h <rds-endpoint> -U fraudshield_app -d fraudshield -f schema.sql
-- ============================================================

CREATE TABLE IF NOT EXISTS customers (
    id            SERIAL PRIMARY KEY,
    full_name     VARCHAR(100) NOT NULL,
    mobile        VARCHAR(15)  NOT NULL,
    email         VARCHAR(150) NOT NULL,
    pan           VARCHAR(10)  NOT NULL UNIQUE,
    dob           DATE         NOT NULL,
    city          VARCHAR(60)  NOT NULL,
    kyc_city      VARCHAR(60)  NOT NULL,
    aadhaar_name  VARCHAR(100) NOT NULL,
    created_at    TIMESTAMPTZ  NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS loan_applications (
    id                 SERIAL PRIMARY KEY,
    customer_id        INTEGER NOT NULL REFERENCES customers(id),
    amount             NUMERIC(12,2) NOT NULL CHECK (amount > 0),
    monthly_income     NUMERIC(12,2) NOT NULL CHECK (monthly_income > 0),
    purpose            VARCHAR(60) NOT NULL,
    biometric_consent  BOOLEAN NOT NULL DEFAULT FALSE,
    ip_address         VARCHAR(45),
    risk_score         INTEGER NOT NULL DEFAULT 0 CHECK (risk_score BETWEEN 0 AND 100),
    decision           VARCHAR(10) NOT NULL DEFAULT 'REVIEW'
                       CHECK (decision IN ('APPROVE','REVIEW','BLOCK')),
    status             VARCHAR(40) NOT NULL DEFAULT 'RECEIVED',
    created_at         TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_applications_customer ON loan_applications(customer_id);
CREATE INDEX IF NOT EXISTS idx_applications_created  ON loan_applications(created_at DESC);
CREATE INDEX IF NOT EXISTS idx_applications_decision ON loan_applications(decision);

CREATE TABLE IF NOT EXISTS fraud_flags (
    id             SERIAL PRIMARY KEY,
    application_id INTEGER NOT NULL REFERENCES loan_applications(id) ON DELETE CASCADE,
    flag_code      VARCHAR(60) NOT NULL,
    risk_score     INTEGER NOT NULL,
    created_at     TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_flags_application ON fraud_flags(application_id);
CREATE INDEX IF NOT EXISTS idx_flags_created     ON fraud_flags(created_at DESC);

-- Step 4 (Regular Audits): every scoring/report action is recorded.
CREATE TABLE IF NOT EXISTS audit_log (
    id             SERIAL PRIMARY KEY,
    application_id INTEGER REFERENCES loan_applications(id) ON DELETE SET NULL,
    actor          VARCHAR(60) NOT NULL,
    action         VARCHAR(60) NOT NULL,
    details        JSONB,
    created_at     TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_audit_created ON audit_log(created_at DESC);

-- Step 5 (Customer Awareness): QR-scam / fraud reports from the portal.
CREATE TABLE IF NOT EXISTS fraud_reports (
    id          SERIAL PRIMARY KEY,
    mobile      VARCHAR(15) NOT NULL,
    scam_type   VARCHAR(60) NOT NULL,
    description TEXT NOT NULL,
    status      VARCHAR(20) NOT NULL DEFAULT 'OPEN',
    created_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- ------------------------------------------------------------
-- Seed data: one genuine customer + the Bajaj case-study pattern
-- (forged documents / stolen identity -> BLOCKED).
-- ------------------------------------------------------------
INSERT INTO customers (full_name, mobile, email, pan, dob, city, kyc_city, aadhaar_name)
VALUES ('Ulhas Narwade', '9876543210', 'ulhas@example.com', 'ABCDE1234F',
        '1990-05-15', 'Pune', 'Pune', 'Ulhas Narwade')
ON CONFLICT (pan) DO NOTHING;

INSERT INTO customers (full_name, mobile, email, pan, dob, city, kyc_city, aadhaar_name)
VALUES ('Victim Person', '9000000001', 'victim@example.com', 'ZZZZZ9999Z',
        '1988-01-01', 'Delhi', 'Pune', 'Different Name On Aadhaar')
ON CONFLICT (pan) DO NOTHING;

INSERT INTO loan_applications
    (customer_id, amount, monthly_income, purpose, biometric_consent, ip_address, risk_score, decision, status)
SELECT id, 500000, 80000, 'Home renovation', TRUE, '203.0.113.10', 5, 'APPROVE', 'APPROVED_FOR_PROCESSING'
FROM customers WHERE pan = 'ABCDE1234F'
AND NOT EXISTS (SELECT 1 FROM loan_applications a JOIN customers c ON c.id = a.customer_id WHERE c.pan = 'ABCDE1234F');

-- Case study: multiple loans attempted with forged documents + stolen identity.
INSERT INTO loan_applications
    (customer_id, amount, monthly_income, purpose, biometric_consent, ip_address, risk_score, decision, status)
SELECT id, 2000000, 40000, 'Personal', FALSE, '198.51.100.77', 92, 'BLOCK', 'BLOCKED_FRAUD_SUSPECTED'
FROM customers WHERE pan = 'ZZZZZ9999Z'
AND NOT EXISTS (SELECT 1 FROM loan_applications a JOIN customers c ON c.id = a.customer_id WHERE c.pan = 'ZZZZZ9999Z');

INSERT INTO fraud_flags (application_id, flag_code, risk_score)
SELECT a.id, f.flag, 92
FROM loan_applications a
JOIN customers c ON c.id = a.customer_id
CROSS JOIN (VALUES ('DOCUMENT_NAME_MISMATCH'), ('GEO_CITY_MISMATCH'),
                  ('BIOMETRIC_NOT_CONSENTED'), ('AMOUNT_INCOME_RATIO_HIGH')) AS f(flag)
WHERE c.pan = 'ZZZZZ9999Z'
AND NOT EXISTS (SELECT 1 FROM fraud_flags ff WHERE ff.application_id = a.id);

INSERT INTO audit_log (application_id, actor, action, details)
SELECT a.id, 'fraud-engine', 'APPLICATION_SCORED',
       '{"riskScore":92,"decision":"BLOCK","note":"Seeded Bajaj case-study pattern: forged documents + stolen identity"}'::jsonb
FROM loan_applications a JOIN customers c ON c.id = a.customer_id
WHERE c.pan = 'ZZZZZ9999Z'
AND NOT EXISTS (SELECT 1 FROM audit_log al WHERE al.application_id = a.id);
