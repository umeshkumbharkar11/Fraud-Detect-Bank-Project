// FraudShield portal frontend logic — talks to loan-api via Nginx /api proxy.
'use strict';

const API_BASE = '/api';

function showResult(el, message, ok) {
  el.textContent = message;
  el.className = 'result ' + (ok ? 'ok' : 'err');
}

async function postJson(path, payload) {
  const res = await fetch(API_BASE + path, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify(payload),
  });
  const data = await res.json().catch(() => ({}));
  if (!res.ok) {
    throw new Error(data.error || `Request failed (${res.status})`);
  }
  return data;
}

// ---------- Apply ----------
document.getElementById('apply-form').addEventListener('submit', async (event) => {
  event.preventDefault();
  const resultEl = document.getElementById('apply-result');
  const form = new FormData(event.target);
  const payload = {
    fullName: form.get('fullName').trim(),
    mobile: form.get('mobile').trim(),
    email: form.get('email').trim(),
    pan: form.get('pan').trim().toUpperCase(),
    dob: form.get('dob'),
    city: form.get('city').trim(),
    kycCity: form.get('kycCity').trim(),
    aadhaarName: form.get('aadhaarName').trim(),
    amount: Number(form.get('amount')),
    monthlyIncome: Number(form.get('monthlyIncome')),
    purpose: form.get('purpose'),
    biometricConsent: form.get('biometricConsent') === 'yes',
  };
  showResult(resultEl, '⏳ Submitting securely… AI fraud checks running 🤖', true);
  try {
    const data = await postJson('/applications', payload);
    const icon = data.decision === 'APPROVE' ? '✅' : data.decision === 'REVIEW' ? '🟡' : '🔴';
    showResult(
      resultEl,
      `${icon} Application #${data.applicationId} received. Status: ${data.status}. ` +
        `Risk score: ${data.riskScore}/100. ${data.message}`,
      data.decision !== 'BLOCK'
    );
    event.target.reset();
  } catch (err) {
    showResult(resultEl, `❌ ${err.message}`, false);
  }
});

// ---------- Status ----------
document.getElementById('status-form').addEventListener('submit', async (event) => {
  event.preventDefault();
  const resultEl = document.getElementById('status-result');
  const id = new FormData(event.target).get('applicationId').trim();
  try {
    const res = await fetch(`${API_BASE}/applications/${encodeURIComponent(id)}`);
    const data = await res.json().catch(() => ({}));
    if (!res.ok) throw new Error(data.error || `Request failed (${res.status})`);
    showResult(
      resultEl,
      `Application #${data.id}: ${data.status} · Amount ₹${Number(data.amount).toLocaleString('en-IN')} · ` +
        `Risk score ${data.riskScore}/100 · Applied ${new Date(data.createdAt).toLocaleString('en-IN')}`,
      true
    );
  } catch (err) {
    showResult(resultEl, `❌ ${err.message}`, false);
  }
});

// ---------- Fraud / QR scam report ----------
document.getElementById('report-form').addEventListener('submit', async (event) => {
  event.preventDefault();
  const resultEl = document.getElementById('report-result');
  const form = new FormData(event.target);
  const payload = {
    mobile: form.get('mobile').trim(),
    scamType: form.get('scamType'),
    description: form.get('description').trim(),
  };
  try {
    const data = await postJson('/fraud-reports', payload);
    showResult(resultEl, `✅ Report #${data.reportId} recorded. Thank you — stay alert, never scan QR codes to receive money.`, true);
    event.target.reset();
  } catch (err) {
    showResult(resultEl, `❌ ${err.message}`, false);
  }
});
