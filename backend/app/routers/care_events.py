import uuid
from datetime import datetime

from fastapi import APIRouter, Depends, HTTPException, Response, status
from pydantic import ValidationError
from sqlalchemy import select
from sqlalchemy.dialects.postgresql import insert
from sqlalchemy.ext.asyncio import AsyncSession

from app.auth import get_current_user, require_family_id
from app.db import get_db
from app.models import CareEvent, Child, User
from app.schemas import CareEventCreate, CareEventResponse, CareEventUpdate, CareImportBatch, SolidDetails
from app.services.push import notify_family_partners

router = APIRouter(prefix="/v1/care-events", tags=["care-events"])

_PARTNER_PUSH_TYPES = {"feeding", "diaper", "sleep"}
_TYPE_LABELS = {
    "feeding": "Feed",
    "diaper": "Diaper",
    "sleep": "Sleep",
    "pumping": "Pumping",
    "medication": "Medication",
    "note": "Note",
}


def _author_display_name(user: User) -> str:
    name = (user.display_name or "").strip()
    if name:
        return name
    local = user.email.split("@")[0].strip()
    return local.capitalize() if local else "Partner"


def _nursing_in_progress(event: CareEvent) -> bool:
    timer = event.details.get("nursing")
    return event.type == "feeding" and isinstance(timer, dict) and timer.get("in_progress") is True


async def _notify_logged(db: AsyncSession, event: CareEvent, user: User) -> None:
    label = _TYPE_LABELS.get(event.type, event.type)
    await notify_family_partners(
        db,
        family_id=event.family_id,
        actor_user_id=user.id,
        title=f"{_author_display_name(user)} logged {label.lower()}",
        body="Open Enfold to see the latest update.",
    )


async def _assert_child_access(db: AsyncSession, child_id: uuid.UUID, family_id: uuid.UUID) -> Child:
    child = (
        await db.execute(select(Child).where(Child.id == child_id, Child.family_id == family_id))
    ).scalar_one_or_none()
    if child is None:
        raise HTTPException(status_code=404, detail="Child not found")
    return child


async def _get_event_for_family(
    db: AsyncSession, event_id: uuid.UUID, family_id: uuid.UUID
) -> CareEvent:
    event = (
        await db.execute(
            select(CareEvent).where(
                CareEvent.id == event_id,
                CareEvent.family_id == family_id,
            )
        )
    ).scalar_one_or_none()
    if event is None:
        raise HTTPException(status_code=404, detail="Care event not found")
    return event


@router.get("", response_model=list[CareEventResponse])
async def list_care_events(
    child_id: uuid.UUID,
    since: datetime | None = None,
    include_live_nursing: bool = False,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
    include_solids: bool = False,
) -> list[CareEvent]:
    family_id = await require_family_id(user, db)
    await _assert_child_access(db, child_id, family_id)
    query = (
        select(CareEvent)
        .where(CareEvent.child_id == child_id, CareEvent.family_id == family_id)
        .order_by(CareEvent.occurred_at.desc())
    )
    # Older builds cannot render meals or preserve their tags on edit.
    if not include_solids:
        query = query.where(CareEvent.type != "solids")
    # Clients that send `since` reconcile deletions over that window, so they
    # need every row in it. Older app builds send nothing and keep the cap.
    if since is None:
        query = query.limit(200)
    else:
        query = query.where(CareEvent.occurred_at >= since)
    rows = await db.execute(query)
    events = rows.scalars().all()
    # Clients before 1.1 count every feeding as completed. Expose live feeds
    # only to clients that understand the timer, including its paused state.
    if not include_live_nursing:
        return [event for event in events if not _nursing_in_progress(event)]
    return list(events)


@router.post("/import")
async def import_care_events(
    payload: CareImportBatch,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> dict[str, int]:
    """Append completed history without sending a notification for every row."""
    family_id = await require_family_id(user, db)
    child_id = payload.events[0].child_id
    await _assert_child_access(db, child_id, family_id)
    rows = []
    ids = set()
    for entry in payload.events:
        nursing = entry.details.get("nursing")
        if (
            entry.child_id != child_id
            or entry.id in ids
            or entry.details.get("sleep_in_progress")
            or (isinstance(nursing, dict) and nursing.get("in_progress"))
            or (entry.type == "note" and entry.details.get("activity") != "tummy_time")
        ):
            raise HTTPException(status_code=422, detail="Invalid care history")
        ids.add(entry.id)
        rows.append({
            **entry.model_dump(),
            "family_id": family_id,
            "created_by_user_id": user.id,
            "created_by_display_name": _author_display_name(user),
        })

    # A timeout can leave the phone unsure whether a batch was committed.
    # A retry cannot overwrite subsequent changes or claim another child's IDs.
    await db.execute(insert(CareEvent).values(rows).on_conflict_do_nothing(index_elements=["id"]))
    saved = await db.scalars(select(CareEvent.id).where(
        CareEvent.family_id == family_id, CareEvent.child_id == child_id, CareEvent.id.in_(ids)
    ))
    if set(saved.all()) != ids:
        await db.rollback()
        raise HTTPException(status_code=409, detail="Conflicting care history")
    await db.commit()
    return {"accepted": len(ids)}


@router.post("", response_model=CareEventResponse)
async def create_care_event(
    payload: CareEventCreate,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> CareEvent:
    family_id = await require_family_id(user, db)
    await _assert_child_access(db, payload.child_id, family_id)
    author_name = _author_display_name(user)
    event = CareEvent(
        id=payload.id or uuid.uuid4(),
        child_id=payload.child_id,
        family_id=family_id,
        type=payload.type,
        occurred_at=payload.occurred_at,
        details=payload.details,
        note=payload.note,
        client_updated_at=payload.client_updated_at,
        created_by_user_id=user.id,
        created_by_display_name=author_name,
    )
    db.add(event)
    await db.commit()
    await db.refresh(event)

    if event.type in _PARTNER_PUSH_TYPES and not _nursing_in_progress(event):
        await _notify_logged(db, event, user)

    return event


@router.patch("/{event_id}", response_model=CareEventResponse)
async def update_care_event(
    event_id: uuid.UUID,
    payload: CareEventUpdate,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> CareEvent:
    family_id = await require_family_id(user, db)
    event = await _get_event_for_family(db, event_id, family_id)
    # PATCH may omit the type or details. Validate the resulting event
    # before mutating the row, including when a meal comes from CSV.
    if (payload.type or event.type) == "solids":
        try:
            SolidDetails.model_validate(payload.details if payload.details is not None else event.details)
        except ValidationError as exc:
            raise HTTPException(status_code=422, detail="Invalid meal details") from exc
    was_nursing = _nursing_in_progress(event)

    if payload.type is not None:
        event.type = payload.type
    if payload.occurred_at is not None:
        event.occurred_at = payload.occurred_at
    if payload.details is not None:
        event.details = payload.details
    if payload.note is not None:
        event.note = payload.note
    if payload.client_updated_at is not None:
        event.client_updated_at = payload.client_updated_at

    await db.commit()
    await db.refresh(event)
    if was_nursing and event.type == "feeding" and not _nursing_in_progress(event):
        await _notify_logged(db, event, user)
    return event


@router.delete("/{event_id}", status_code=status.HTTP_204_NO_CONTENT)
async def delete_care_event(
    event_id: uuid.UUID,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> Response:
    family_id = await require_family_id(user, db)
    event = await _get_event_for_family(db, event_id, family_id)
    await db.delete(event)
    await db.commit()
    return Response(status_code=status.HTTP_204_NO_CONTENT)
