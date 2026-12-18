"""CSV imports are bounded, family-scoped and silent, including retries."""

import uuid
from datetime import datetime, timezone
from unittest.mock import AsyncMock, MagicMock, patch

import pytest
from fastapi import HTTPException
from pydantic import ValidationError
from sqlalchemy.dialects import postgresql
from sqlalchemy.ext.asyncio import AsyncSession

from app.models import User
from app.routers import care_events
from app.schemas import CareImportBatch, ImportedCareEvent


def event(**values):
    return ImportedCareEvent(**{
        "id": uuid.uuid4(),
        "child_id": uuid.uuid4(),
        "type": "feeding",
        "occurred_at": datetime.now(timezone.utc),
        **values,
    })


@pytest.mark.asyncio
async def test_import_scoped_idempotent_and_silent():
    db = AsyncMock(spec=AsyncSession)
    user = User(id=uuid.uuid4(), display_name="Ana")
    family = uuid.uuid4()
    one = event()
    two = event(child_id=one.child_id, type="diaper")
    payload = CareImportBatch(events=[one, two])
    db.scalars.return_value = MagicMock()
    db.scalars.return_value.all.return_value = [one.id, two.id]
    with (
        patch.object(care_events, "require_family_id", return_value=family),
        patch.object(care_events, "_assert_child_access") as access,
        patch.object(care_events, "notify_family_partners") as notify,
    ):
        for _ in range(2):
            assert await care_events.import_care_events(payload, user, db) == {"accepted": 2}
            access.assert_awaited_with(db, one.child_id, family)
        statement = db.execute.await_args.args[0].compile(dialect=postgresql.dialect())
        assert "ON CONFLICT (id) DO NOTHING" in str(statement)
        assert statement.params["family_id_m0"] == family
        assert statement.params["created_by_user_id_m1"] == user.id
        db.scalars.return_value.all.return_value = [one.id]
        with pytest.raises(HTTPException) as exc:
            await care_events.import_care_events(payload, user, db)
        assert exc.value.status_code == 409
        db.rollback.assert_awaited_once()
        notify.assert_not_awaited()


@pytest.mark.asyncio
async def test_rejects_live_and_mixed_child_batches_before_writing():
    db = AsyncMock(spec=AsyncSession)
    one = event()
    with (
        patch.object(care_events, "require_family_id", return_value=uuid.uuid4()),
        patch.object(care_events, "_assert_child_access"),
    ):
        for rows in [
            [one, event()], [one, one],
            [event(details={"nursing": {"in_progress": True}})],
            [event(type="sleep", details={"sleep_in_progress": True})],
            [event(type="note")],
        ]:
            with pytest.raises(HTTPException) as exc:
                await care_events.import_care_events(CareImportBatch(events=rows), User(display_name="Ana"), db)
            assert exc.value.status_code == 422
        db.execute.assert_not_awaited()
        db.commit.assert_not_awaited()


def test_import_batch_limits():
    for rows in [[], [event()] * 51]:
        with pytest.raises(ValidationError):
            CareImportBatch(events=rows)
