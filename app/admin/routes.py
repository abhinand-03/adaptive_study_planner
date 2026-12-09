import csv
import io

from flask import flash, redirect, render_template, request, url_for
from flask_login import login_required

from app import db
from app.admin import admin_bp
from app.auth.decorators import admin_required
from app.models import Question, Subject, Topic, User


def _parse_int(value, default=None):
    """Safely convert a form string to int, returning default if blank or invalid."""
    text = (value or "").strip()
    if not text:
        return default
    try:
        return int(text)
    except ValueError:
        return default


def _parse_float(value, default=None):
    """Safely convert a form string to float, returning default if blank or invalid."""
    text = (value or "").strip()
    if not text:
        return default
    try:
        return float(text)
    except ValueError:
        return default


def _build_options_from_dict(qtype, data):
    """Build the JSON options dictionary for MCQ/MSQ questions, or None for NAT."""
    if qtype == "NAT":
        return None
    options = {
        "A": (data.get("option_a") or "").strip(),
        "B": (data.get("option_b") or "").strip(),
        "C": (data.get("option_c") or "").strip(),
        "D": (data.get("option_d") or "").strip(),
    }
    if not any(options.values()):
        return None
    return options


@admin_bp.route("/")
@login_required
@admin_required
def dashboard():
    total_students = User.query.filter_by(role="student").count()
    total_questions = Question.query.count()
    verified_questions = Question.query.filter_by(verified=True).count()
    needs_answer_count = Question.query.filter(
        (Question.answer.is_(None)) | (Question.answer == "")
    ).count()

    return render_template(
        "admin/dashboard.html",
        total_students=total_students,
        total_questions=total_questions,
        verified_questions=verified_questions,
        needs_answer_count=needs_answer_count,
    )


@admin_bp.route("/users")
@login_required
@admin_required
def users_list():
    users = User.query.order_by(User.role.asc(), User.created_at.desc()).all()
    return render_template("admin/users.html", users=users)


@admin_bp.route("/users/<int:user_id>/toggle", methods=["POST"])
@login_required
@admin_required
def toggle_user(user_id):
    user = db.get_or_404(User, user_id)
    if user.role == "admin":
        flash("Admin accounts cannot be disabled from the UI.", "error")
        return redirect(url_for("admin.users_list"))

    user.is_active = not user.is_active
    db.session.commit()
    status_word = "enabled" if user.is_active else "disabled"
    flash(f"Student account {user.email} has been {status_word}.", "success")
    return redirect(url_for("admin.users_list"))


@admin_bp.route("/users/<int:user_id>/reset-password", methods=["POST"])
@login_required
@admin_required
def reset_user_password(user_id):
    user = db.get_or_404(User, user_id)
    new_password = request.form.get("new_password", "")
    if len(new_password) < 6:
        flash("New password must be at least 6 characters long.", "error")
        return redirect(url_for("admin.users_list"))

    user.set_password(new_password)
    db.session.commit()
    flash(f"Password updated for {user.email}.", "success")
    return redirect(url_for("admin.users_list"))


@admin_bp.route("/topics")
@login_required
@admin_required
def topics_list():
    subjects = Subject.query.order_by(Subject.name.asc()).all()
    topics = (
        Topic.query.join(Subject)
        .order_by(Subject.name.asc(), Topic.name.asc())
        .all()
    )
    return render_template("admin/topics.html", subjects=subjects, topics=topics)


@admin_bp.route("/subjects/add", methods=["POST"])
@login_required
@admin_required
def add_subject():
    name = request.form.get("name", "").strip()
    if not name:
        flash("Subject name is required.", "error")
        return redirect(url_for("admin.topics_list"))

    existing = Subject.query.filter(db.func.lower(Subject.name) == name.lower()).first()
    if existing is not None:
        flash("That subject already exists.", "error")
        return redirect(url_for("admin.topics_list"))

    subject = Subject()
    subject.name = name
    db.session.add(subject)
    db.session.commit()
    flash(f"Added subject: {name}.", "success")
    return redirect(url_for("admin.topics_list"))


@admin_bp.route("/topics/add", methods=["POST"])
@login_required
@admin_required
def add_topic():
    subject_id = _parse_int(request.form.get("subject_id"))
    name = request.form.get("name", "").strip()
    gate_weightage = _parse_float(request.form.get("gate_weightage"), 0.0)
    difficulty = _parse_int(request.form.get("difficulty"), 3)
    est_hours = _parse_float(request.form.get("est_hours"), 1.0)

    if not subject_id or not name:
        flash("Subject and topic name are required.", "error")
        return redirect(url_for("admin.topics_list"))

    if db.session.get(Subject, subject_id) is None:
        flash("Selected subject was not found.", "error")
        return redirect(url_for("admin.topics_list"))

    if difficulty is None or difficulty < 1 or difficulty > 5:
        flash("Difficulty must be between 1 and 5.", "error")
        return redirect(url_for("admin.topics_list"))

    if gate_weightage is None or gate_weightage < 0 or est_hours is None or est_hours <= 0:
        flash("Weightage must be 0 or more, and estimated hours must be greater than 0.", "error")
        return redirect(url_for("admin.topics_list"))

    existing = Topic.query.filter(
        Topic.subject_id == subject_id,
        db.func.lower(Topic.name) == name.lower(),
    ).first()
    if existing is not None:
        flash("That topic already exists under the selected subject.", "error")
        return redirect(url_for("admin.topics_list"))

    topic = Topic()
    topic.subject_id = subject_id
    topic.name = name
    topic.gate_weightage = gate_weightage
    topic.difficulty = difficulty
    topic.est_hours = est_hours
    db.session.add(topic)
    db.session.commit()
    flash(f"Added topic: {name}.", "success")
    return redirect(url_for("admin.topics_list"))


@admin_bp.route("/topics/<int:topic_id>/edit", methods=["GET", "POST"])
@login_required
@admin_required
def edit_topic(topic_id):
    topic = db.get_or_404(Topic, topic_id)
    subjects = Subject.query.order_by(Subject.name.asc()).all()

    if request.method == "POST":
        subject_id = _parse_int(request.form.get("subject_id"))
        name = request.form.get("name", "").strip()
        gate_weightage = _parse_float(request.form.get("gate_weightage"), 0.0)
        difficulty = _parse_int(request.form.get("difficulty"), 3)
        est_hours = _parse_float(request.form.get("est_hours"), 1.0)

        if not subject_id or not name:
            flash("Subject and topic name are required.", "error")
            return render_template("admin/topic_form.html", topic=topic, subjects=subjects)

        if db.session.get(Subject, subject_id) is None:
            flash("Selected subject was not found.", "error")
            return render_template("admin/topic_form.html", topic=topic, subjects=subjects)

        if difficulty is None or difficulty < 1 or difficulty > 5:
            flash("Difficulty must be between 1 and 5.", "error")
            return render_template("admin/topic_form.html", topic=topic, subjects=subjects)

        if gate_weightage is None or gate_weightage < 0 or est_hours is None or est_hours <= 0:
            flash("Weightage must be 0 or more, and estimated hours must be greater than 0.", "error")
            return render_template("admin/topic_form.html", topic=topic, subjects=subjects)

        duplicate = Topic.query.filter(
            Topic.subject_id == subject_id,
            db.func.lower(Topic.name) == name.lower(),
            Topic.id != topic.id,
        ).first()
        if duplicate is not None:
            flash("Another topic with that name already exists in this subject.", "error")
            return render_template("admin/topic_form.html", topic=topic, subjects=subjects)

        topic.subject_id = subject_id
        topic.name = name
        topic.gate_weightage = gate_weightage
        topic.difficulty = difficulty
        topic.est_hours = est_hours
        db.session.commit()
        flash(f"Updated topic: {name}.", "success")
        return redirect(url_for("admin.topics_list"))

    return render_template("admin/topic_form.html", topic=topic, subjects=subjects)


@admin_bp.route("/questions")
@login_required
@admin_required
def questions_list():
    topics = Topic.query.join(Subject).order_by(Subject.name.asc(), Topic.name.asc()).all()

    topic_id = _parse_int(request.args.get("topic_id"))
    verified_filter = request.args.get("verified", "").strip()
    needs_key = request.args.get("needs_key", "").strip()

    query = Question.query.join(Topic).join(Subject)

    if topic_id:
        query = query.filter(Question.topic_id == topic_id)
    if verified_filter == "1":
        query = query.filter(Question.verified.is_(True))
    elif verified_filter == "0":
        query = query.filter(Question.verified.is_(False))
    if needs_key == "1":
        query = query.filter((Question.answer.is_(None)) | (Question.answer == ""))

    questions = query.order_by(Question.id.desc()).all()

    return render_template(
        "admin/questions.html",
        questions=questions,
        topics=topics,
        selected_topic_id=topic_id,
        verified_filter=verified_filter,
        needs_key=needs_key,
    )


def _save_question_from_form(question):
    """Validate and apply form fields to a Question model. Returns True on success."""
    topic_id = _parse_int(request.form.get("topic_id"))
    year_raw = request.form.get("year", "").strip()
    year = _parse_int(year_raw)
    marks = _parse_int(request.form.get("marks"), 1)
    qtype = request.form.get("qtype", "MCQ").strip().upper()
    question_text = request.form.get("question_text", "").strip()
    answer = request.form.get("answer", "").strip()
    explanation = request.form.get("explanation", "").strip()
    source = request.form.get("source", "sample").strip().lower()
    requested_verified = request.form.get("verified") == "on"

    if not topic_id or not question_text:
        flash("Topic and question text are required.", "error")
        return False

    if db.session.get(Topic, topic_id) is None:
        flash("Selected topic was not found.", "error")
        return False

    if year_raw and (year is None or year < 1990 or year > 2100):
        flash("Year must be between 1990 and 2100, or leave it blank.", "error")
        return False

    if marks not in (1, 2):
        flash("Marks must be 1 or 2.", "error")
        return False

    if qtype not in ("MCQ", "MSQ", "NAT"):
        flash("Question type must be MCQ, MSQ, or NAT.", "error")
        return False

    if source not in ("pyq", "sample"):
        source = "sample"

    options = _build_options_from_dict(qtype, request.form)

    # Questions without an answer key must never be marked verified
    verified = requested_verified and bool(answer)
    if requested_verified and not answer:
        flash("Saved without an answer key, so verified was kept false.", "error")

    question.topic_id = topic_id
    question.year = year
    question.marks = marks
    question.qtype = qtype
    question.question_text = question_text
    question.options = options
    question.answer = answer or None
    question.explanation = explanation or None
    question.verified = verified
    question.source = source
    return True


@admin_bp.route("/questions/add", methods=["GET", "POST"])
@login_required
@admin_required
def add_question():
    topics = Topic.query.join(Subject).order_by(Subject.name.asc(), Topic.name.asc()).all()
    if request.method == "POST":
        question = Question()
        if _save_question_from_form(question):
            db.session.add(question)
            db.session.commit()
            flash("Question added.", "success")
            return redirect(url_for("admin.questions_list"))

    return render_template("admin/question_form.html", question=None, topics=topics)


@admin_bp.route("/questions/<int:question_id>/edit", methods=["GET", "POST"])
@login_required
@admin_required
def edit_question(question_id):
    question = db.get_or_404(Question, question_id)
    topics = Topic.query.join(Subject).order_by(Subject.name.asc(), Topic.name.asc()).all()

    if request.method == "POST":
        if _save_question_from_form(question):
            db.session.commit()
            flash("Question updated.", "success")
            return redirect(url_for("admin.questions_list"))

    return render_template("admin/question_form.html", question=question, topics=topics)


@admin_bp.route("/questions/import", methods=["POST"])
@login_required
@admin_required
def import_questions_csv():
    uploaded_file = request.files.get("csv_file")
    if not uploaded_file or not uploaded_file.filename:
        flash("Please choose a CSV file to upload.", "error")
        return redirect(url_for("admin.questions_list"))

    try:
        raw_text = uploaded_file.read().decode("utf-8-sig")
    except UnicodeDecodeError:
        flash("Could not read CSV file. Please save it as UTF-8.", "error")
        return redirect(url_for("admin.questions_list"))

    reader = csv.DictReader(io.StringIO(raw_text))
    required_cols = {"subject", "topic", "marks", "qtype", "question_text"}
    if not reader.fieldnames or not required_cols.issubset(set(reader.fieldnames)):
        flash(
            "CSV is missing required columns: subject, topic, marks, qtype, question_text.",
            "error",
        )
        return redirect(url_for("admin.questions_list"))

    imported_count = 0
    skipped_count = 0

    for row in reader:
        subject_name = (row.get("subject") or "").strip()
        topic_name = (row.get("topic") or "").strip()
        qtype = (row.get("qtype") or "").strip().upper()
        question_text = (row.get("question_text") or "").strip()
        marks = _parse_int(row.get("marks"))

        if (
            not subject_name
            or not topic_name
            or len(subject_name) > 120
            or len(topic_name) > 150
            or not question_text
            or qtype not in ("MCQ", "MSQ", "NAT")
            or marks not in (1, 2)
        ):
            skipped_count += 1
            continue

        subject = Subject.query.filter(db.func.lower(Subject.name) == subject_name.lower()).first()
        if subject is None:
            subject = Subject()
            subject.name = subject_name
            db.session.add(subject)
            db.session.flush()

        topic = Topic.query.filter(
            Topic.subject_id == subject.id,
            db.func.lower(Topic.name) == topic_name.lower(),
        ).first()
        if topic is None:
            topic = Topic()
            topic.subject_id = subject.id
            topic.name = topic_name
            db.session.add(topic)
            db.session.flush()

        answer = (row.get("answer") or "").strip()
        verified_raw = (row.get("verified") or "").strip().lower()
        # Rows without an answer key are always saved with verified = False
        if not answer:
            verified = False
        elif verified_raw in ("false", "0", "no"):
            verified = False
        else:
            verified = True

        source = (row.get("source") or "pyq").strip().lower()
        if source not in ("pyq", "sample"):
            source = "pyq"

        question = Question()
        question.topic_id = topic.id
        question.year = _parse_int(row.get("year"))
        question.marks = marks
        question.qtype = qtype
        question.question_text = question_text
        question.options = _build_options_from_dict(qtype, row)
        question.answer = answer or None
        question.explanation = (row.get("explanation") or "").strip() or None
        question.verified = verified
        question.source = source
        db.session.add(question)
        imported_count += 1

    db.session.commit()
    flash(
        f"CSV import finished: {imported_count} question(s) imported, {skipped_count} row(s) skipped.",
        "success" if imported_count > 0 else "error",
    )
    return redirect(url_for("admin.questions_list"))


@admin_bp.route("/analytics")
@login_required
@admin_required
def analytics():
    return render_template("admin/analytics.html")
