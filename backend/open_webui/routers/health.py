from typing import Optional

from fastapi import APIRouter, Depends, HTTPException, Request, status
from sqlalchemy.orm import Session

from open_webui.models.health import HealthStore, HealthDataModel, HealthDataForm
from open_webui.utils.auth import get_verified_user
from open_webui.internal.db import get_session
from open_webui.constants import ERROR_MESSAGES

router = APIRouter()


@router.get("/", response_model=Optional[HealthDataModel])
async def get_health_data(
    request: Request,
    user=Depends(get_verified_user),
    db: Session = Depends(get_session),
):
    """Get the current user's synced health data."""
    return HealthStore.get_health_data_by_user_id(user.id, db=db)


@router.get("/context")
async def get_health_context(
    request: Request,
    user=Depends(get_verified_user),
    db: Session = Depends(get_session),
):
    """Get a formatted text summary of the user's health data for LLM context."""
    context = HealthStore.get_health_context_string(user.id, db=db)
    if context is None:
        return {"context": None, "available": False}
    return {"context": context, "available": True}


@router.post("/sync", response_model=Optional[HealthDataModel])
async def sync_health_data(
    request: Request,
    form_data: HealthDataForm,
    user=Depends(get_verified_user),
    db: Session = Depends(get_session),
):
    """
    Sync health data from the iOS app.

    The iOS app calls this endpoint to push HealthKit data.
    Upserts (insert or update) the user's health record.
    """
    result = HealthStore.upsert_health_data(user.id, form_data, db=db)
    if result:
        return result
    raise HTTPException(
        status_code=status.HTTP_400_BAD_REQUEST,
        detail=ERROR_MESSAGES.DEFAULT(),
    )


@router.delete("/")
async def delete_health_data(
    request: Request,
    user=Depends(get_verified_user),
    db: Session = Depends(get_session),
):
    """Delete all health data for the current user."""
    success = HealthStore.delete_health_data_by_user_id(user.id, db=db)
    if success:
        return {"status": True}
    raise HTTPException(
        status_code=status.HTTP_400_BAD_REQUEST,
        detail=ERROR_MESSAGES.DEFAULT(),
    )
