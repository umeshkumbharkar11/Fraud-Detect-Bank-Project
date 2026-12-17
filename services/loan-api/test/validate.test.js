'use strict';

// Unit tests for pure validation logic — run with: npm test (node --test)
const { test } = require('node:test');
const assert = require('node:assert/strict');
const { validateApplication, validateFraudReport, decisionToStatus } = require('../src/validate');

const valid = {
  fullName: 'Ulhas Narwade',
  mobile: '9876543210',
  email: 'ulhas@example.com',
  pan: 'ABCDE1234F',
  dob: '1990-05-15',
  city: 'Pune',
  kycCity: 'Pune',
  aadhaarName: 'Ulhas Narwade',
  amount: 500000,
  monthlyIncome: 80000,
  purpose: 'Home renovation',
  biometricConsent: true,
};

test('valid application passes', () => {
  assert.deepEqual(validateApplication(valid), []);
});

test('bad PAN is rejected', () => {
  const errors = validateApplication({ ...valid, pan: '12345' });
  assert.ok(errors.some((e) => e.includes('pan')));
});

test('bad mobile is rejected', () => {
  const errors = validateApplication({ ...valid, mobile: '12345' });
  assert.ok(errors.some((e) => e.includes('mobile')));
});

test('under-age applicant is rejected', () => {
  const errors = validateApplication({ ...valid, dob: '2015-01-01' });
  assert.ok(errors.some((e) => e.includes('age')));
});

test('amount out of range is rejected', () => {
  assert.ok(validateApplication({ ...valid, amount: 100 }).length > 0);
  assert.ok(validateApplication({ ...valid, amount: 99999999 }).length > 0);
});

test('missing fields are reported', () => {
  assert.ok(validateApplication({}).length >= 5);
});

test('fraud report validation', () => {
  assert.deepEqual(
    validateFraudReport({ mobile: '9876543210', scamType: 'QR code scam', description: 'Fake refund QR on WhatsApp' }),
    []
  );
  assert.ok(validateFraudReport({ mobile: '1', scamType: '', description: 'x' }).length >= 3);
});

test('decision mapping', () => {
  assert.equal(decisionToStatus('APPROVE').status, 'APPROVED_FOR_PROCESSING');
  assert.equal(decisionToStatus('REVIEW').status, 'UNDER_MANUAL_REVIEW');
  assert.equal(decisionToStatus('BLOCK').status, 'BLOCKED_FRAUD_SUSPECTED');
});
