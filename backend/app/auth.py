import secrets
import uuid
from datetime import datetime, timedelta, timezone
from hashlib import sha256

import jwt
from fastapi import Depends, HTTPException
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from sqlalchemy import delete, select, update
from sqlalchemy.ext.asyncio import AsyncSession

from app.config import get_settings
from app.db import get_db
from app.models import Family, FamilyMembership, LoginSession, User

settings = get_settings()
bearer = HTTPBearer(auto_error=True)
SESSION_PREFIX = "session_"
_TOUCH_INTERVAL = timedelta(minutes=5)


def normalize_email(email: str) -> str:
    return email.strip().lower()


def generate_magic_code() -> str:
    return f"{secrets.randbelow(1_000_000):06d}"


def _token_hash(token: str) -> bytes:
    return sha256(token.encode("utf-8")).digest()


async def create_session(db: AsyncSession, user_id: uuid.UUID) -> str:
    now = datetime.now(timezone.utc)
    token = SESSION_PREFIX + secrets.token_urlsafe(32)
    await db.execute(delete(LoginSession).where(LoginSession.expires_at <= now))
    db.add(LoginSession(
        token_hash=_token_hash(token),
        user_id=user_id,
        expires_at=now + timedelta(days=settings.session_idle_days),
    ))
    await db.commit()
    return token


async def revoke_session(db: AsyncSession, token: str) -> None:
    if token.startswith(SESSION_PREFIX):
        await db.execute(delete(LoginSession).where(LoginSession.token_hash == _token_hash(token)))
        await db.commit()


async def _user_for_session(db: AsyncSession, token: str) -> User:
    now = datetime.now(timezone.utc)
    token_hash = _token_hash(token)
    row = (await db.execute(
        select(User, LoginSession.expires_at)
        .join(LoginSession, LoginSession.user_id == User.id)
        .where(LoginSession.token_hash == token_hash, LoginSession.expires_at > now)
    )).one_or_none()
    if row is None:
        raise HTTPException(status_code=401, detail="Invalid or expired session")

    user, expires_at = row
    next_expiry = now + timedelta(days=settings.session_idle_days)
    if expires_at <= next_expiry - _TOUCH_INTERVAL:
        # Concurrent requests may extend the same session. Keep the latest
        # expiration and never recreate a session deleted by sign-out.
        await db.execute(
            update(LoginSession)
            .where(LoginSession.token_hash == token_hash, LoginSession.expires_at == expires_at)
            .values(expires_at=next_expiry)
        )
        await db.commit()
    return user


async def get_or_create_user_with_family(db: AsyncSession, email: str) -> User:
    normalized = normalize_email(email)
    user = (await db.execute(select(User).where(User.email == normalized))).scalar_one_or_none()
    if user:
        return user

    user = User(email=normalized)
    family = Family(name="My family")
    db.add_all([user, family])
    await db.flush()
    db.add(FamilyMembership(user_id=user.id, family_id=family.id, role="owner"))
    await db.commit()
    await db.refresh(user)
    return user


async def get_current_user(
    creds: HTTPAuthorizationCredentials = Depends(bearer),
    db: AsyncSession = Depends(get_db),
) -> User:
    if creds.credentials.startswith(SESSION_PREFIX):
        return await _user_for_session(db, creds.credentials)

    # Accept JWTs issued before rolling sessions until their original expiry.
    try:
        payload = jwt.decode(
            creds.credentials, settings.jwt_secret, algorithms=[settings.jwt_algorithm],
            options={"require": ["sub", "iat", "exp"]},
        )
        user_id = uuid.UUID(payload["sub"])
    except (jwt.PyJWTError, KeyError, ValueError):
        raise HTTPException(status_code=401, detail="Invalid or expired token")

    user = (await db.execute(select(User).where(User.id == user_id))).scalar_one_or_none()
    if user is None:
        raise HTTPException(status_code=401, detail="User not found")
    return user


async def require_family_id(user: User, db: AsyncSession) -> uuid.UUID:
    membership = (
        await db.execute(select(FamilyMembership).where(FamilyMembership.user_id == user.id))
    ).scalar_one_or_none()
    if membership is None:
        raise HTTPException(status_code=403, detail="No family access")
    return membership.family_id
