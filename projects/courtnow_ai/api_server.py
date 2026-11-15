
from __future__ import annotations

import hashlib
import hmac
import json
import logging
import os
import secrets
import time
import asyncio
from contextlib import asynccontextmanager
from datetime import datetime, timedelta, timezone
from typing import Any

from dotenv import load_dotenv
from fastapi import Depends, FastAPI, Header, HTTPException, Query, WebSocket, WebSocketDisconnect
from fastapi.middleware.cors import CORSMiddleware
from pydantic import BaseModel, Field
from sqlalchemy import DateTime, ForeignKey, String, create_engine, delete, select
from sqlalchemy.dialects.postgresql import JSONB
from sqlalchemy.orm import DeclarativeBase, Mapped, Session, mapped_column, relationship, sessionmaker

load_dotenv()

DATABASE_URL = os.getenv("DATABASE_URL", "")
ADMIN_PASSWORD = os.getenv("ADMIN_PASSWORD", "")
TOKEN_SECRET = os.getenv("TOKEN_SECRET", "")
INTERNAL_API_KEY = os.getenv("INTERNAL_API_KEY", "")
TOKEN_TTL_SECONDS = 8 * 60 * 60
DEMO_MODE = os.getenv("COURTNOW_DEMO_MODE", "0").strip().lower() in {"1", "true", "yes", "on"}

if not DATABASE_URL or not ADMIN_PASSWORD or not TOKEN_SECRET:
    raise RuntimeError("DATABASE_URL, ADMIN_PASSWORD and TOKEN_SECRET must be set")


class Base(DeclarativeBase):
    pass


class Gym(Base):
    __tablename__ = "gyms"
    id: Mapped[str] = mapped_column(String, primary_key=True, default=lambda: secrets.token_hex(10))
    data: Mapped[dict[str, Any]] = mapped_column(JSONB, default=dict)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=lambda: datetime.now(timezone.utc))
    updated_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=lambda: datetime.now(timezone.utc))
    queue_items: Mapped[list["QueueItem"]] = relationship(cascade="all, delete-orphan")


class QueueItem(Base):
    __tablename__ = "queue_items"
    id: Mapped[str] = mapped_column(String, primary_key=True, default=lambda: secrets.token_hex(10))
    gym_id: Mapped[str] = mapped_column(ForeignKey("gyms.id", ondelete="CASCADE"), index=True)
    data: Mapped[dict[str, Any]] = mapped_column(JSONB, default=dict)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=lambda: datetime.now(timezone.utc))
    updated_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=lambda: datetime.now(timezone.utc))


engine = create_engine(DATABASE_URL, pool_pre_ping=True)
SessionLocal = sessionmaker(engine, expire_on_commit=False)


class Payload(BaseModel):
    data: dict[str, Any] = Field(default_factory=dict)


class LoginPayload(BaseModel):
    password: str


class ReservationPayload(BaseModel):
    courtIndex: int
    ticketNumber: str = Field(min_length=1, max_length=32)


class RealtimeHub:
    def __init__(self) -> None:
        self.clients: set[WebSocket] = set()

    async def connect(self, socket: WebSocket) -> None:
        await socket.accept()
        self.clients.add(socket)

    def disconnect(self, socket: WebSocket) -> None:
        self.clients.discard(socket)

    async def notify(self, topic: str) -> None:
        message = json.dumps({"type": "changed", "topic": topic, "at": time.time()})
        dead: list[WebSocket] = []
        for socket in tuple(self.clients):
            try:
                await socket.send_text(message)
            except Exception:
                dead.append(socket)
        for socket in dead:
            self.disconnect(socket)


hub = RealtimeHub()
logger = logging.getLogger(__name__)


CALL_TIMEOUT_SECONDS = 5 * 60
OBSERVATION_TTL_SECONDS = 6.0


def _observation_unknown(value: Any) -> bool:
    if not isinstance(value, dict) or value.get("status") != "active":
        return True
    seen = value.get("lastSeen")
    return (not isinstance(seen, (int, float))
            or not 0 <= time.time() - seen <= OBSERVATION_TTL_SECONDS)


def _court_enabled(court_index: int) -> bool:
    return not DEMO_MODE or court_index == 0


def _require_demo_court(court_index: Any, *, allow_any: bool = False) -> None:
    if DEMO_MODE and (type(court_index) is not int
                      or court_index not in ((0, -1) if allow_any else (0,))):
        raise HTTPException(status_code=403, detail="Demo mode only allows court 1")


def _reservation_indices(statuses: list) -> range:
    return range(min(1, len(statuses)) if DEMO_MODE else len(statuses))


def _same_json(left: Any, right: Any) -> bool:
    # Python considers True == 1; hidden JSON values must keep their types too.
    return json.dumps(left, sort_keys=True) == json.dumps(right, sort_keys=True)


def _roi_entries(raw: Any) -> dict:
    if raw is None or raw == "":
        return {}
    if isinstance(raw, str):
        try:
            raw = json.loads(raw)
        except json.JSONDecodeError:
            raise HTTPException(status_code=422, detail="Invalid ROI document")
    if isinstance(raw, list):
        return {str(i): {"normalized": False, "points": points}
                for i, points in enumerate(raw) if points}
    if isinstance(raw, dict) and isinstance(raw.get("courts"), dict):
        return raw["courts"]
    raise HTTPException(status_code=422, detail="Invalid ROI document")


def _guard_demo_gym_patch(current: dict, patch: dict) -> None:
    if not DEMO_MODE:
        return
    for key in ("courtCount", "courtPositions", "courtOrientations", "demoMode"):
        if key in patch and _apply_value(current.get(key), patch[key]) != current.get(key):
            raise HTTPException(status_code=403, detail="Court configuration is read-only in demo mode")
    if "courtStatus" in patch:
        old = current.get("courtStatus", [])
        new = _apply_value(old, patch["courtStatus"])
        if (not isinstance(new, list) or len(new) != len(old)
                or not _same_json(new[1:], old[1:])):
            raise HTTPException(status_code=403, detail="Hidden court states must be preserved")
    for key in ("courtStatusByCourt", "courtObservation"):
        if key in patch:
            if not isinstance(patch[key], dict):
                raise HTTPException(status_code=422, detail="Invalid court patch")
            if any(index != "0" for index in patch[key]):
                raise HTTPException(status_code=403, detail="Hidden courts are read-only")
    if "courtTickets" in patch:
        old = current.get("courtTickets") or {}
        new = _apply_value(old, patch["courtTickets"])
        if not isinstance(new, dict) or not _same_json(
                {k: v for k, v in old.items() if k != "0"},
                {k: v for k, v in new.items() if k != "0"}):
            raise HTTPException(status_code=403, detail="Hidden court tickets must be preserved")
    if "courtROI" in patch:
        old = _roi_entries(current.get("courtROI"))
        new = _roi_entries(patch["courtROI"])
        if not _same_json({k: v for k, v in old.items() if k != "0"},
                          {k: v for k, v in new.items() if k != "0"}):
            raise HTTPException(status_code=403, detail="Hidden court ROIs must be preserved")


def _court_unknown(data: dict[str, Any], court_index: int) -> bool:
    observations = data.get("courtObservation") or {}
    if DEMO_MODE and court_index == 0:
        return _observation_unknown(observations.get("0"))
    return (isinstance(observations, dict)
            and isinstance(observations.get(str(court_index)), dict)
            and _observation_unknown(observations[str(court_index)]))


def _next_queue_number(session: Session, gym_id: str) -> int:
    rows = session.scalars(select(QueueItem).where(QueueItem.gym_id == gym_id)).all()
    return max((row.data.get("number", 0) for row in rows
                if isinstance(row.data.get("number"), int)), default=0) + 1


def _dispatch_next(session: Session, gym: Gym, court_index: int) -> bool:
    if not _court_enabled(court_index):
        return False
    statuses = list(gym.data.get("courtStatus", []))
    if court_index < 0 or court_index >= len(statuses) or statuses[court_index] == 2:
        return False
    queue_rows = list(session.scalars(
        select(QueueItem)
        .where(QueueItem.gym_id == gym.id)
        .with_for_update()
    ).all())
    called = [row for row in queue_rows
              if row.data.get("status") == "called"
              and row.data.get("courtIndex") == court_index]
    if called:
        item = min(called, key=lambda row: row.data.get("number", 0))
    else:
        waiting = [row for row in queue_rows
                   if row.data.get("status") == "waiting"
                   and row.data.get("courtIndex") in (court_index, -1)]
        if not waiting:
            return False
        item = min(waiting, key=lambda row: (row.data.get("number", 0), row.created_at))
        item.data = _merge(item.data, {
            "status": "called",
            "courtIndex": court_index,
            "calledAt": datetime.now(timezone.utc).isoformat(),
        })

    statuses[court_index] = 1
    tickets = dict(gym.data.get("courtTickets", {}))
    tickets[str(court_index)] = item.data.get("ticketNumber", "")
    gym.data = _merge(gym.data, {"courtStatus": statuses, "courtTickets": tickets})
    return True


def _mark_called_playing(session: Session, gym_id: str, court_index: int) -> bool:
    if not _court_enabled(court_index):
        return False
    changed = False
    rows = session.scalars(
        select(QueueItem)
        .where(QueueItem.gym_id == gym_id)
        .with_for_update()
    ).all()
    for item in rows:
        if item.data.get("courtIndex") == court_index and item.data.get("status") == "called":
            item.data = _merge(item.data, {"status": "playing"})
            changed = True
    return changed


def _called_at(item: QueueItem) -> datetime:
    value = item.data.get("calledAt")
    if isinstance(value, str):
        try:
            parsed = datetime.fromisoformat(value.replace("Z", "+00:00"))
            return parsed if parsed.tzinfo else parsed.replace(tzinfo=timezone.utc)
        except ValueError:
            pass
    return item.created_at


async def _expire_calls_worker() -> None:
    while True:
        await asyncio.sleep(5)
        try:
            changed_gyms: set[str] = set()
            with SessionLocal.begin() as session:
                gyms = list(session.scalars(select(Gym).with_for_update()).all())
                now = datetime.now(timezone.utc)
                for gym in gyms:
                    statuses = list(gym.data.get("courtStatus", []))
                    tickets = dict(gym.data.get("courtTickets", {}))
                    expired: set[int] = set()
                    items = session.scalars(
                        select(QueueItem)
                        .where(QueueItem.gym_id == gym.id)
                        .with_for_update()
                    ).all()
                    for item in items:
                        if item.data.get("status") != "called":
                            continue
                        court_index = item.data.get("courtIndex", -1)
                        if not _court_enabled(court_index):
                            continue
                        if now - _called_at(item) < timedelta(seconds=CALL_TIMEOUT_SECONDS):
                            continue
                        item.data = _merge(item.data, {"status": "skipped"})
                        if (isinstance(court_index, int) and 0 <= court_index < len(statuses)
                                and statuses[court_index] == 1):
                            statuses[court_index] = 0
                            tickets.pop(str(court_index), None)
                            expired.add(court_index)
                        changed_gyms.add(gym.id)

                    if expired:
                        gym.data = _merge(gym.data, {"courtStatus": statuses, "courtTickets": tickets})
                        for court_index in sorted(expired):
                            _dispatch_next(session, gym, court_index)

            for gym_id in changed_gyms:
                await hub.notify(f"gyms/{gym_id}")
                await hub.notify(f"gyms/{gym_id}/queue")
        except Exception:
            logger.exception("Queue call timeout worker failed; it will retry.")


def _sign(expiry: int) -> str:
    raw = str(expiry)
    signature = hmac.new(TOKEN_SECRET.encode(), raw.encode(), hashlib.sha256).hexdigest()
    return f"{raw}.{signature}"


def _valid_token(token: str) -> bool:
    try:
        raw_expiry, signature = token.split(".", 1)
        expected = hmac.new(TOKEN_SECRET.encode(), raw_expiry.encode(), hashlib.sha256).hexdigest()
        return hmac.compare_digest(signature, expected) and int(raw_expiry) > int(time.time())
    except (ValueError, TypeError):
        return False


def require_admin(authorization: str | None = Header(default=None)) -> None:
    token = authorization.removeprefix("Bearer ") if authorization else ""
    if not _valid_token(token):
        raise HTTPException(status_code=401, detail="Admin authorization required")


def allow_internal_or_admin(
    authorization: str | None = Header(default=None), x_internal_key: str | None = Header(default=None)
) -> None:
    if INTERNAL_API_KEY and hmac.compare_digest(x_internal_key or "", INTERNAL_API_KEY):
        return
    require_admin(authorization)


def _apply_value(old: Any, value: Any) -> Any:
    if not isinstance(value, dict) or "__op" not in value:
        return value
    operation = value["__op"]
    if operation == "server_timestamp":
        return datetime.now(timezone.utc).isoformat()
    current = list(old) if isinstance(old, list) else []
    values = value.get("values", [])
    if operation == "array_union":
        return current + [item for item in values if item not in current]
    if operation == "array_remove":
        return [item for item in current if item not in values]
    return value


def _merge(current: dict[str, Any], patch: dict[str, Any]) -> dict[str, Any]:
    merged = dict(current)
    for key, value in patch.items():
        merged[key] = _apply_value(merged.get(key), value)
    return merged


def _document(row: Gym | QueueItem) -> dict[str, Any]:
    data = dict(row.data)
    if isinstance(row, Gym):
        data["demoMode"] = DEMO_MODE  # Response metadata only; never persist it.
        observations = dict(data.get("courtObservation") or {})
        for index, value in observations.items():
            if _observation_unknown(value):
                observations[index] = {**value, "status": "unknown",
                                       "reason": value.get("reason") or "analysis_stale",
                                       "personCount": None, "insidePersonCount": None,
                                       "totalPersonCount": (value.get("totalPersonCount")
                                           if isinstance(value.get("lastSeen"), (int, float))
                                           and 0 <= time.time() - value["lastSeen"] <= OBSERVATION_TTL_SECONDS
                                           else None), "occupancy": None}
        data["courtObservation"] = observations
    return {"id": row.id, "data": data}


@asynccontextmanager
async def lifespan(_: FastAPI):
    if not DEMO_MODE:
        Base.metadata.create_all(engine)
    with SessionLocal.begin() as session:
        if not DEMO_MODE and session.get(Gym, "CYzgOAjqJcaKUqq8Z9Uq") is None:
            session.add(
                Gym(
                    id="CYzgOAjqJcaKUqq8Z9Uq",
                    data={
                        "name": "CourtNow",
                        "courtCount": 6,
                        "courtStatus": [0, 0, 0, 0, 0, 0],
                        "courtTickets": {},
                        "courtColor": "green",
                    },
                )
            )
        for gym in session.scalars(select(Gym).with_for_update()).all():
            statuses = list(gym.data.get("courtStatus", []))
            for court_index, court_status in enumerate(statuses):
                if court_status in (0, 1):
                    _dispatch_next(session, gym, court_index)
    timeout_task = asyncio.create_task(_expire_calls_worker())
    try:
        yield
    finally:
        timeout_task.cancel()
        try:
            await timeout_task
        except asyncio.CancelledError:
            pass
        engine.dispose()


app = FastAPI(title="CourtNow Local API", version="1.0.0", lifespan=lifespan)
app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=False,
    allow_methods=["*"],
    allow_headers=["*"],
)


@app.get("/health")
def health() -> dict[str, Any]:
    with SessionLocal() as session:
        session.execute(select(Gym.id).limit(1))
    return {"status": "ok", "database": "postgresql", "demoMode": DEMO_MODE}


@app.post("/api/admin/login")
def admin_login(payload: LoginPayload) -> dict[str, Any]:
    if not hmac.compare_digest(payload.password, ADMIN_PASSWORD):
        raise HTTPException(status_code=401, detail="Invalid password")
    expiry = int(time.time()) + TOKEN_TTL_SECONDS
    return {"token": _sign(expiry), "expiresAt": expiry}


@app.get("/api/gyms")
def list_gyms() -> list[dict[str, Any]]:
    with SessionLocal() as session:
        return [_document(row) for row in session.scalars(select(Gym).order_by(Gym.created_at)).all()]


@app.post("/api/gyms", dependencies=[Depends(require_admin)])
async def create_gym(payload: Payload) -> dict[str, Any]:
    with SessionLocal() as session:
        row = Gym(data=_merge({}, payload.data))
        session.add(row)
        session.commit()
    await hub.notify("gyms")
    return _document(row)


@app.get("/api/gyms/{gym_id}")
def get_gym(gym_id: str) -> dict[str, Any]:
    with SessionLocal() as session:
        row = session.get(Gym, gym_id)
        if row is None:
            raise HTTPException(status_code=404, detail="Gym not found")
        return _document(row)


@app.patch("/api/gyms/{gym_id}")
async def update_gym(
    gym_id: str,
    payload: Payload,
    authorization: str | None = Header(default=None),
    x_internal_key: str | None = Header(default=None),
) -> dict[str, Any]:
    is_privileged = (
        (INTERNAL_API_KEY and hmac.compare_digest(x_internal_key or "", INTERNAL_API_KEY))
        or _valid_token((authorization or "").removeprefix("Bearer "))
    )
    if not is_privileged:
        raise HTTPException(status_code=401, detail="Admin authorization required")
    queue_changed = False
    with SessionLocal.begin() as session:
        row = session.scalar(select(Gym).where(Gym.id == gym_id).with_for_update())
        if row is None:
            raise HTTPException(status_code=404, detail="Gym not found")
        previous_status = list(row.data.get("courtStatus", []))
        previous_observations = row.data.get("courtObservation") or {}
        patch = dict(payload.data)
        _guard_demo_gym_patch(row.data, patch)
        if "courtObservation" in patch:
            incoming = patch["courtObservation"]
            if not isinstance(incoming, dict):
                raise HTTPException(status_code=422, detail="Invalid court observation")
            for value in incoming.values():
                if not isinstance(value, dict) or value.get("status") not in ("active", "unknown"):
                    raise HTTPException(status_code=422, detail="Invalid court observation")
                value["lastSeen"] = time.time()
            patch["courtObservation"] = {
                **(row.data.get("courtObservation") or {}), **incoming,
            }
        if "courtStatusByCourt" in patch:
            if not (INTERNAL_API_KEY and hmac.compare_digest(x_internal_key or "", INTERNAL_API_KEY)):
                raise HTTPException(status_code=401, detail="Internal authorization required")
            changes = patch.pop("courtStatusByCourt")
            if not isinstance(changes, dict) or len(changes) != 1:
                raise HTTPException(status_code=422, detail="One court status change is required")
            index_text, status_value = next(iter(changes.items()))
            try:
                index = int(index_text)
            except (TypeError, ValueError):
                raise HTTPException(status_code=422, detail="Invalid court index")
            if not 0 <= index < len(previous_status) or status_value not in (0, 2):
                raise HTTPException(status_code=422, detail="Invalid court status change")
            next_status = list(previous_status)
            # Empty AI observations must preserve an existing called reservation.
            next_status[index] = (previous_status[index]
                                  if status_value == 0 and previous_status[index] != 2
                                  else status_value)
            patch["courtStatus"] = next_status
        row.data = _merge(row.data, patch)
        row.updated_at = datetime.now(timezone.utc)
        if "courtStatus" in patch:
            next_status = list(row.data.get("courtStatus", previous_status))
            for index, status_value in enumerate(next_status):
                previous = previous_status[index] if index < len(previous_status) else 0
                if status_value == 2 and previous != 2:
                    queue_changed |= _mark_called_playing(session, gym_id, index)
                elif status_value == 1 and previous == 0:
                    if not _dispatch_next(session, row, index):
                        corrected_status = list(row.data.get("courtStatus", next_status))
                        corrected_status[index] = 0
                        tickets = dict(row.data.get("courtTickets", {}))
                        tickets.pop(str(index), None)
                        row.data = _merge(row.data, {
                            "courtStatus": corrected_status,
                            "courtTickets": tickets,
                        })
                elif status_value == 0 and previous == 2:
                    queue_changed |= _dispatch_next(session, row, index)
        if "courtObservation" in patch:
            for index_text, value in payload.data["courtObservation"].items():
                try:
                    index = int(index_text)
                except (TypeError, ValueError):
                    continue
                old_value = previous_observations.get(index_text) or {}
                if (isinstance(value, dict) and value.get("status") == "active"
                        and _observation_unknown(old_value)
                        and 0 <= index < len(row.data.get("courtStatus", []))
                        and row.data["courtStatus"][index] == 0):
                    queue_changed |= _dispatch_next(session, row, index)
    await hub.notify(f"gyms/{gym_id}")
    if queue_changed:
        await hub.notify(f"gyms/{gym_id}/queue")
    return _document(row)


@app.delete("/api/gyms/{gym_id}", dependencies=[Depends(require_admin)])
async def remove_gym(gym_id: str) -> dict[str, bool]:
    if DEMO_MODE:
        raise HTTPException(status_code=403, detail="Gym deletion is disabled in demo mode")
    with SessionLocal() as session:
        row = session.get(Gym, gym_id)
        if row is not None:
            session.delete(row)
            session.commit()
    await hub.notify("gyms")
    return {"deleted": True}


@app.post("/api/gyms/{gym_id}/reservations")
async def reserve_court(gym_id: str, payload: ReservationPayload) -> dict[str, Any]:
    """Reserve from stored court status under the gym row lock, independent of AI availability."""
    _require_demo_court(payload.courtIndex, allow_any=True)
    ticket = payload.ticketNumber.strip()
    if not ticket:
        raise HTTPException(status_code=422, detail="Invalid ticket number")
    with SessionLocal.begin() as session:
        gym = session.scalar(select(Gym).where(Gym.id == gym_id).with_for_update())
        if gym is None:
            raise HTTPException(status_code=404, detail="Gym not found")
        statuses = list(gym.data.get("courtStatus", []))
        pending_rows = session.scalars(select(QueueItem).where(QueueItem.gym_id == gym_id)).all()
        def has_prior(index: int) -> bool:
            return any(row.data.get("status") in ("waiting", "called")
                       and row.data.get("courtIndex") in (index, -1)
                       for row in pending_rows)
        court_index = payload.courtIndex
        if court_index == -1:
            court_index = next((i for i in _reservation_indices(statuses)
                                if statuses[i] == 0
                                and not has_prior(i)), -1)
            if court_index == -1:
                number = _next_queue_number(session, gym_id)
                item = QueueItem(gym_id=gym_id, data={
                    "number": number, "courtIndex": -1,
                    "ticketNumber": ticket, "status": "waiting",
                    "timestamp": datetime.now(timezone.utc).isoformat(),
                })
                session.add(item)
                # No court is allocated until an available court has no prior queue.
                available = False
        if court_index != -1 and not 0 <= court_index < len(statuses):
            raise HTTPException(status_code=422, detail="Invalid court index")
        if court_index != -1 and statuses[court_index] not in (0, 1, 2):
            raise HTTPException(status_code=409, detail="Court status is unavailable")
        if court_index != -1:
            number = _next_queue_number(session, gym_id)
            available = statuses[court_index] == 0 and not has_prior(court_index)
            item = QueueItem(gym_id=gym_id, data={
                "number": number, "courtIndex": court_index,
                "ticketNumber": ticket,
                "status": "called" if available else "waiting",
                "timestamp": datetime.now(timezone.utc).isoformat(),
                **({"calledAt": datetime.now(timezone.utc).isoformat()} if available else {}),
            })
            session.add(item)
        if available:
            statuses[court_index] = 1
            tickets = dict(gym.data.get("courtTickets", {}))
            tickets[str(court_index)] = ticket
            gym.data = _merge(gym.data, {"courtStatus": statuses, "courtTickets": tickets})
            gym.updated_at = datetime.now(timezone.utc)
    await hub.notify(f"gyms/{gym_id}/queue")
    if available:
        await hub.notify(f"gyms/{gym_id}")
    return {"queueItem": _document(item), "courtIndex": court_index}


@app.get("/api/gyms/{gym_id}/queue")
def list_queue(
    gym_id: str,
    field: str | None = None,
    equals: str | None = None,
    order_by: str | None = None,
    limit: int | None = Query(default=None, ge=1, le=500),
) -> list[dict[str, Any]]:
    with SessionLocal() as session:
        rows = list(session.scalars(select(QueueItem).where(QueueItem.gym_id == gym_id)).all())
    if field is not None:
        expected = json.loads(equals) if equals is not None else None
        rows = [row for row in rows if row.data.get(field) == expected]
    if order_by is not None:
        rows.sort(key=lambda row: (row.data.get(order_by) is None, row.data.get(order_by)))
    if limit is not None:
        rows = rows[:limit]
    return [_document(row) for row in rows]


@app.post("/api/gyms/{gym_id}/queue", dependencies=[Depends(require_admin)])
async def create_queue_item(gym_id: str, payload: Payload) -> dict[str, Any]:
    _require_demo_court(payload.data.get("courtIndex", -1), allow_any=True)
    with SessionLocal() as session:
        if session.get(Gym, gym_id) is None:
            raise HTTPException(status_code=404, detail="Gym not found")
        row = QueueItem(gym_id=gym_id, data=_merge({}, payload.data))
        session.add(row)
        session.commit()
    await hub.notify(f"gyms/{gym_id}/queue")
    return _document(row)


@app.patch("/api/gyms/{gym_id}/queue/{item_id}", dependencies=[Depends(require_admin)])
async def update_queue_item(gym_id: str, item_id: str, payload: Payload) -> dict[str, Any]:
    with SessionLocal() as session:
        gym = session.scalar(select(Gym).where(Gym.id == gym_id).with_for_update())
        row = session.get(QueueItem, item_id)
        if row is None or row.gym_id != gym_id:
            raise HTTPException(status_code=404, detail="Queue item not found")
        _require_demo_court(row.data.get("courtIndex", -1), allow_any=True)
        _require_demo_court(_merge(row.data, payload.data).get("courtIndex", -1), allow_any=True)
        previous = dict(row.data)
        row.data = _merge(row.data, payload.data)
        row.updated_at = datetime.now(timezone.utc)
        if (gym is not None and previous.get('status') == 'called'
                and row.data.get('status') == 'cancelled'):
            index = previous.get('courtIndex', -1)
            statuses = list(gym.data.get('courtStatus', []))
            if 0 <= index < len(statuses) and statuses[index] == 1:
                statuses[index] = 0
                tickets = dict(gym.data.get('courtTickets', {}))
                tickets.pop(str(index), None)
                gym.data = _merge(gym.data, {'courtStatus': statuses, 'courtTickets': tickets})
                gym.updated_at = datetime.now(timezone.utc)
                session.flush()
                _dispatch_next(session, gym, index)
        session.commit()
    await hub.notify(f"gyms/{gym_id}/queue")
    await hub.notify(f"gyms/{gym_id}")
    return _document(row)


@app.delete("/api/gyms/{gym_id}/queue/{item_id}", dependencies=[Depends(require_admin)])
async def remove_queue_item(gym_id: str, item_id: str) -> dict[str, bool]:
    with SessionLocal() as session:
        if DEMO_MODE:
            row = session.get(QueueItem, item_id)
            if row is not None and row.gym_id == gym_id:
                _require_demo_court(row.data.get("courtIndex", -1), allow_any=True)
        session.execute(delete(QueueItem).where(QueueItem.id == item_id, QueueItem.gym_id == gym_id))
        session.commit()
    await hub.notify(f"gyms/{gym_id}/queue")
    return {"deleted": True}


@app.websocket("/ws/state")
async def realtime(socket: WebSocket) -> None:
    await hub.connect(socket)
    try:
        await socket.send_json({"type": "connected"})
        while True:
            await socket.receive_text()
    except WebSocketDisconnect:
        hub.disconnect(socket)


if __name__ == "__main__":
    import uvicorn

    uvicorn.run(
        "api_server:app",
        host=os.getenv("API_HOST", "0.0.0.0"),
        port=int(os.getenv("API_PORT", "8000")),
        reload=False,
    )
