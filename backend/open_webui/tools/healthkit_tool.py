"""
title: HealthKit
description: Access the user's Apple HealthKit data (synced from iOS). Provides health metrics like steps, heart rate, sleep, nutrition, and more.
author: open-webui
version: 1.0.0
"""

import json
import logging
from typing import Optional

from pydantic import BaseModel, Field

log = logging.getLogger(__name__)


class Tools:
    """
    HealthKit tool that gives LLMs on-demand access to the user's health data.

    The iOS companion app syncs HealthKit data to the server via
    POST /api/v1/health/sync. This tool reads that stored data
    so the model can reference it when the user asks health questions.
    """

    class UserValves(BaseModel):
        enabled: bool = Field(
            default=True,
            description="Enable HealthKit data access for this user",
        )

    def __init__(self):
        pass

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
            user_valves = __user__.get("valves") if __user__ else None
            if user_valves and hasattr(user_valves, "enabled") and not user_valves.enabled:
                return json.dumps({"error": "HealthKit access is disabled by user preference."})

            from open_webui.models.health import HealthStore

            user_id = __user__.get("id") if __user__ else None
            if not user_id:
                return json.dumps({"error": "User not identified."})

            context = HealthStore.get_health_context_string(user_id)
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
            user_valves = __user__.get("valves") if __user__ else None
            if user_valves and hasattr(user_valves, "enabled") and not user_valves.enabled:
                return json.dumps({"error": "HealthKit access is disabled by user preference."})

            from open_webui.models.health import HealthStore

            user_id = __user__.get("id") if __user__ else None
            if not user_id:
                return json.dumps({"error": "User not identified."})

            health = HealthStore.get_health_data_by_user_id(user_id)
            if not health or not health.data:
                return json.dumps({
                    "error": "No health data available. The user needs to sync from the iOS app."
                })

            # Search metrics by name (fuzzy match)
            metrics = health.data.get("metrics", [])
            query = metric_name.lower().strip()

            # Build a mapping of common aliases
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

                # Direct match
                if query in name or query in mid:
                    matched.append(m)
                    continue

                # Alias match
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
                "period_days": health.data.get("periodDays"),
                "last_synced": health.updated_at,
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
            from open_webui.models.health import HealthStore

            user_id = __user__.get("id") if __user__ else None
            if not user_id:
                return json.dumps({"error": "User not identified."})

            health = HealthStore.get_health_data_by_user_id(user_id)
            if not health or not health.data:
                return json.dumps({
                    "error": "No health data available. The user needs to sync from the iOS app."
                })

            metrics = health.data.get("metrics", [])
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
                "period_days": health.data.get("periodDays"),
            }, ensure_ascii=False)

        except Exception as e:
            log.exception(f"list_available_health_metrics error: {e}")
            return json.dumps({"error": str(e)})
