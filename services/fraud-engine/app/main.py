"""FraudShield fraud-engine API (Tier 2).

POST /score   -> { riskScore, decision, flags, breakdown }
GET  /health  -> liveness
GET  /metrics -> Prometheus text metrics

Velocity counters use Redis when REDIS_URL is set and reachable
(ElastiCache in AWS), otherwise an in-memory fallback.
"""

from __future__ import annotations

import os

from fastapi import FastAPI
from pydantic import BaseModel, Field

from app.scoring import InMemoryVelocityStore, RedisVelocityStore, score_application

app = FastAPI(title="FraudShield Fraud Engine", version="1.0.0")


def _make_velocity_store():
    redis_url = os.getenv("REDIS_URL", "")
    if redis_url:
        try:
            import redis

            client = redis.Redis.from_url(redis_url, socket_connect_timeout=2)
            client.ping()
            print(f"fraud-engine: using Redis velocity store ({redis_url})")
            return RedisVelocityStore(client)
        except Exception as exc:  # fall back, never crash scoring
            print(f"fraud-engine: Redis unavailable ({exc}), using in-memory store")
    return InMemoryVelocityStore()


velocity_store = _make_velocity_store()
_metrics = {"scored": 0, "APPROVE": 0, "REVIEW": 0, "BLOCK": 0}


class ApplicationIn(BaseModel):
    fullName: str
    mobile: str
    email: str = ""
    pan: str
    dob: str = ""
    city: str = ""
    kycCity: str = ""
    aadhaarName: str = ""
    amount: float = Field(default=0, ge=0)
    monthlyIncome: float = Field(default=0, ge=0)
    purpose: str = ""
    biometricConsent: bool = False
    ipAddress: str = ""


@app.post("/score")
def score(payload: ApplicationIn):
    result = score_application(payload.model_dump(), velocity_store)
    _metrics["scored"] += 1
    _metrics[result.decision] += 1
    return {
        "riskScore": result.risk_score,
        "decision": result.decision,
        "flags": result.flags,
        "breakdown": result.breakdown,
    }


@app.get("/health")
def health():
    return {"status": "ok", "service": "fraud-engine"}


@app.get("/metrics")
def metrics():
    from fastapi.responses import PlainTextResponse

    lines = [
        "# HELP fraudshield_scored_total Applications scored by fraud-engine",
        "# TYPE fraudshield_scored_total counter",
        f"fraudshield_scored_total {_metrics['scored']}",
        "# HELP fraudshield_decisions_total Fraud decisions by type",
        "# TYPE fraudshield_decisions_total counter",
        f'fraudshield_decisions_total{{decision="APPROVE"}} {_metrics["APPROVE"]}',
        f'fraudshield_decisions_total{{decision="REVIEW"}} {_metrics["REVIEW"]}',
        f'fraudshield_decisions_total{{decision="BLOCK"}} {_metrics["BLOCK"]}',
        "",
    ]
    return PlainTextResponse("\n".join(lines), media_type="text/plain; version=0.0.4")
