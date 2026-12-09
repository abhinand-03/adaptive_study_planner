from datetime import datetime
from flask_login import UserMixin
from werkzeug.security import check_password_hash, generate_password_hash

from app import db


class User(UserMixin, db.Model):
    __tablename__ = "users"

    id = db.Column(db.Integer, primary_key=True)
    name = db.Column(db.String(120), nullable=False)
    email = db.Column(db.String(120), unique=True, index=True, nullable=False)
    password_hash = db.Column(db.String(255), nullable=False)
    # Role is either "student" or "admin"
    role = db.Column(db.String(20), default="student", nullable=False)
    # Overrides UserMixin.is_active so disabled accounts cannot log in
    is_active = db.Column(db.Boolean, default=True, nullable=False)
    exam_date = db.Column(db.Date, nullable=True)
    daily_hours = db.Column(db.Float, nullable=True)
    created_at = db.Column(db.DateTime, default=datetime.utcnow, nullable=False)

    student_topics = db.relationship("StudentTopic", back_populates="user", lazy="dynamic")
    quizzes = db.relationship("Quiz", back_populates="user", lazy="dynamic")
    topic_scores = db.relationship("TopicScore", back_populates="user", lazy="dynamic")
    study_sessions = db.relationship("StudySession", back_populates="user", lazy="dynamic")

    def set_password(self, password):
        """Hash and store the user's password (never store plain text)."""
        self.password_hash = generate_password_hash(password)

    def check_password(self, password):
        """Return True if the given plain password matches the stored hash."""
        return check_password_hash(self.password_hash, password)


class Subject(db.Model):
    __tablename__ = "subjects"

    id = db.Column(db.Integer, primary_key=True)
    name = db.Column(db.String(120), unique=True, nullable=False)

    topics = db.relationship("Topic", back_populates="subject", lazy="dynamic")


class Topic(db.Model):
    __tablename__ = "topics"
    __table_args__ = (
        db.UniqueConstraint("subject_id", "name", name="uq_subject_topic_name"),
    )

    id = db.Column(db.Integer, primary_key=True)
    subject_id = db.Column(db.Integer, db.ForeignKey("subjects.id"), index=True, nullable=False)
    name = db.Column(db.String(150), nullable=False)
    gate_weightage = db.Column(db.Float, default=0.0, nullable=False)
    difficulty = db.Column(db.Integer, default=3, nullable=False)  # 1 to 5
    est_hours = db.Column(db.Float, default=1.0, nullable=False)

    subject = db.relationship("Subject", back_populates="topics")
    questions = db.relationship("Question", back_populates="topic", lazy="dynamic")


class StudentTopic(db.Model):
    __tablename__ = "student_topics"

    user_id = db.Column(db.Integer, db.ForeignKey("users.id"), primary_key=True)
    topic_id = db.Column(db.Integer, db.ForeignKey("topics.id"), primary_key=True, index=True)
    included = db.Column(db.Boolean, default=True, nullable=False)
    # Source is either "default" or "uploaded"
    source = db.Column(db.String(20), default="default", nullable=False)

    user = db.relationship("User", back_populates="student_topics")
    topic = db.relationship("Topic")


class Question(db.Model):
    __tablename__ = "questions"
    __table_args__ = (
        db.Index("ix_questions_topic_verified", "topic_id", "verified"),
    )

    id = db.Column(db.Integer, primary_key=True)
    topic_id = db.Column(db.Integer, db.ForeignKey("topics.id"), index=True, nullable=False)
    year = db.Column(db.Integer, nullable=True)
    marks = db.Column(db.Integer, nullable=False)  # 1 or 2
    qtype = db.Column(db.String(10), nullable=False)  # MCQ, MSQ, NAT
    question_text = db.Column(db.Text, nullable=False)
    options = db.Column(db.JSON, nullable=True)
    # Answer can be empty when imported without an answer key (kept unverified)
    answer = db.Column(db.String(255), nullable=True)
    explanation = db.Column(db.Text, nullable=True)
    verified = db.Column(db.Boolean, default=False, index=True, nullable=False)
    source = db.Column(db.String(20), default="sample", nullable=False)  # pyq or sample

    topic = db.relationship("Topic", back_populates="questions")


class Quiz(db.Model):
    __tablename__ = "quizzes"

    id = db.Column(db.Integer, primary_key=True)
    user_id = db.Column(db.Integer, db.ForeignKey("users.id"), index=True, nullable=False)
    topic_id = db.Column(db.Integer, db.ForeignKey("topics.id"), index=True, nullable=True)
    started_at = db.Column(db.DateTime, default=datetime.utcnow, nullable=False)
    finished_at = db.Column(db.DateTime, nullable=True)
    score = db.Column(db.Float, nullable=True)

    user = db.relationship("User", back_populates="quizzes")
    topic = db.relationship("Topic")
    attempts = db.relationship("Attempt", back_populates="quiz", lazy="dynamic")


class Attempt(db.Model):
    __tablename__ = "attempts"

    id = db.Column(db.Integer, primary_key=True)
    quiz_id = db.Column(db.Integer, db.ForeignKey("quizzes.id"), index=True, nullable=False)
    user_id = db.Column(db.Integer, db.ForeignKey("users.id"), index=True, nullable=False)
    question_id = db.Column(db.Integer, db.ForeignKey("questions.id"), index=True, nullable=False)
    selected_answer = db.Column(db.String(255), nullable=True)
    correct = db.Column(db.Boolean, default=False, nullable=False)
    marks_awarded = db.Column(db.Float, default=0.0, nullable=False)
    time_taken_sec = db.Column(db.Integer, default=0, nullable=False)
    timestamp = db.Column(db.DateTime, default=datetime.utcnow, nullable=False)

    quiz = db.relationship("Quiz", back_populates="attempts")
    user = db.relationship("User")
    question = db.relationship("Question")


class TopicScore(db.Model):
    __tablename__ = "topic_scores"

    user_id = db.Column(db.Integer, db.ForeignKey("users.id"), primary_key=True)
    topic_id = db.Column(db.Integer, db.ForeignKey("topics.id"), primary_key=True, index=True)
    score_percent = db.Column(db.Float, default=0.0, nullable=False)
    # Trend is "up", "down", or "flat"
    trend = db.Column(db.String(10), default="flat", nullable=False)
    weak_flag = db.Column(db.Boolean, default=False, index=True, nullable=False)
    updated_at = db.Column(
        db.DateTime, default=datetime.utcnow, onupdate=datetime.utcnow, nullable=False
    )

    user = db.relationship("User", back_populates="topic_scores")
    topic = db.relationship("Topic")


class StudySession(db.Model):
    __tablename__ = "study_sessions"
    __table_args__ = (
        db.Index("ix_study_sessions_user_date_status", "user_id", "session_date", "status"),
    )

    id = db.Column(db.Integer, primary_key=True)
    user_id = db.Column(db.Integer, db.ForeignKey("users.id"), index=True, nullable=False)
    topic_id = db.Column(db.Integer, db.ForeignKey("topics.id"), index=True, nullable=False)
    session_date = db.Column(db.Date, index=True, nullable=False)
    duration_min = db.Column(db.Integer, nullable=False)
    # Status: "planned", "completed", "postponed", "skipped", or "missed"
    status = db.Column(db.String(20), default="planned", index=True, nullable=False)
    created_at = db.Column(db.DateTime, default=datetime.utcnow, nullable=False)

    user = db.relationship("User", back_populates="study_sessions")
    topic = db.relationship("Topic")


class Setting(db.Model):
    __tablename__ = "settings"

    key = db.Column(db.String(64), primary_key=True)
    value = db.Column(db.String(255), nullable=False)
