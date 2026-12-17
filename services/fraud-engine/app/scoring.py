"""FraudShield fraud-engine scoring logic (Step 1: Advanced AI Algorithms).

Pure-stdlib rule engine + optional scikit-learn IsolationForest anomaly model.
Kept dependency-free so unit tests run anywhere:

    python -m pytest tests/        # or
    python -m unittest discover tests

Risk score 0-100. Decision bands (from the design doc):
    score < 40   -> APPROVE
    40 <= s <=70 -> REVIEW  (manual review)
    score > 70   -> BLOCK
"""

from __future__ import annotations

import re
import time
from collections import defaultdict, deque
from dataclasses import dataclass, field

# ---------------------------------------------------------------- velocity --
# In production counters live in ElastiCache Redis (shared across instances).
# This in-memory store is the fallback for local/dev and single-instance runs.

VELOCITY_WINDOW_SECONDS = 3600
VELOCITY_LIMIT = 3  # >3 applications/hour from same PAN/mobile/IP -> flag


class InMemoryVelocityStore:
    def __init__(self, window_seconds: int = VELOCITY_WINDOW_SECONDS):
        self.window = window_seconds
        self._hits: dict[str, deque] = defaultdict(deque)

    def record_and_count(self, key: str, now: float | None = None) -> int:
        now = time.time() if now is None else now
        bucket = self._hits[key]
        bucket.append(now)
        while bucket and bucket[0] <= now - self.window:
            bucket.popleft()
        return len(bucket)


class RedisVelocityStore:
    """Redis-backed velocity counters (ElastiCache in AWS)."""

    def __init__(self, redis_client, window_seconds: int = VELOCITY_WINDOW_SECONDS):
        self.redis = redis_client
        self.window = window_seconds

    def record_and_count(self, key: str, now: float | None = None) -> int:
        now = time.time() if now is None else now
        pipe = self.redis.pipeline()
        pipe.zadd(key, {f"{now}": now})
        pipe.zremrangebyscore(key, 0, now - self.window)
        pipe.zcard(key)
        pipe.expire(key, self.window)
        return int(pipe.execute()[2])


# ------------------------------------------------------------------- model --
# Optional ML layer: IsolationForest trained on a synthetic "normal" baseline.
# If scikit-learn is not installed the engine runs rule-only (still effective).

_model = None
_model_tried = False


def _get_model():
    global _model, _model_tried
    if _model_tried:
        return _model
    _model_tried = True
    try:
        import random

        from sklearn.ensemble import IsolationForest

        rng = random.Random(42)
        # Normal baseline: amount/income ratio ~1-8, age 25-55, hour 8-21
        baseline = [
            [rng.uniform(1, 8), rng.uniform(25, 55), rng.uniform(8, 21)]
            for _ in range(500)
        ]
        _model = IsolationForest(contamination=0.05, random_state=42)
        _model.fit(baseline)
    except Exception:
        _model = None
    return _model


def ml_anomaly_points(features: list[float]) -> int:
    """Return 0-25 extra risk points from the ML model (0 if unavailable)."""
    model = _get_model()
    if model is None:
        return 0
    try:
        # decision_function: higher = more normal. Map to 0-25 points.
        raw = float(model.decision_function([features])[0])
        if raw >= 0.1:
            return 0
        if raw >= 0:
            return 8
        if raw >= -0.1:
            return 16
        return 25
    except Exception:
        return 0


# ------------------------------------------------------------------ scoring --

@dataclass
class ScoreResult:
    risk_score: int
    decision: str
    flags: list[str] = field(default_factory=list)
    breakdown: dict[str, int] = field(default_factory=dict)


def _normalize_name(name: str) -> str:
    return re.sub(r"[^a-z ]", "", (name or "").lower()).strip()


def _names_match(a: str, b: str) -> bool:
    na, nb = _normalize_name(a), _normalize_name(b)
    if not na or not nb:
        return False
    if na == nb:
        return True
    # Allow initial-vs-full first name, e.g. "U Narwade" vs "Ulhas Narwade"
    pa, pb = na.split(), nb.split()
    if pa[-1] == pb[-1] and (pa[0][0] == pb[0][0]):
        return True
    return False


def score_application(app: dict, velocity_store, now: float | None = None) -> ScoreResult:
    """Score one loan application dict. Required keys mirror loan-api payload."""
    flags: list[str] = []
    breakdown: dict[str, int] = {}

    def add(flag: str, points: int) -> None:
        flags.append(flag)
        breakdown[flag] = breakdown.get(flag, 0) + points

    # ⚡ Velocity checks (same PAN / mobile / IP, >3 per hour)
    for label, key in (
        ("VELOCITY_PAN", f"vel:pan:{app.get('pan', '')}"),
        ("VELOCITY_MOBILE", f"vel:mobile:{app.get('mobile', '')}"),
        ("VELOCITY_IP", f"vel:ip:{app.get('ipAddress', '')}"),
    ):
        if key.split(":", 2)[-1]:
            count = velocity_store.record_and_count(key, now=now)
            if count > VELOCITY_LIMIT:
                add(label, 30)

    # 📄 Document mismatch: PAN name vs Aadhaar name
    if not _names_match(app.get("fullName", ""), app.get("aadhaarName", "")):
        add("DOCUMENT_NAME_MISMATCH", 35)

    # 🌍 Geo anomaly: applying from a different city than KYC address
    city = (app.get("city") or "").strip().lower()
    kyc_city = (app.get("kycCity") or "").strip().lower()
    if city and kyc_city and city != kyc_city:
        add("GEO_CITY_MISMATCH", 15)

    # 👆 Biometric consent missing -> cannot face-match (Step 3)
    if app.get("biometricConsent") is not True:
        add("BIOMETRIC_NOT_CONSENTED", 20)

    # 💰 Amount vs income sanity: loan > 12x monthly income is unusual
    amount = float(app.get("amount") or 0)
    income = float(app.get("monthlyIncome") or 0)
    ratio = amount / income if income > 0 else 999
    if ratio > 12:
        add("AMOUNT_INCOME_RATIO_HIGH", 20)
    elif ratio > 8:
        add("AMOUNT_INCOME_RATIO_ELEVATED", 10)

    # 🌙 Odd-hour application (00:00-05:00 local) — weak signal
    hour = time.localtime(now).tm_hour if now else time.localtime().tm_hour
    if hour < 5:
        add("ODD_HOUR_APPLICATION", 5)

    # 🤖 ML anomaly layer (optional)
    age = 35.0
    dob = app.get("dob") or ""
    try:
        birth_year = int(str(dob)[:4])
        age = float(time.localtime(now).tm_year - birth_year) if now else float(time.localtime().tm_year - birth_year)
    except (ValueError, TypeError):
        pass
    ml_points = ml_anomaly_points([min(ratio, 50), age, float(hour)])
    if ml_points:
        add("ML_ANOMALY", ml_points)

    score = max(0, min(100, sum(breakdown.values())))
    if score < 40:
        decision = "APPROVE"
    elif score <= 70:
        decision = "REVIEW"
    else:
        decision = "BLOCK"
    return ScoreResult(risk_score=score, decision=decision, flags=flags, breakdown=breakdown)
