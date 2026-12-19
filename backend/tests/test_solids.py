"""Meals share the care stream without changing milk feeds or older clients."""

import uuid
from datetime import datetime, timezone
from unittest.mock import AsyncMock, MagicMock, patch

import pytest
from fastapi import HTTPException
from pydantic import ValidationError
from sqlalchemy.dialects import postgresql
from sqlalchemy.ext.asyncio import AsyncSession

from app.models import CareEvent, User
from app.routers import care_events
from app.schemas import CareEventCreate, CareEventUpdate, CareImportBatch


def entry(meal):
    return dict(
        id=uuid.uuid4(), child_id=uuid.uuid4(), type="solids",
        occurred_at=datetime.now(timezone.utc), details={"meal": meal},
    )


def test_create_and_import_meals():
    meal = dict(food="Clătite", allergens=["cereals", "milk", "egg"], observation="possibleReaction")
    row = entry(meal)
    assert CareEventCreate(**row).details["meal"] == meal
    assert CareImportBatch(events=[row]).events[0].details["meal"] == meal
    assert CareEventCreate(**entry({"food": "Pear"})).type == "solids"


@pytest.mark.parametrize("meal", [
    {}, {"food": "  "}, {"food": "x" * 121}, {"food": "Pear", "allergens": ["pear"]},
    {"food": "Pancakes", "allergens": ["egg", "egg"]}, {"food": "Pear", "observation": "safe"},
])
def test_bad_meals_cannot_enter_history(meal):
    with pytest.raises(ValidationError):
        CareEventCreate(**entry(meal))
    with pytest.raises(ValidationError):
        CareImportBatch(events=[entry(meal)])


@pytest.mark.asyncio
async def test_partial_edits_validate_the_stored_type():
    db = AsyncMock(spec=AsyncSession)
    event = CareEvent(**entry({"food": "Pear"}))
    with (
        patch.object(care_events, "require_family_id", return_value=uuid.uuid4()),
        patch.object(care_events, "_get_event_for_family", return_value=event),
        patch.object(care_events, "_notify_logged") as notify,
    ):
        with pytest.raises(HTTPException) as exc:
            await care_events.update_care_event(event.id, CareEventUpdate(details={}), User(), db)
        assert exc.value.status_code == 422
        db.commit.assert_not_awaited()
        details = {"meal": {"food": "Pară", "observation": "noneNoticed"}}
        await care_events.update_care_event(event.id, CareEventUpdate(details=details), User(), db)
        assert event.details == details
        notify.assert_not_called()


@pytest.mark.asyncio
async def test_only_capable_clients_receive_solids():
    db = AsyncMock(spec=AsyncSession)
    db.execute.return_value = MagicMock()
    with (
        patch.object(care_events, "require_family_id", return_value=uuid.uuid4()),
        patch.object(care_events, "_assert_child_access"),
    ):
        for enabled in (False, True):
            await care_events.list_care_events(uuid.uuid4(), user=User(), db=db, include_solids=enabled)
            sql = db.execute.call_args.args[0].compile(dialect=postgresql.dialect())
            assert ("solids" in sql.params.values()) == (not enabled)
            assert "care_events.child_id =" in str(sql)
            assert "care_events.family_id =" in str(sql)
