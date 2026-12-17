'use strict';

// Pure validation logic — no DB/network, unit-testable with `node --test`.

const PAN_RE = /^[A-Z]{5}[0-9]{4}[A-Z]$/;
const MOBILE_RE = /^[6-9][0-9]{9}$/;
const EMAIL_RE = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;

function validateApplication(body) {
  const errors = [];
  if (!body || typeof body !== 'object') return ['Request body must be a JSON object'];

  const requiredStrings = ['fullName', 'mobile', 'email', 'pan', 'dob', 'city', 'kycCity', 'aadhaarName', 'purpose'];
  for (const field of requiredStrings) {
    if (!body[field] || typeof body[field] !== 'string' || !body[field].trim()) {
      errors.push(`${field} is required`);
    }
  }
  if (errors.length) return errors;

  if (!PAN_RE.test(body.pan.trim().toUpperCase())) errors.push('pan must match format ABCDE1234F');
  if (!MOBILE_RE.test(body.mobile.trim())) errors.push('mobile must be a 10-digit Indian mobile number');
  if (!EMAIL_RE.test(body.email.trim())) errors.push('email is not valid');

  const dob = new Date(body.dob);
  if (Number.isNaN(dob.getTime())) {
    errors.push('dob must be a valid date');
  } else {
    const age = (Date.now() - dob.getTime()) / (365.25 * 24 * 3600 * 1000);
    if (age < 21 || age > 70) errors.push('applicant age must be between 21 and 70');
  }

  const amount = Number(body.amount);
  if (!Number.isFinite(amount) || amount < 10000 || amount > 5000000) {
    errors.push('amount must be between ₹10,000 and ₹50,00,000');
  }
  const income = Number(body.monthlyIncome);
  if (!Number.isFinite(income) || income < 10000) {
    errors.push('monthlyIncome must be at least ₹10,000');
  }
  if (typeof body.biometricConsent !== 'boolean') {
    errors.push('biometricConsent (true/false) is required');
  }
  return errors;
}

function validateFraudReport(body) {
  const errors = [];
  if (!body || typeof body !== 'object') return ['Request body must be a JSON object'];
  if (!body.mobile || !MOBILE_RE.test(String(body.mobile).trim())) {
    errors.push('mobile must be a 10-digit Indian mobile number');
  }
  if (!body.scamType || !String(body.scamType).trim()) errors.push('scamType is required');
  if (!body.description || String(body.description).trim().length < 10) {
    errors.push('description must be at least 10 characters');
  }
  return errors;
}

// Decision → customer-facing status + message
function decisionToStatus(decision) {
  switch (decision) {
    case 'APPROVE':
      return { status: 'APPROVED_FOR_PROCESSING', message: 'Your application passed fraud checks and is being processed.' };
    case 'REVIEW':
      return { status: 'UNDER_MANUAL_REVIEW', message: 'Your application needs additional verification. Our team will contact you.' };
    case 'BLOCK':
      return { status: 'BLOCKED_FRAUD_SUSPECTED', message: 'Your application could not be processed due to security checks. If this is a mistake, visit your nearest branch with original documents.' };
    default:
      return { status: 'RECEIVED', message: 'Application received.' };
  }
}

module.exports = { validateApplication, validateFraudReport, decisionToStatus, PAN_RE, MOBILE_RE };
