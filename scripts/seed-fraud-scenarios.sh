#!/bin/bash
# FraudShield — simulate the 6 production use-case scenarios against a running stack.
# Usage: ./scripts/seed-fraud-scenarios.sh [base-url]   (default http://localhost:8080)
# Local: docker compose up --build, then run this script.

set -uo pipefail
BASE="${1:-http://localhost:8080}"
API="$BASE/api"

post() { curl -s -X POST "$1" -H 'Content-Type: application/json' -d "$2"; echo; }

echo "=== Scenario 0: Genuine application (expect APPROVE ✅) ==="
post "$API/applications" '{
  "fullName":"Ulhas Narwade","mobile":"9876543210","email":"ulhas@example.com",
  "pan":"ABCDE1234F","dob":"1990-05-15","city":"Pune","kycCity":"Pune",
  "aadhaarName":"Ulhas Narwade","amount":500000,"monthlyIncome":80000,
  "purpose":"Home renovation","biometricConsent":true}'

echo
echo "=== Scenario 1: Forged documents + stolen identity (Bajaj case study, expect BLOCK 🔴) ==="
post "$API/applications" '{
  "fullName":"Victim Person","mobile":"9000000001","email":"victim@example.com",
  "pan":"ZZZZZ9999Z","dob":"1988-01-01","city":"Delhi","kycCity":"Pune",
  "aadhaarName":"Different Name On Aadhaar","amount":2000000,"monthlyIncome":40000,
  "purpose":"Personal","biometricConsent":false}'

echo
echo "=== Scenario 2: Velocity attack — 5 rapid applications, same PAN (expect VELOCITY flag ⚡) ==="
for i in 1 2 3 4 5; do
  echo "--- attempt $i"
  post "$API/applications" '{
    "fullName":"Bot Applicant","mobile":"9111111111","email":"bot@example.com",
    "pan":"BOTXX1111B","dob":"1995-01-01","city":"Pune","kycCity":"Pune",
    "aadhaarName":"Bot Applicant","amount":100000,"monthlyIncome":50000,
    "purpose":"Personal","biometricConsent":true}'
done

echo
echo "=== Scenario 3: Stolen identity, name mismatch only (expect REVIEW 🟡) ==="
post "$API/applications" '{
  "fullName":"Real Owner","mobile":"9222222222","email":"owner@example.com",
  "pan":"OWNXX2222O","dob":"1992-03-03","city":"Pune","kycCity":"Pune",
  "aadhaarName":"Completely Different","amount":300000,"monthlyIncome":60000,
  "purpose":"Education","biometricConsent":true}'

echo
echo "=== Scenario 4: QR code scam report (Step 5 awareness 📱) ==="
post "$API/fraud-reports" '{
  "mobile":"9876543210","scamType":"QR code scam",
  "description":"Received WhatsApp QR code claiming cashback refund from fake finance company"}'

echo
echo "=== Scenario 5: Audit trail check (recent applications, ops view 🧾) ==="
curl -s "$API/applications" | head -c 1200; echo

echo
echo "=== Scenario 6: Load smoke test — 20 concurrent genuine applications 🔥 ==="
for i in $(seq 1 20); do
  post "$API/applications" "{
    \"fullName\":\"Load User $i\",\"mobile\":\"93333333$(printf %02d $i)\",\"email\":\"load$i@example.com\",
    \"pan\":\"LOADX$(printf %04d $i)L\",\"dob\":\"1991-01-01\",\"city\":\"Pune\",\"kycCity\":\"Pune\",
    \"aadhaarName\":\"Load User $i\",\"amount\":200000,\"monthlyIncome\":70000,
    \"purpose\":\"Personal\",\"biometricConsent\":true}" > /dev/null &
done
wait
echo "Load smoke test complete. Check Grafana: http://localhost:3002"
