"""Cancel active reservations before the launcher opens a new web session."""
from datetime import datetime, timezone

from sqlalchemy import select

from api_server import Gym, QueueItem, SessionLocal


def reset_web_session(session):
    gyms = session.scalars(select(Gym).order_by(Gym.id).with_for_update()).all()
    cancelled = 0
    now = datetime.now(timezone.utc)
    for gym in gyms:
        items = session.scalars(select(QueueItem).where(
            QueueItem.gym_id == gym.id).with_for_update()).all()
        for item in items:
            if item.data.get('status') in ('waiting', 'called', 'playing'):
                item.data = {**item.data, 'status': 'cancelled',
                             'cancelledAt': now.isoformat(), 'cancelReason': 'web_restart'}
                item.updated_at = now
                cancelled += 1
        statuses = list(gym.data.get('courtStatus', []))
        gym.data = {**gym.data, 'courtStatus': [0] * len(statuses), 'courtTickets': {}}
        gym.updated_at = now
    return {'gyms': len(gyms), 'cancelled': cancelled}


if __name__ == '__main__':
    with SessionLocal.begin() as session:
        result = reset_web_session(session)
    print(f"New web session: cancelled {result['cancelled']} active reservations; "
          f"reset {result['gyms']} gyms. Cancellation history preserved.")
