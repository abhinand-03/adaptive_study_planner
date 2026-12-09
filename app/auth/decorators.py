from functools import wraps
from flask import abort
from flask_login import current_user

from app import login_manager


def admin_required(view_func):
    """Allow access only to logged-in users with role == 'admin'."""
    @wraps(view_func)
    def wrapped_view(*args, **kwargs):
        if not current_user.is_authenticated:
            return login_manager.unauthorized()
        if current_user.role != "admin":
            abort(403)
        return view_func(*args, **kwargs)

    return wrapped_view


def student_required(view_func):
    """Allow access only to logged-in users with role == 'student'."""
    @wraps(view_func)
    def wrapped_view(*args, **kwargs):
        if not current_user.is_authenticated:
            return login_manager.unauthorized()
        if current_user.role != "student":
            abort(403)
        return view_func(*args, **kwargs)

    return wrapped_view
