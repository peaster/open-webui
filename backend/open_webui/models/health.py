import json
import time
import uuid
from typing import Optional

from sqlalchemy.orm import Session
from open_webui.internal.db import Base, get_db_context
from pydantic import BaseModel, ConfigDict
from sqlalchemy import BigInteger, Column, String, Text, JSON

####################
# Health Data DB Schema
####################


class HealthData(Base):
    __tablename__ = "health_data"

    id = Column(String, primary_key=True, unique=True)
    user_id = Column(String, index=True)
    data = Column(JSON)  # Full HealthKit summary JSON
    meta = Column(JSON, nullable=True)  # Device info, sync metadata
    updated_at = Column(BigInteger)
    created_at = Column(BigInteger)


class HealthDataModel(BaseModel):
    id: str
    user_id: str
    data: dict
    meta: Optional[dict] = None
    updated_at: int
    created_at: int

    model_config = ConfigDict(from_attributes=True)


####################
# Forms
####################


class HealthDataForm(BaseModel):
    data: dict  # The HealthKit summary payload
    meta: Optional[dict] = None


####################
# Data Access
####################


class HealthDataTable:
    def upsert_health_data(
        self,
        user_id: str,
        form: HealthDataForm,
        db: Optional[Session] = None,
    ) -> Optional[HealthDataModel]:
        """Insert or update the user's health data (one record per user)."""
        with get_db_context(db) as db:
            existing = (
                db.query(HealthData).filter_by(user_id=user_id).first()
            )

            if existing:
                existing.data = form.data
                existing.meta = form.meta
                existing.updated_at = int(time.time())
                db.commit()
                db.refresh(existing)
                return HealthDataModel.model_validate(existing)

            id = str(uuid.uuid4())
            health = HealthDataModel(
                id=id,
                user_id=user_id,
                data=form.data,
                meta=form.meta,
                created_at=int(time.time()),
                updated_at=int(time.time()),
            )
            result = HealthData(**health.model_dump())
            db.add(result)
            db.commit()
            db.refresh(result)
            return HealthDataModel.model_validate(result) if result else None

    def get_health_data_by_user_id(
        self, user_id: str, db: Optional[Session] = None
    ) -> Optional[HealthDataModel]:
        with get_db_context(db) as db:
            try:
                result = (
                    db.query(HealthData).filter_by(user_id=user_id).first()
                )
                if result:
                    return HealthDataModel.model_validate(result)
                return None
            except Exception:
                return None

    def delete_health_data_by_user_id(
        self, user_id: str, db: Optional[Session] = None
    ) -> bool:
        with get_db_context(db) as db:
            try:
                db.query(HealthData).filter_by(user_id=user_id).delete()
                db.commit()
                return True
            except Exception:
                return False

    def get_health_context_string(
        self, user_id: str, db: Optional[Session] = None
    ) -> Optional[str]:
        """Return a formatted text summary of the user's health data for LLM context."""
        health = self.get_health_data_by_user_id(user_id, db=db)
        if not health or not health.data:
            return None

        data = health.data
        lines = [
            "=== HealthKit Data Summary ===",
            f"Period: Last {data.get('periodDays', '?')} days "
            f"(synced {time.strftime('%b %d, %Y', time.localtime(health.updated_at))})",
            "",
        ]

        metrics = data.get("metrics", [])
        if not metrics:
            return None

        # Group by category
        categories: dict[str, list] = {}
        for metric in metrics:
            cat = metric.get("category", "Other")
            categories.setdefault(cat, []).append(metric)

        for category in sorted(categories.keys()):
            lines.append(f"[{category}]")
            for m in categories[category]:
                name = m.get("displayName", m.get("id", "Unknown"))
                unit = m.get("unit", "")
                avg = m.get("average")
                total = m.get("total")
                latest = m.get("latest")
                mn = m.get("min")
                mx = m.get("max")

                if avg is not None:
                    parts = [f"avg {_fmt(avg)} {unit}"]
                    if mn is not None:
                        parts.append(f"min {_fmt(mn)} {unit}")
                    if mx is not None:
                        parts.append(f"max {_fmt(mx)} {unit}")
                    lines.append(f"  {name}: {', '.join(parts)}")
                elif total is not None:
                    lines.append(f"  {name}: {_fmt(total)} {unit} total")
                elif latest is not None:
                    lines.append(f"  {name}: {_fmt(latest)} {unit} (latest)")
            lines.append("")

        return "\n".join(lines)


def _fmt(val) -> str:
    """Format a numeric value cleanly."""
    if isinstance(val, float) and val == int(val):
        return str(int(val))
    if isinstance(val, float):
        return f"{val:.1f}"
    return str(val)


HealthStore = HealthDataTable()
