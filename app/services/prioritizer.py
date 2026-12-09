from datetime import date

from app import db
from app.models import Setting, StudentTopic, Topic, TopicScore, User
from app.services.gap_detection import get_weak_threshold

DEFAULT_W1 = 0.5
DEFAULT_W2 = 0.2
DEFAULT_W3 = 0.3


def get_priority_weights():
    """Read priority weights (w1, w2, w3) from settings with safe defaults."""
    def _read_float(key, default):
        row = db.session.get(Setting, key)
        if row is None:
            return default
        try:
            return float(row.value)
        except ValueError:
            return default

    return (
        _read_float("w1", DEFAULT_W1),
        _read_float("w2", DEFAULT_W2),
        _read_float("w3", DEFAULT_W3),
    )


def compute_topic_priority(topic, topic_score, exam_date, weights, threshold, today=None):
    """Compute rule-based priority = w1*weakness + w2*difficulty + w3*urgency."""
    today = today or date.today()
    w1, w2, w3 = weights

    # 1. Weakness (0 to 1): untested topics get a medium default of 0.5
    if topic_score is None:
        weakness = 0.5
    else:
        if threshold > 0:
            weakness = max(0.0, min(1.0, (threshold - topic_score.score_percent) / threshold))
        else:
            weakness = 0.0
        if topic_score.weak_flag and weakness < 0.25:
            weakness = 0.25

    # 2. Difficulty (1 to 5 scaled to 0 to 1)
    difficulty = max(0.0, min(1.0, float(topic.difficulty) / 5.0))

    # 3. Urgency (0 to 1): closer exam date means higher urgency
    if exam_date is not None:
        days_left = max(0, (exam_date - today).days)
        urgency = max(0.0, min(1.0, 1.0 - (min(days_left, 180) / 180.0)))
    else:
        urgency = 0.5

    priority = round((w1 * weakness) + (w2 * difficulty) + (w3 * urgency), 4)
    return {
        "topic": topic,
        "priority": priority,
        "weakness": round(weakness, 3),
        "difficulty": round(difficulty, 3),
        "urgency": round(urgency, 3),
    }


def rank_student_topics(user_id, today=None):
    """Return included topics for a student sorted from highest priority to lowest."""
    today = today or date.today()
    user = db.session.get(User, user_id)
    if user is None:
        return []

    included_rows = (
        StudentTopic.query.filter_by(user_id=user_id, included=True)
        .join(Topic, StudentTopic.topic_id == Topic.id)
        .all()
    )
    if not included_rows:
        return []

    scores_by_topic = {
        row.topic_id: row
        for row in TopicScore.query.filter_by(user_id=user_id).all()
    }

    weights = get_priority_weights()
    threshold = get_weak_threshold()

    ranked = [
        compute_topic_priority(
            row.topic,
            scores_by_topic.get(row.topic_id),
            user.exam_date,
            weights,
            threshold,
            today=today,
        )
        for row in included_rows
    ]
    ranked.sort(key=lambda item: (item["priority"], item["topic"].gate_weightage), reverse=True)
    return ranked
