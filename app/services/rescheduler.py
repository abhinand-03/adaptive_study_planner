from datetime import date, timedelta

from app import db
from app.models import StudySession, User
from app.services.prioritizer import rank_student_topics


def _find_future_day(start_day, exam_date, used_by_day, daily_budget):
    """Pick the earliest future day with spare minutes, or the least-loaded future day."""
    if exam_date < start_day:
        return start_day

    day = start_day
    best_day = start_day
    best_used = None

    while day <= exam_date:
        used = used_by_day.get(day, 0)
        if used + 30 <= daily_budget:
            return day
        if best_used is None or used < best_used:
            best_used = used
            best_day = day
        day += timedelta(days=1)

    return best_day


def reschedule_sessions(user_id, today=None):
    """Move postponed, skipped, and past-planned (to missed) sessions and re-rank.

    NEVER modifies completed sessions.
    """
    today = today or date.today()
    user = db.session.get(User, user_id)
    if user is None:
        return

    # 1. Mark past-date planned sessions as missed (keep them in history)
    past_planned = StudySession.query.filter(
        StudySession.user_id == user_id,
        StudySession.status == "planned",
        StudySession.session_date < today,
    ).all()
    for sess in past_planned:
        sess.status = "missed"

    # 2. Move postponed and skipped sessions to future days as planned
    to_move = StudySession.query.filter(
        StudySession.user_id == user_id,
        StudySession.status.in_(["postponed", "skipped"]),
    ).order_by(StudySession.session_date.asc(), StudySession.id.asc()).all()

    moved_ids = set()
    if to_move and user.exam_date and user.daily_hours:
        daily_budget = max(30, int(round(user.daily_hours * 60)))
        used_by_day = {}
        for existing in StudySession.query.filter(
            StudySession.user_id == user_id,
            StudySession.session_date >= today,
            StudySession.status.in_(["planned", "completed"]),
        ).all():
            used_by_day[existing.session_date] = (
                used_by_day.get(existing.session_date, 0) + existing.duration_min
            )

        for sess in to_move:
            earliest_future = max(today + timedelta(days=1), sess.session_date + timedelta(days=1))
            if earliest_future > user.exam_date:
                earliest_future = max(today, user.exam_date)
            target_day = _find_future_day(earliest_future, user.exam_date, used_by_day, daily_budget)
            sess.session_date = target_day
            sess.status = "planned"
            used_by_day[target_day] = used_by_day.get(target_day, 0) + sess.duration_min
            moved_ids.add(sess.id)

    # 3. Re-rank future planned sessions by latest priority (never changing completed sessions)
    ranked = rank_student_topics(user_id, today=today)
    if ranked:
        future_planned = (
            StudySession.query.filter(
                StudySession.user_id == user_id,
                StudySession.status == "planned",
                StudySession.session_date >= today,
            )
            .order_by(StudySession.session_date.asc(), StudySession.id.asc())
            .all()
        )
        # Keep newly moved sessions intact so their topic stays visible on the future date
        rerank_slots = [s for s in future_planned if s.id not in moved_ids]
        if rerank_slots:
            topic_counts = {}
            for slot in rerank_slots:
                topic_counts[slot.topic_id] = topic_counts.get(slot.topic_id, 0) + 1

            # Assign higher-priority topics to earlier dates while keeping total topic mix
            priority_map = {item["topic"].id: item["priority"] for item in ranked}
            sorted_topic_ids = sorted(
                [tid for tid in topic_counts],
                key=lambda tid: priority_map.get(tid, 0.0),
                reverse=True,
            )

            if sorted_topic_ids:
                expanded_topics = []
                while sum(topic_counts.values()) > 0:
                    for tid in sorted_topic_ids:
                        if topic_counts.get(tid, 0) > 0:
                            expanded_topics.append(tid)
                            topic_counts[tid] -= 1

                for slot, new_topic_id in zip(rerank_slots, expanded_topics):
                    slot.topic_id = new_topic_id

    db.session.commit()
