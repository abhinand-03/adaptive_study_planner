from datetime import date, timedelta

from app import db
from app.models import StudySession, User
from app.services.prioritizer import rank_student_topics


def _choose_session_duration(available_min, remaining_topic_min):
    """Pick a session duration between 30 and 90 minutes that fits available day budget."""
    wanted = min(60, max(30, remaining_topic_min))
    if available_min < wanted:
        return available_min
    # Absorb a small leftover (< 30 min) if total fits inside 90 minutes
    leftover = available_min - wanted
    if 0 < leftover < 30 and available_min <= 90:
        return available_min
    return wanted


def generate_schedule(user_id, start_date=None):
    """Build daily planned study sessions (30-90 min) from start_date to exam_date.

    Completed sessions are never modified or deleted.
    """
    today = start_date or date.today()
    user = db.session.get(User, user_id)
    if user is None or not user.exam_date or not user.daily_hours or user.exam_date < today:
        return []

    ranked = rank_student_topics(user_id, today=today)
    if not ranked:
        return []

    # Remove only future/today planned sessions; keep completed and historical rows intact
    StudySession.query.filter(
        StudySession.user_id == user_id,
        StudySession.session_date >= today,
        StudySession.status == "planned",
    ).delete(synchronize_session=False)
    db.session.flush()

    # Track minutes already used on each date (e.g. completed sessions)
    used_by_day = {}
    kept_sessions = StudySession.query.filter(
        StudySession.user_id == user_id,
        StudySession.session_date >= today,
    ).all()
    for sess in kept_sessions:
        used_by_day[sess.session_date] = used_by_day.get(sess.session_date, 0) + sess.duration_min

    # Subtract already-completed minutes per topic from target study minutes
    completed_by_topic = {}
    for sess in StudySession.query.filter_by(user_id=user_id, status="completed").all():
        completed_by_topic[sess.topic_id] = (
            completed_by_topic.get(sess.topic_id, 0) + sess.duration_min
        )

    topic_states = []
    for item in ranked:
        topic = item["topic"]
        priority = item["priority"]
        # Higher priority topics receive a larger share of estimated hours
        weighted_min = int(round(topic.est_hours * 60.0 * (0.5 + priority)))
        remaining = max(0, weighted_min - completed_by_topic.get(topic.id, 0))
        if remaining > 0:
            topic_states.append(
                {
                    "topic": topic,
                    "priority": priority,
                    "initial_min": remaining,
                    "remaining_min": remaining,
                }
            )

    # If all topics met their target, allocate a 60-min revision block each by priority
    if not topic_states:
        for item in ranked:
            topic_states.append(
                {
                    "topic": item["topic"],
                    "priority": item["priority"],
                    "initial_min": 60,
                    "remaining_min": 60,
                }
            )

    daily_budget = max(30, int(round(user.daily_hours * 60)))
    created = []
    current_day = today

    while current_day <= user.exam_date:
        available = daily_budget - used_by_day.get(current_day, 0)
        while available >= 30:
            active = [t for t in topic_states if t["remaining_min"] > 0]
            if not active:
                break

            # Balance high priority with remaining work ratio so days stay varied
            chosen = max(
                active,
                key=lambda t: (
                    t["priority"] * (t["remaining_min"] / t["initial_min"]),
                    t["priority"],
                ),
            )
            duration = _choose_session_duration(available, chosen["remaining_min"])
            if duration < 30:
                break

            new_sess = StudySession()
            new_sess.user_id = user_id
            new_sess.topic_id = chosen["topic"].id
            new_sess.session_date = current_day
            new_sess.duration_min = duration
            new_sess.status = "planned"
            db.session.add(new_sess)
            created.append(new_sess)

            available -= duration
            chosen["remaining_min"] = max(0, chosen["remaining_min"] - duration)

        current_day += timedelta(days=1)

    db.session.commit()
    return created
