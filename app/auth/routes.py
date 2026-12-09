from flask import flash, redirect, render_template, request, url_for
from flask_login import current_user, login_required, login_user, logout_user

from app import db
from app.auth import auth_bp
from app.models import User


def _redirect_by_role(user):
    """Send admins to /admin and students to /student."""
    if user.role == "admin":
        return redirect(url_for("admin.dashboard"))
    return redirect(url_for("student.dashboard"))


@auth_bp.route("/login", methods=["GET", "POST"])
def login():
    if current_user.is_authenticated:
        return _redirect_by_role(current_user)

    if request.method == "POST":
        email = request.form.get("email", "").strip().lower()
        password = request.form.get("password", "")

        user = User.query.filter_by(email=email).first()
        if user is None or not user.check_password(password):
            flash("Invalid email or password.", "error")
            return render_template("auth/login.html")

        if not user.is_active:
            flash("Your account is disabled. Please contact an administrator.", "error")
            return render_template("auth/login.html")

        login_user(user)
        return _redirect_by_role(user)

    return render_template("auth/login.html")


@auth_bp.route("/register", methods=["GET", "POST"])
def register():
    if current_user.is_authenticated:
        return _redirect_by_role(current_user)

    if request.method == "POST":
        name = request.form.get("name", "").strip()
        email = request.form.get("email", "").strip().lower()
        password = request.form.get("password", "")
        confirm_password = request.form.get("confirm_password", "")

        if not name or not email or not password:
            flash("Please fill in your name, email, and password.", "error")
            return render_template("auth/register.html")

        if len(password) < 6:
            flash("Password must be at least 6 characters long.", "error")
            return render_template("auth/register.html")

        if password != confirm_password:
            flash("Passwords do not match.", "error")
            return render_template("auth/register.html")

        existing = User.query.filter_by(email=email).first()
        if existing is not None:
            flash("An account with that email already exists.", "error")
            return render_template("auth/register.html")

        # Public registration always creates a student account (never an admin)
        student = User()
        student.name = name
        student.email = email
        student.role = "student"
        student.is_active = True
        student.set_password(password)
        db.session.add(student)
        db.session.commit()

        login_user(student)
        flash("Welcome! Your student account is ready.", "success")
        return redirect(url_for("student.dashboard"))

    return render_template("auth/register.html")


@auth_bp.route("/logout", methods=["POST"])
@login_required
def logout():
    logout_user()
    flash("You have been logged out.", "success")
    return redirect(url_for("auth.login"))
