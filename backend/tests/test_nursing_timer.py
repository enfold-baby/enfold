"""Partner notifications follow a completed feed, including timers saved offline."""

import uuid
from datetime import datetime, timezone
from unittest.mock import AsyncMock, MagicMock, patch

import pytest
from sqlalchemy.ext.asyncio import AsyncSession

from app.models import CareEvent, User
from app.routers import care_events
from app.schemas import CareEventCreate, CareEventUpdate


@pytest.mark.asyncio
@pytest.mark.parametrize("finish", [True, False])
async def test_live_feed_notifies_only_on_finish(finish: bool) -> None:
    user = User(id=uuid.uuid4(), display_name="Ana")
    db = AsyncMock(spec=AsyncSession)
    payload = CareEventCreate(
        child_id=uuid.uuid4(),
        type="feeding",
        occurred_at=datetime.now(timezone.utc),
        details={"nursing": {"in_progress": True, "side": "left", "since_ms": 100}},
    )
    with (
        patch.object(care_events, "require_family_id", return_value=uuid.uuid4()),
        patch.object(care_events, "_assert_child_access"),
        patch.object(care_events, "notify_family_partners") as notify,
    ):
        event = await care_events.create_care_event(payload, user, db)
        with patch.object(care_events, "_get_event_for_family", return_value=event):
            pause = CareEventUpdate(details={"nursing": {"in_progress": True, "side": "right"}})
            await care_events.update_care_event(event.id, pause, user, db)
            notify.assert_not_awaited()
            if finish:
                done = CareEventUpdate(details={"nursing": {"in_progress": False, "side": "right"}})
                await care_events.update_care_event(event.id, done, user, db)
                await care_events.update_care_event(event.id, done, user, db)
                notify.assert_awaited_once()
                assert notify.await_args.kwargs["actor_user_id"] == user.id
            else:
                await care_events.delete_care_event(event.id, user, db)
                notify.assert_not_awaited()


@pytest.mark.asyncio
@pytest.mark.parametrize("details", [{"feed_mode": "formula"}, {"nursing": {"in_progress": False}}])
async def test_already_completed_feed_notifies_on_creation(details: dict) -> None:
    payload = CareEventCreate(
        child_id=uuid.uuid4(),
        type="feeding",
        occurred_at=datetime.now(timezone.utc),
        details=details,
    )
    with (
        patch.object(care_events, "require_family_id", return_value=uuid.uuid4()),
        patch.object(care_events, "_assert_child_access"),
        patch.object(care_events, "notify_family_partners") as notify,
    ):
        await care_events.create_care_event(
            payload, User(id=uuid.uuid4(), display_name="Ana"), AsyncMock(spec=AsyncSession)
        )
        notify.assert_awaited_once()


@pytest.mark.asyncio
async def test_live_feeds_only_reach_timer_aware_clients() -> None:
    db = AsyncMock(spec=AsyncSession)
    user = User(id=uuid.uuid4(), display_name="Ana")
    child = uuid.uuid4()
    completed = [
        CareEvent(type="feeding", details={"feed_mode": "formula"}),
        CareEvent(type="feeding", details={"nursing": {"in_progress": False}}),
        CareEvent(type="sleep", details={"sleep_in_progress": True}),
    ]
    live = [
        CareEvent(type="feeding", details={"nursing": {"in_progress": True, "paused": paused}})
        for paused in (False, True)
    ]
    db.execute.return_value = MagicMock()
    db.execute.return_value.scalars.return_value.all.return_value = completed + live
    with (
        patch.object(care_events, "require_family_id", return_value=uuid.uuid4()),
        patch.object(care_events, "_assert_child_access"),
    ):
        assert await care_events.list_care_events(child, user=user, db=db) == completed
        assert await care_events.list_care_events(
            child, include_live_nursing=True, user=user, db=db
        ) == completed + live
