# Adaptive Study Planner with Learning-Gap Detection (GATE CSE)

A Flask + MySQL web app for GATE CSE students to set their exam date and daily hours, verify their syllabus, take GATE-style topic quizzes, detect weak topics, generate a daily study timetable, and automatically reschedule missed or postponed sessions.

## Prerequisites

- Python 3.10+
- MySQL server (for example via **XAMPP Control Panel** -> start **MySQL**)

## Fresh Machine Setup

### 1. Create the MySQL database

Open phpMyAdmin (`http://localhost/phpmyadmin`) or the MySQL shell and run:

```sql
CREATE DATABASE gate_planner CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
```

### 2. Create a virtual environment and install packages

Open PowerShell in the project folder (`C:\xampp\htdocs\ADS`) and run:

```powershell
python -m venv venv
.\venv\Scripts\Activate.ps1
pip install -r requirements.txt
```

### 3. Configure `.env`

Copy `.env.example` to `.env`, then open `.env` and set a random `SECRET_KEY`, your MySQL credentials (`MYSQL_HOST`, `MYSQL_PORT`, `MYSQL_USER`, `MYSQL_PASSWORD`, `MYSQL_DATABASE`), and `ADMIN_EMAIL` / `ADMIN_PASSWORD`:

```powershell
Copy-Item .env.example .env
```

### 4. Apply database migrations

If the `migrations/` folder already exists in the project, run:

```powershell
flask db upgrade
```

*(If `migrations/` does not exist yet on a clean copy, run `flask db init`, then `flask db migrate -m "Initial tables"`, then `flask db upgrade`.)*

### 5. Run the three seed scripts

All three scripts are safe to run more than once (no duplicates):

```powershell
python scripts/seed_admin.py
python scripts/seed_syllabus.py
python scripts/seed_sample_questions.py
```

### 6. Start the web app

```powershell
python run.py
```

Open `http://127.0.0.1:5000/` in your browser.

## Quick Verification Checklist

1. **Admin flow (`/admin`)**: Log in with `ADMIN_EMAIL` and `ADMIN_PASSWORD`. Add a topic under **Topics**, add a question without an answer key under **Questions**, and confirm it appears under the **Needs Answer Key** filter as **Unverified**.
2. **Student profile & quiz (`/student`)**: Register a new student account, set your exam date and daily hours under **Profile**, confirm your syllabus under **Syllabus**, take a quiz under **Quiz**, and check **Weak Topics** and **Progress**.
3. **Timetable & rescheduling (`/student/timetable`)**: Open **Timetable**, mark a session **Postpone**, reload the page, and confirm the session moves to a future date while **Completed** sessions stay locked.
4. **Role security**: While logged in as a student, try opening `http://127.0.0.1:5000/admin/` — it must show **403 Access Denied**.

## Admin Question CSV Import

On `/admin/questions`, admins can upload a UTF-8 `.csv` file with these columns:

- **Required columns:** `subject`, `topic`, `marks` (`1` or `2`), `qtype` (`MCQ`, `MSQ`, or `NAT`), `question_text`
- **Optional columns:** `year`, `option_a`, `option_b`, `option_c`, `option_d`, `answer`, `explanation`, `source` (`pyq` or `sample`), `verified` (`true` or `false`)

Notes:
- Missing subjects or topics are created automatically with default estimates.
- Any row without an `answer` is always saved with `verified = false` and never appears in student quizzes until an admin adds an answer key and marks it verified.

## Project Areas

- `app/templates/`, `app/static/` — Frontend and dashboards
- `app/auth/`, `app/admin/`, `app/models.py` — Backend, auth, admin
- `scripts/` — Seed and local data scripts
- `app/services/` — Gap detection, prioritizer, scheduler, rescheduler
