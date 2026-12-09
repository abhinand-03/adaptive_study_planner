import os
import sys

# Allow running `python scripts/seed_admin.py` directly from the project root
sys.path.insert(0, os.path.abspath(os.path.join(os.path.dirname(__file__), "..")))

from app import create_app, db
from app.models import User


def seed_admin():
    """Create the initial admin account using ADMIN_EMAIL and ADMIN_PASSWORD from .env."""
    admin_name = os.getenv("ADMIN_NAME", "Admin").strip() or "Admin"
    admin_email = os.getenv("ADMIN_EMAIL", "").strip().lower()
    admin_password = os.getenv("ADMIN_PASSWORD", "")

    if not admin_email:
        print("Error: ADMIN_EMAIL is not set in .env.")
        return 1

    if not admin_password or admin_password == "replace-with-a-strong-admin-password":
        print("Error: Please set a real ADMIN_PASSWORD in .env before running seed_admin.py.")
        return 1

    app = create_app()
    with app.app_context():
        existing = User.query.filter_by(email=admin_email).first()
        if existing is not None:
            print(f"Admin account already exists for {admin_email}. Nothing changed.")
            return 0

        admin_user = User(
            name=admin_name,
            email=admin_email,
            role="admin",
            is_active=True,
        )
        admin_user.set_password(admin_password)
        db.session.add(admin_user)
        db.session.commit()
        print(f"Created admin account for {admin_email}.")
        return 0


if __name__ == "__main__":
    raise SystemExit(seed_admin())
