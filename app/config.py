import os
from urllib.parse import quote_plus
from dotenv import load_dotenv

# Load settings from .env into environment variables
load_dotenv()


class Config:
    """Application settings loaded from .env."""

    # Secret key used by Flask sessions and CSRF protection (set in .env)
    SECRET_KEY = os.getenv("SECRET_KEY")

    # Build the MySQL connection string safely (handles special characters in password)
    MYSQL_HOST = os.getenv("MYSQL_HOST", "localhost")
    MYSQL_PORT = os.getenv("MYSQL_PORT", "3306")
    MYSQL_USER = os.getenv("MYSQL_USER", "root")
    MYSQL_PASSWORD = os.getenv("MYSQL_PASSWORD", "")
    MYSQL_DATABASE = os.getenv("MYSQL_DATABASE", "gate_planner")

    _encoded_user = quote_plus(MYSQL_USER)
    _encoded_password = quote_plus(MYSQL_PASSWORD)
    SQLALCHEMY_DATABASE_URI = (
        f"mysql+pymysql://{_encoded_user}:{_encoded_password}"
        f"@{MYSQL_HOST}:{MYSQL_PORT}/{MYSQL_DATABASE}?charset=utf8mb4"
    )
    SQLALCHEMY_TRACK_MODIFICATIONS = False
