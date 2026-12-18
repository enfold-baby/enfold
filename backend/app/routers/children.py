import uuid

from fastapi import APIRouter, Depends, HTTPException
from sqlalchemy import select
from sqlalchemy.dialects.postgresql import insert
from sqlalchemy.ext.asyncio import AsyncSession

from app.auth import get_current_user, require_family_id
from app.db import get_db
from app.models import Child, Family, User
from app.schemas import AdditionalChildCreate, ChildCreate, ChildResponse

router = APIRouter(prefix="/v1/children", tags=["children"])


@router.get("", response_model=list[ChildResponse])
async def list_children(
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
    include_siblings: bool = False,
) -> list[Child]:
    family_id = await require_family_id(user, db)
    query = select(Child).where(Child.family_id == family_id)
    # Older clients combine everything in this response into a single history.
    if not include_siblings:
        query = query.where(Child.is_additional.is_(False))
    rows = await db.execute(query.order_by(Child.is_additional, Child.created_at, Child.id))
    return list(rows.scalars().all())


@router.post("", response_model=ChildResponse)
async def create_child(
    payload: ChildCreate,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
    primary_only: bool = False,
) -> Child:
    family_id = await require_family_id(user, db)
    if primary_only:
        # Simultaneous first syncs from two caregivers share a single primary.
        await db.execute(select(Family.id).where(Family.id == family_id).with_for_update())
        primary = await db.scalar(select(Child).where(
            Child.family_id == family_id, Child.is_additional.is_(False)
        ).order_by(Child.created_at, Child.id).limit(1))
        if primary is not None:
            return primary
    child = Child(family_id=family_id, **payload.model_dump())
    db.add(child)
    await db.commit()
    await db.refresh(child)
    return child


@router.post("/additional", response_model=ChildResponse)
async def create_sibling(
    payload: AdditionalChildCreate,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> Child:
    family_id = await require_family_id(user, db)
    # Stable IDs make retries safe even if a response was lost after commit.
    await db.execute(insert(Child).values(
        family_id=family_id, is_additional=True, **payload.model_dump()
    ).on_conflict_do_nothing(index_elements=["id"]))
    child = await db.scalar(select(Child).where(
        Child.family_id == family_id, Child.id == payload.id, Child.is_additional.is_(True)
    ))
    if child is None:
        raise HTTPException(status_code=409, detail="Conflicting profile")
    await db.commit()
    await db.refresh(child)
    return child


@router.patch("/{child_id}", response_model=ChildResponse)
async def update_child(
    child_id: uuid.UUID,
    payload: ChildCreate,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> Child:
    family_id = await require_family_id(user, db)
    child = await db.scalar(select(Child).where(Child.family_id == family_id, Child.id == child_id))
    if child is None:
        raise HTTPException(status_code=404, detail="Child not found")
    child.name = payload.name
    child.birth_date = payload.birth_date
    child.is_preemie = payload.is_preemie
    await db.commit()
    await db.refresh(child)
    return child
