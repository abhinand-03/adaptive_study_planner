from datetime import datetime

from app import db
from app.models import Attempt, Question, Quiz, Setting, TopicScore

DEFAULT_WEAK_THRESHOLD = 50.0


def get_weak_threshold():
    """Read the weak-topic threshold percentage from settings (default 50.0)."""
    row = db.session.get(Setting, "weak_threshold")
    if row is None:
        return DEFAULT_WEAK_THRESHOLD
    try:
        return float(row.value)
    except ValueError:
        return DEFAULT_WEAK_THRESHOLD


def _compute_quiz_percent(quiz_id):
    """Return percentage score (0-100) for a quiz using ONLY verified questions."""
    rows = (
        db.session.query(Attempt, Question)
        .join(Question, Attempt.question_id == Question.id)
        .filter(Attempt.quiz_id == quiz_id, Question.verified.is_(True))
        .all()
    )
    if not rows:
        return None

    earned = sum(attempt.marks_awarded for attempt, _question in rows)
    max_marks = sum(question.marks for _attempt, question in rows)
    if max_marks <= 0:
        return None

    # Clamp negative GATE scores to 0% for topic mastery tracking
    percent = max(0.0, (earned / max_marks) * 100.0)
    return round(percent, 1)


def update_topic_score(user_id, topic_id):
    """Recompute and save topic_scores for one student and topic using verified attempts only."""
    quizzes = (
        Quiz.query.filter(
            Quiz.user_id == user_id,
            Quiz.topic_id == topic_id,
            Quiz.finished_at.isnot(None),
        )
        .order_by(Quiz.finished_at.asc(), Quiz.id.asc())
        .all()
    )

    quiz_percents = []
    for quiz in quizzes:
        pct = _compute_quiz_percent(quiz.id)
        if pct is not None:
            quiz_percents.append(pct)

    if not quiz_percents:
        return None

    recent_score = quiz_percents[-1]

    # Compare the last two quizzes to determine trend and declining status
    if len(quiz_percents) < 2:
        trend = "flat"
        declining = False
    else:
        previous_score = quiz_percents[-2]
        diff = recent_score - previous_score
        if diff > 0.5:
            trend = "up"
            declining = False
        elif diff < -0.5:
            trend = "down"
            declining = True
        else:
            trend = "flat"
            declining = False

    threshold = get_weak_threshold()
    weak_flag = (recent_score < threshold) or declining

    record = db.session.get(TopicScore, (user_id, topic_id))
    if record is None:
        record = TopicScore()
        record.user_id = user_id
        record.topic_id = topic_id
        db.session.add(record)

    record.score_percent = recent_score
    record.trend = trend
    record.weak_flag = weak_flag
    record.updated_at = datetime.utcnow()
    db.session.commit()
    return record
