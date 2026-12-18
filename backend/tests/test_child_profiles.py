"""Family-scoped profile creation, replay and old-client compatibility."""

import uuid
from unittest.mock import AsyncMock, MagicMock, patch

import pytest
from fastapi import HTTPException
from pydantic import ValidationError
from sqlalchemy.dialects import postgresql
from sqlalchemy.ext.asyncio import AsyncSession

from app.models import Child, User
from app.routers import children
from app.schemas import AdditionalChildCreate, ChildCreate


@pytest.mark.asyncio
async def test_old_clients_do_not_merge_new_siblings():
    db = AsyncMock(spec=AsyncSession)
    db.execute.return_value = MagicMock()
    family = uuid.uuid4()
    with patch.object(children, "require_family_id", return_value=family):
        for multi in (False, True):
            await children.list_children(user=User(), db=db, include_siblings=multi)
            query = db.execute.await_args.args[0].compile(dialect=postgresql.dialect())
            assert family in query.params.values()
            assert ("is_additional IS false" in str(query)) == (not multi)


@pytest.mark.asyncio
async def test_create_sibling_replay_preserves_edits_and_rejects_unrelated_id():
    db = AsyncMock(spec=AsyncSession)
    family = uuid.uuid4()
    payload = AdditionalChildCreate(id=uuid.uuid4(), name="Ana", is_preemie=True)
    db.scalar.return_value = Child(id=payload.id, family_id=family, name="Edited")
    with patch.object(children, "require_family_id", return_value=family):
        result = await children.create_sibling(payload, User(), db)
        assert result.name == "Edited"
        statement = db.execute.await_args.args[0].compile(dialect=postgresql.dialect())
        assert "ON CONFLICT (id) DO NOTHING" in str(statement)
        assert statement.params["family_id"] == family
        assert statement.params["is_additional"] is True
        assert statement.params["is_preemie"] is True
        db.scalar.return_value = None
        with pytest.raises(HTTPException) as exc:
            await children.create_sibling(payload, User(), db)
        assert exc.value.status_code == 409


@pytest.mark.asyncio
async def test_primary_reuse_and_family_scoped_edits():
    db = AsyncMock(spec=AsyncSession)
    family = uuid.uuid4()
    profile = Child(id=uuid.uuid4(), name="Mia", family_id=family)
    db.scalar.return_value = profile
    payload = ChildCreate(name="Ana", is_preemie=True)
    with patch.object(children, "require_family_id", return_value=family):
        assert await children.create_child(payload, User(), db, primary_only=True) is profile
        db.add.assert_not_called()
        assert profile.name == "Mia"
        changed = await children.update_child(profile.id, payload, User(), db)
        assert changed.name == "Ana" and changed.is_preemie
        query = db.scalar.await_args.args[0].compile(dialect=postgresql.dialect())
        assert family in query.params.values() and profile.id in query.params.values()
        db.scalar.return_value = None
        with pytest.raises(HTTPException) as exc:
            await children.update_child(profile.id, payload, User(), db)
        assert exc.value.status_code == 404
    with pytest.raises(ValidationError):
        ChildCreate(name="  ")
