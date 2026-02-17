"""
title: HealthKit
description: Access the user's Apple HealthKit data (synced from iOS). Provides health metrics like steps, heart rate, sleep, nutrition, and more.
author: open-webui
version: 2.0.0
"""

import json
import logging
from typing import Optional

from pydantic import BaseModel, Field

log = logging.getLogger(__name__)


class Tools:
    """
    HealthKit tool that gives LLMs on-demand access to the user's health data.

    The iOS companion app syncs HealthKit data into this tool's UserValves
    via the standard Open WebUI API:
        POST /api/v1/tools/id/{id}/valves/user/update

    The tool reads from __user__["valves"].health_data at runtime.
    No custom backend endpoints or database tables required.
    """

    class UserValves(BaseModel):
        enabled: bool = Field(
            default=True,
            description="Enable HealthKit data access for this user",
        )
        health_data: dict = Field(
            default_factory=dict,
            description="Health data synced from the iOS HealthKit companion app. Do not edit manually.",
        )

    def __init__(self):
        pass

    def _get_health_data(self, __user__: dict) -> Optional[dict]:
        """Extract health_data from user valves, returning None if empty."""
        valves = __user__.get("valves") if __user__ else None
        if not valves:
            return None
        if hasattr(valves, "enabled") and not valves.enabled:
            return None
        data = valves.health_data if hasattr(valves, "health_data") else None
        if not data or not isinstance(data, dict) or not data.get("metrics"):
            return None
        return data

    def _format_context(self, data: dict) -> str:
        """Format health data dict into a human-readable text summary."""
        lines = [
            "=== HealthKit Data Summary ===",
            f"Period: Last {data.get('periodDays', '?')} days",
            "",
        ]

        metrics = data.get("metrics", [])
        if not metrics:
            return ""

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
                    parts = [f"avg {self._fmt(avg)} {unit}"]
                    if mn is not None:
                        parts.append(f"min {self._fmt(mn)} {unit}")
                    if mx is not None:
                        parts.append(f"max {self._fmt(mx)} {unit}")
                    lines.append(f"  {name}: {', '.join(parts)}")
                elif total is not None:
                    lines.append(f"  {name}: {self._fmt(total)} {unit} total")
                elif latest is not None:
                    lines.append(f"  {name}: {self._fmt(latest)} {unit} (latest)")
            lines.append("")

        return "\n".join(lines)

    @staticmethod
    def _fmt(val) -> str:
        if isinstance(val, float) and val == int(val):
            return str(int(val))
        if isinstance(val, float):
            return f"{val:.1f}"
        return str(val)

    async def get_health_summary(
        self,
        __user__: dict = None,
    ) -> str:
        """
        Get a summary of the user's recent health and fitness data from Apple HealthKit.
        Call this when the user asks about their health, fitness, activity, sleep,
        heart rate, weight, nutrition, or any wellness-related topic.

        :return: A text summary of the user's health metrics including activity,
                 vitals, sleep, and nutrition data.
        """
        try:
            data = self._get_health_data(__user__)
            if data is None:
                valves = __user__.get("valves") if __user__ else None
                if valves and hasattr(valves, "enabled") and not valves.enabled:
                    return json.dumps({"error": "HealthKit access is disabled by user preference."})
                return json.dumps({
                    "error": "No health data available. The user needs to sync their HealthKit data from the iOS companion app first."
                })

            context = self._format_context(data)
            if not context:
                return json.dumps({
                    "error": "No health data available. The user needs to sync their HealthKit data from the iOS companion app first."
                })

            return json.dumps({
                "health_summary": context,
                "note": "This data was synced from the user's iPhone via Apple HealthKit. "
                        "Always remind the user you are not a medical professional."
            }, ensure_ascii=False)

        except Exception as e:
            log.exception(f"get_health_summary error: {e}")
            return json.dumps({"error": str(e)})

    async def get_health_metric(
        self,
        metric_name: str,
        __user__: dict = None,
    ) -> str:
        """
        Get a specific health metric from the user's HealthKit data.
        Use this when the user asks about a particular metric like steps,
        heart rate, sleep, weight, calories, etc.

        :param metric_name: The name of the metric to look up (e.g. "steps", "heart rate", "sleep", "weight", "calories")
        :return: JSON with the requested metric's values
        """
        try:
            data = self._get_health_data(__user__)
            if data is None:
                valves = __user__.get("valves") if __user__ else None
                if valves and hasattr(valves, "enabled") and not valves.enabled:
                    return json.dumps({"error": "HealthKit access is disabled by user preference."})
                return json.dumps({
                    "error": "No health data available. The user needs to sync from the iOS app."
                })

            metrics = data.get("metrics", [])
            query = metric_name.lower().strip()

            aliases = {
                "steps": ["step"],
                "heart rate": ["heartrate", "hr", "pulse", "bpm"],
                "resting heart rate": ["resting hr", "resting heartrate", "rhr"],
                "heart rate variability": ["hrv"],
                "sleep": ["sleep analysis", "sleeping"],
                "weight": ["body weight", "body mass"],
                "calories": ["active calories", "energy", "active energy"],
                "exercise": ["exercise minutes", "workout", "workouts"],
                "blood oxygen": ["spo2", "oxygen saturation", "o2"],
                "blood pressure": ["bp", "systolic", "diastolic"],
                "bmi": ["body mass index"],
                "body fat": ["fat percentage", "body fat percentage"],
                "distance": ["walking distance", "running distance"],
                "flights": ["flights climbed", "stairs"],
                "respiratory": ["respiratory rate", "breathing rate"],
                "protein": ["dietary protein"],
                "carbs": ["carbohydrates", "dietary carbs"],
                "fat": ["dietary fat"],
                "water": ["hydration", "dietary water"],
                "caffeine": ["coffee"],
            }

            matched = []
            for m in metrics:
                name = m.get("displayName", "").lower()
                mid = m.get("id", "").lower()

                if query in name or query in mid:
                    matched.append(m)
                    continue

                for canonical, alts in aliases.items():
                    if query == canonical or query in alts:
                        if canonical in name or any(a in name for a in alts):
                            matched.append(m)
                            break

            if not matched:
                available = [m.get("displayName", "Unknown") for m in metrics]
                return json.dumps({
                    "error": f"Metric '{metric_name}' not found.",
                    "available_metrics": available,
                    "suggestion": "Try one of the available metrics listed above.",
                })

            result = {
                "metrics": matched,
                "period_days": data.get("periodDays"),
            }
            return json.dumps(result, ensure_ascii=False, default=str)

        except Exception as e:
            log.exception(f"get_health_metric error: {e}")
            return json.dumps({"error": str(e)})

    async def list_available_health_metrics(
        self,
        __user__: dict = None,
    ) -> str:
        """
        List all available health metrics that have been synced from HealthKit.
        Call this when you need to know what data is available before querying specifics.

        :return: JSON list of available metric names and categories
        """
        try:
            data = self._get_health_data(__user__)
            if data is None:
                return json.dumps({
                    "error": "No health data available. The user needs to sync from the iOS app."
                })

            metrics = data.get("metrics", [])
            summary = []
            for m in metrics:
                summary.append({
                    "name": m.get("displayName", "Unknown"),
                    "category": m.get("category", "Other"),
                    "unit": m.get("unit", ""),
                })

            return json.dumps({
                "available_metrics": summary,
                "total_count": len(summary),
                "period_days": data.get("periodDays"),
            }, ensure_ascii=False)

        except Exception as e:
            log.exception(f"list_available_health_metrics error: {e}")
            return json.dumps({"error": str(e)})
