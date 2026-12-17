"""Unit tests for fraud scoring — pure stdlib, no FastAPI/Redis needed.

Run from services/fraud-engine:  python -m unittest discover tests -v
"""

import os
import sys
import time
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))

from app.scoring import InMemoryVelocityStore, score_application  # noqa: E402

# Fixed daytime timestamp so odd-hour rule never fires in tests (12:00 local
# is approximated by using a known epoch and only asserting relative bands).
NOW = time.mktime((2026, 12, 17, 12, 0, 0, 0, 0, -1))

CLEAN = {
    "fullName": "Ulhas Narwade",
    "mobile": "9876543210",
    "email": "ulhas@example.com",
    "pan": "ABCDE1234F",
    "dob": "1990-05-15",
    "city": "Pune",
    "kycCity": "Pune",
    "aadhaarName": "Ulhas Narwade",
    "amount": 500000,
    "monthlyIncome": 80000,
    "purpose": "Home renovation",
    "biometricConsent": True,
    "ipAddress": "203.0.113.10",
}


class TestScoring(unittest.TestCase):
    def setUp(self):
        self.store = InMemoryVelocityStore()

    def test_clean_application_approves(self):
        result = score_application(dict(CLEAN), self.store, now=NOW)
        self.assertEqual(result.decision, "APPROVE")
        self.assertLess(result.risk_score, 40)

    def test_document_mismatch_flagged(self):
        app = dict(CLEAN, aadhaarName="Ramesh Patil")
        result = score_application(app, self.store, now=NOW)
        self.assertIn("DOCUMENT_NAME_MISMATCH", result.flags)
        self.assertGreaterEqual(result.risk_score, 35)

    def test_forged_case_study_blocks(self):
        # Bajaj case study pattern: forged docs + different city + no biometric
        app = dict(
            CLEAN,
            aadhaarName="Victim Person",
            city="Delhi",
            kycCity="Pune",
            biometricConsent=False,
            amount=2000000,
            monthlyIncome=40000,
        )
        result = score_application(app, self.store, now=NOW)
        self.assertEqual(result.decision, "BLOCK")
        self.assertGreater(result.risk_score, 70)

    def test_velocity_attack_flagged(self):
        result = None
        for i in range(5):
            result = score_application(dict(CLEAN), self.store, now=NOW + i)
        self.assertTrue(any(f.startswith("VELOCITY") for f in result.flags))

    def test_geo_mismatch_adds_points(self):
        app = dict(CLEAN, city="Mumbai")
        result = score_application(app, self.store, now=NOW)
        self.assertIn("GEO_CITY_MISMATCH", result.flags)

    def test_score_capped_at_100(self):
        app = dict(
            CLEAN,
            aadhaarName="Someone Else",
            city="Delhi",
            biometricConsent=False,
            amount=5000000,
            monthlyIncome=10000,
        )
        for i in range(6):
            result = score_application(app, self.store, now=NOW + i)
        self.assertLessEqual(result.risk_score, 100)


if __name__ == "__main__":
    unittest.main()
