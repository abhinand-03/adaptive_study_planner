from datetime import date, datetime
import random

from flask import flash, redirect, render_template, request, url_for
from flask_login import current_user, login_required

from app import db
from app.auth.decorators import student_required
from app.models import Attempt, Question, Quiz, StudentTopic, StudySession, Subject, Topic, TopicScore
from app.services.gap_detection import update_topic_score
from app.services.rescheduler import reschedule_sessions
from app.services.scheduler import generate_schedule
from app.student import student_bp


def _ensure_student_topics(user_id):
    """Load default syllabus topics into student_topics for any topic missing for this user."""
    existing_ids = {
        row.topic_id
        for row in StudentTopic.query.filter_by(user_id=user_id).all()
    }
    all_topics = Topic.query.all()
    added = 0
    for topic in all_topics:
        if topic.id not in existing_ids:
            st = StudentTopic()
            st.user_id = user_id
            st.topic_id = topic.id
            st.included = True
            st.source = "default"
            db.session.add(st)
            added += 1
    if added:
        db.session.commit()


def _normalize_msq(raw_text):
    """Normalize comma-separated MSQ choices like 'C, A' -> 'A,C'."""
    parts = [part.strip().upper() for part in (raw_text or "").split(",") if part.strip()]
    return ",".join(sorted(set(parts)))


def _grade_question(question, selected_answer):
    """Apply GATE-style marking and return (is_correct, marks_awarded)."""
    selected = (selected_answer or "").strip()
    if not selected:
        return False, 0.0

    expected = (question.answer or "").strip()
    if question.qtype == "MCQ":
        if selected.upper() == expected.upper():
            return True, float(question.marks)
        return False, round(-float(question.marks) / 3.0, 2)

    if question.qtype == "MSQ":
        if _normalize_msq(selected) == _normalize_msq(expected):
            return True, float(question.marks)
        return False, 0.0

    # NAT: no negative marking, answer must match exactly
    if selected == expected:
        return True, float(question.marks)
    return False, 0.0


@student_bp.route("/")
@login_required
@student_required
def dashboard():
    days_left = None
    if current_user.exam_date:
        days_left = (current_user.exam_date - date.today()).days

    total_topics = StudentTopic.query.filter_by(user_id=current_user.id).count()
    included_topics = StudentTopic.query.filter_by(
        user_id=current_user.id, included=True
    ).count()

    return render_template(
        "student/dashboard.html",
        days_left=days_left,
        total_topics=total_topics,
        included_topics=included_topics,
    )


@student_bp.route("/profile", methods=["GET", "POST"])
@login_required
@student_required
def profile():
    if request.method == "POST":
        exam_date_str = request.form.get("exam_date", "").strip()
        daily_hours_str = request.form.get("daily_hours", "").strip()

        if not exam_date_str or not daily_hours_str:
            flash("Please enter both your exam date and daily study hours.", "error")
            return render_template("student/profile.html")

        try:
            parsed_date = datetime.strptime(exam_date_str, "%Y-%m-%d").date()
        except ValueError:
            flash("Invalid exam date format.", "error")
            return render_template("student/profile.html")

        if parsed_date < date.today():
            flash("Exam date cannot be in the past.", "error")
            return render_template("student/profile.html")

        try:
            parsed_hours = float(daily_hours_str)
        except ValueError:
            flash("Daily study hours must be a number.", "error")
            return render_template("student/profile.html")

        if parsed_hours < 0.5 or parsed_hours > 16:
            flash("Daily study hours must be between 0.5 and 16.", "error")
            return render_template("student/profile.html")

        current_user.exam_date = parsed_date
        current_user.daily_hours = parsed_hours
        db.session.commit()
        flash("Profile saved.", "success")
        return redirect(url_for("student.dashboard"))

    return render_template("student/profile.html")


@student_bp.route("/syllabus", methods=["GET", "POST"])
@login_required
@student_required
def syllabus():
    _ensure_student_topics(current_user.id)

    if request.method == "POST":
        selected_ids = {
            int(val)
            for val in request.form.getlist("topic_ids")
            if val.isdigit()
        }
        student_rows = StudentTopic.query.filter_by(user_id=current_user.id).all()
        included_count = 0
        for row in student_rows:
            row.included = row.topic_id in selected_ids
            if row.included:
                included_count += 1
        db.session.commit()
        flash(f"Syllabus confirmed! {included_count} topic(s) included.", "success")
        return redirect(url_for("student.syllabus"))

    rows = (
        StudentTopic.query.filter_by(user_id=current_user.id)
        .join(Topic, StudentTopic.topic_id == Topic.id)
        .join(Subject, Topic.subject_id == Subject.id)
        .order_by(Subject.name.asc(), Topic.name.asc())
        .all()
    )

    grouped = []
    by_subject = {}
    for row in rows:
        subj_name = row.topic.subject.name
        if subj_name not in by_subject:
            entry = {"subject": subj_name, "items": []}
            by_subject[subj_name] = entry
            grouped.append(entry)
        by_subject[subj_name]["items"].append(row)

    return render_template("student/syllabus.html", grouped_syllabus=grouped)


@student_bp.route("/quiz")
@login_required
@student_required
def quiz_select():
    _ensure_student_topics(current_user.id)

    # Count verified questions per topic (unverified questions are never shown)
    verified_counts = dict(
        db.session.query(Question.topic_id, db.func.count(Question.id))
        .filter(Question.verified.is_(True))
        .group_by(Question.topic_id)
        .all()
    )

    rows = (
        StudentTopic.query.filter_by(user_id=current_user.id, included=True)
        .join(Topic, StudentTopic.topic_id == Topic.id)
        .join(Subject, Topic.subject_id == Subject.id)
        .order_by(Subject.name.asc(), Topic.name.asc())
        .all()
    )

    topics_with_counts = [
        {"topic": row.topic, "verified_count": verified_counts.get(row.topic_id, 0)}
        for row in rows
    ]
    return render_template("student/quiz_select.html", topics_with_counts=topics_with_counts)


@student_bp.route("/quiz/<int:topic_id>")
@login_required
@student_required
def quiz_take(topic_id):
    topic = db.get_or_404(Topic, topic_id)
    verified_questions = Question.query.filter_by(
        topic_id=topic.id, verified=True
    ).all()

    if not verified_questions:
        flash("No verified questions are available for this topic yet.", "error")
        return redirect(url_for("student.quiz_select"))

    count = min(5, len(verified_questions))
    chosen_questions = random.sample(verified_questions, count)
    started_ts = int(datetime.utcnow().timestamp())

    return render_template(
        "student/quiz_take.html",
        topic=topic,
        questions=chosen_questions,
        started_ts=started_ts,
    )


@student_bp.route("/quiz/submit", methods=["POST"])
@login_required
@student_required
def quiz_submit():
    topic_id_raw = request.form.get("topic_id", "")
    if not topic_id_raw.isdigit():
        flash("Invalid quiz submission.", "error")
        return redirect(url_for("student.quiz_select"))

    topic = db.get_or_404(Topic, int(topic_id_raw))
    question_ids = [
        int(qid) for qid in request.form.getlist("question_ids") if qid.isdigit()
    ]
    if not question_ids:
        flash("No questions were submitted.", "error")
        return redirect(url_for("student.quiz_select"))

    # Fetch ONLY verified questions for this topic so unverified questions can never count
    verified_map = {
        q.id: q
        for q in Question.query.filter(
            Question.id.in_(question_ids),
            Question.topic_id == topic.id,
            Question.verified.is_(True),
        ).all()
    }
    ordered_questions = [verified_map[qid] for qid in question_ids if qid in verified_map]
    if not ordered_questions:
        flash("No verified questions found in submission.", "error")
        return redirect(url_for("student.quiz_select"))

    now = datetime.utcnow()
    started_raw = request.form.get("started_ts", "")
    if started_raw.isdigit():
        started_at = datetime.utcfromtimestamp(int(started_raw))
    else:
        started_at = now

    total_elapsed = max(1, int((now - started_at).total_seconds()))
    fallback_sec = max(1, total_elapsed // len(ordered_questions))

    quiz = Quiz()
    quiz.user_id = current_user.id
    quiz.topic_id = topic.id
    quiz.started_at = started_at
    quiz.finished_at = now
    db.session.add(quiz)
    db.session.flush()

    total_score = 0.0
    max_score = 0.0
    results = []

    for question in ordered_questions:
        if question.qtype == "MSQ":
            selected = ",".join(request.form.getlist(f"answer_{question.id}"))
        else:
            selected = request.form.get(f"answer_{question.id}", "").strip()

        time_raw = request.form.get(f"time_{question.id}", "")
        time_taken_sec = int(time_raw) if time_raw.isdigit() and int(time_raw) > 0 else fallback_sec

        correct, marks_awarded = _grade_question(question, selected)
        total_score += marks_awarded
        max_score += float(question.marks)

        attempt = Attempt()
        attempt.quiz_id = quiz.id
        attempt.user_id = current_user.id
        attempt.question_id = question.id
        attempt.selected_answer = selected or None
        attempt.correct = correct
        attempt.marks_awarded = marks_awarded
        attempt.time_taken_sec = time_taken_sec
        attempt.timestamp = now
        db.session.add(attempt)
        results.append(
            {
                "question": question,
                "selected": selected or "Not answered",
                "correct": correct,
                "marks_awarded": marks_awarded,
                "time_taken_sec": time_taken_sec,
            }
        )

    quiz.score = round(total_score, 2)
    db.session.commit()

    topic_score = update_topic_score(current_user.id, topic.id)
    reschedule_sessions(current_user.id)

    return render_template(
        "student/quiz_result.html",
        topic=topic,
        quiz=quiz,
        max_score=max_score,
        results=results,
        topic_score=topic_score,
    )


@student_bp.route("/weak-topics")
@login_required
@student_required
def weak_topics():
    scores = (
        TopicScore.query.filter_by(user_id=current_user.id)
        .join(Topic, TopicScore.topic_id == Topic.id)
        .join(Subject, Topic.subject_id == Subject.id)
        .order_by(TopicScore.weak_flag.desc(), TopicScore.score_percent.asc())
        .all()
    )
    return render_template("student/weak_topics.html", scores=scores)


@student_bp.route("/timetable")
@login_required
@student_required
def timetable():
    _ensure_student_topics(current_user.id)
    reschedule_sessions(current_user.id)

    if current_user.exam_date and current_user.daily_hours:
        has_sessions = StudySession.query.filter_by(user_id=current_user.id).first() is not None
        if not has_sessions:
            generate_schedule(current_user.id)

    today = date.today()
    sessions = (
        StudySession.query.filter(
            StudySession.user_id == current_user.id,
            StudySession.session_date >= today,
        )
        .join(Topic, StudySession.topic_id == Topic.id)
        .join(Subject, Topic.subject_id == Subject.id)
        .order_by(StudySession.session_date.asc(), StudySession.id.asc())
        .all()
    )

    grouped_days = []
    by_date = {}
    for sess in sessions:
        if sess.session_date not in by_date:
            entry = {"date": sess.session_date, "sessions": []}
            by_date[sess.session_date] = entry
            grouped_days.append(entry)
        by_date[sess.session_date]["sessions"].append(sess)

    return render_template(
        "student/timetable.html",
        grouped_days=grouped_days,
        today=today,
    )


@student_bp.route("/timetable/generate", methods=["POST"])
@login_required
@student_required
def timetable_generate():
    if not current_user.exam_date or not current_user.daily_hours:
        flash("Please set your exam date and daily hours in your profile first.", "error")
        return redirect(url_for("student.profile"))

    _ensure_student_topics(current_user.id)
    created = generate_schedule(current_user.id)
    flash(f"Schedule rebuilt with {len(created)} planned session(s).", "success")
    return redirect(url_for("student.timetable"))


@student_bp.route("/timetable/<int:session_id>/status", methods=["POST"])
@login_required
@student_required
def timetable_status(session_id):
    sess = db.get_or_404(StudySession, session_id)
    if sess.user_id != current_user.id:
        flash("You cannot modify another student's session.", "error")
        return redirect(url_for("student.timetable"))

    if sess.status == "completed":
        flash("Completed sessions cannot be changed.", "error")
        return redirect(url_for("student.timetable"))

    new_status = request.form.get("status", "").strip()
    if new_status not in ("completed", "postponed", "skipped"):
        flash("Invalid session status.", "error")
        return redirect(url_for("student.timetable"))

    sess.status = new_status
    db.session.commit()
    flash(f"Session marked as {new_status}.", "success")
    return redirect(url_for("student.timetable"))


@student_bp.route("/progress")
@login_required
@student_required
def progress():
    status_counts = {
        "planned": 0,
        "completed": 0,
        "postponed": 0,
        "skipped": 0,
        "missed": 0,
    }
    rows = (
        db.session.query(StudySession.status, db.func.count(StudySession.id))
        .filter(StudySession.user_id == current_user.id)
        .group_by(StudySession.status)
        .all()
    )
    for status, count in rows:
        if status in status_counts:
            status_counts[status] = count

    scores = (
        TopicScore.query.filter_by(user_id=current_user.id)
        .join(Topic, TopicScore.topic_id == Topic.id)
        .order_by(Topic.name.asc())
        .all()
    )
    topic_labels = [s.topic.name for s in scores]
    topic_values = [s.score_percent for s in scores]

    return render_template(
        "student/progress.html",
        status_counts=status_counts,
        topic_labels=topic_labels,
        topic_values=topic_values,
    )
