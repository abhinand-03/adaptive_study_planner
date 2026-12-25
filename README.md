# Competitive Exam Prep — Adaptive Study Rooms Database (PostgreSQL)

Database layer only, implemented strictly from [schema.mmd](docs/schema.mmd) using **PostgreSQL 15+** plain SQL migrations (no ORM lock-in).

> **Note on PostgreSQL 15+:** `topics` uses `UNIQUE NULLS NOT DISTINCT (subject_id, parent_topic_id, name)`. All other features use standard PostgreSQL 13+ built-ins (`gen_random_uuid()`, PL/pgSQL, deferred constraint triggers).

---

## Quick Start

```powershell
# 1. Run migrations in order
Get-ChildItem .\migrations\*.sql | Sort-Object Name | ForEach-Object {
    psql $env:DATABASE_URL -v ON_ERROR_STOP=1 -f $_.FullName
}

# 2. Load dummy data (2 students, 2 exams, Aarav with 2 active rooms, 20 questions)
psql $env:DATABASE_URL -v ON_ERROR_STOP=1 -f .\seeds\001_dummy_data.sql

# 3. Run test suites (all execute inside BEGIN ... ROLLBACK)
psql $env:DATABASE_URL -v ON_ERROR_STOP=1 -f .\tests\01_constraint_and_isolation_tests.sql
psql $env:DATABASE_URL -v ON_ERROR_STOP=1 -f .\tests\02_scoring_and_versioning_tests.sql
psql $env:DATABASE_URL -v ON_ERROR_STOP=1 -f .\tests\03_rls_isolation_tests.sql
```

---

## Row-Level Security (RLS) & Auth Contract

Migration `010_rls_room_isolation.sql` enforces private student rooms at the PostgreSQL layer using `current_student_id()` (reads `app.current_student_id`, **fails closed** to `NULL` = 0 rows if unset). Both `app_client_ro` and `app_backend_rw` are explicitly set to `NOBYPASSRLS` and must not own the tables.

- **Register (pre-login):** `SELECT * FROM register_student($1, $2, $3, $4, $5, $6);` (`app_backend_rw` only; never returns `password_hash`).
- **Login (pre-login):** `SELECT * FROM get_student_for_login($1);` (`app_backend_rw` only; verify password hash in your backend, then issue a stateless JWT — no session table required unless you later adopt server-side DB sessions).
- **Every authenticated request:**
  ```sql
  BEGIN;
  SET LOCAL ROLE app_backend_rw; -- or connect directly as a NOBYPASSRLS login role in app_backend_rw
  SET LOCAL app.current_student_id = '<logged-in-student-uuid>';
  -- Run room/task/quiz/mastery queries here...
  COMMIT;
  ```
- **Protected views & functions:** `v_student_profiles` uses `security_invoker = true`; `v_active_quiz_questions` and `v_attempt_review` filter directly on `sr.student_id = current_student_id()`; `score_attempt()` and `update_mastery_from_attempt()` reject attempts owned by another student.

---

## Folder Structure

| Path | Description |
| --- | --- |
| `docs/schema.mmd` | Source-of-truth ER diagram (20 core tables). |
| `migrations/001`–`009` | Plain SQL migrations (adds only `schema_migrations`, `mastery_thresholds`, and `app_settings` as config/tracking tables). |
| `seeds/001_dummy_data.sql` | Dummy data: 2 students, 2 exams (`GATE-CS`, `JEE-MAIN`), 3 rooms (Aarav has 2 active rooms), 20 questions (`10 MCQ`, `5 MSQ`, `5 NAT`). |
| `queries/01`–`07` | Reference SQL queries for every app workflow. |
| `tests/01`–`02` | Constraint, room-isolation, scoring, security, and append-only versioning tests. |

---

## Guide for the Frontend Teammate

> **Security Rule:** Client-facing APIs must **never** return `students.password_hash`, `question_options.is_correct`, `question_versions.nat_min`, `question_versions.nat_max`, or `question_versions.explanation` before submission. Use the safe views below and filter every room query by the logged-in `student_id`.

### Safe Views

| View | When to Use | Exposes |
| --- | --- | --- |
| `v_student_profiles` | Account/profile screens | `student_id`, `full_name`, `email`, `college`, `branch`, `graduation_year`, `created_at` (no `password_hash`). |
| `v_question_bank` | Browsing latest active questions | Latest `version_no` + JSON `options` array (no `is_correct`, `nat_min`, `nat_max`, or `explanation`). |
| `v_active_quiz_questions` | Taking a quiz | Pinned question versions for `quiz_id` + JSON `options` array (no answers/explanations). |
| `v_attempt_review` | Post-submission review screen | Full answer key, `selected_option_ids`, `correct_option_ids`, `nat_min`, `nat_max`, `is_correct`, `marks_awarded`, `explanation` — returns **0 rows** until `submitted_at IS NOT NULL`. |

### Tables Summary (Exact `schema.mmd` Schema + 2 Config Tables)

- **Users & Catalog**
  - `students`: Registration details (`password_hash` stores Argon2id/bcrypt/scrypt/PBKDF2 hashes only).
  - `exams`: Competitive exams (`GATE-CS`, `JEE-MAIN`, etc.).
  - `subjects` & `exam_subjects`: Which subjects belong to which exam (shared subjects like `MATH` are allowed).
  - `topics`: Subject syllabus topics, with optional `parent_topic_id` for subtopics.
- **Private Study Rooms**
  - `study_rooms`: A student can own **multiple active rooms** at once (`exam_id`, `room_name`, `exam_date`, `daily_study_hours` in `(0, 24]`, `status`).
  - `room_subjects`: Trigger enforces every chosen subject belongs to the room's `exam_id`.
- **Versioned Question Bank**
  - `questions`: Stable question identity (`topic_id`, `exam_id` identifying the exam whose marking applies, `source_paper`, `exam_year`, `question_number`, `is_active`). Trigger enforces `(exam_id, topic's subject_id)` exists in `exam_subjects` and quizzes only pull questions matching the room's `exam_id`.
  - `question_versions`: Append-only versions with `UNIQUE (question_id, version_no)`. Holds exam-specific `marks` and `negative_marks` (stored as positive magnitude subtracted when wrong), `difficulty`, `nat_min`/`nat_max` (`nat_min <= nat_max`), and `explanation`.
  - `question_options`: `A`–`D` choices with `is_correct` (locked from `app_client_ro`).
- **Quizzes & Attempts**
  - `quizzes`: `diagnostic` (`timetable_id IS NULL`), `daily`, or `weekly` (`timetable_id IS NOT NULL`, verified same room).
  - `quiz_questions`: Pinned `version_id`s with `UNIQUE (quiz_id, position)`.
  - `quiz_attempts`: `submitted_at` stays `NULL` until `score_attempt()` grades it; `score` may be negative.
  - `attempt_answers`: `UNIQUE (attempt_id, version_id)`. Trigger rejects wrong-quiz versions and locks submitted rows.
  - `answer_options`: Trigger verifies `option_id` belongs to the exact `version_id` being answered (max 1 for `MCQ`, 0 for `NAT`).
- **Timetables & Tasks**
  - `timetables`: Append-only weekly plans with `UNIQUE (room_id, version_no)`, `UNIQUE (based_on_summary_id)` (1:1 with `weekly_summaries`, multiple `NULL`s allowed for first plans), and max 1 `active` timetable per room. Use `create_next_timetable_version(...)` to archive old plans and create the next version.
  - `study_tasks`: Daily tasks (`learn` or `revise`, `planned_minutes`, `actual_minutes`, `status`). Deferred constraint trigger keeps `SUM(planned_minutes) <= daily_study_hours * 60` per room/day.
- **Room-Isolated Progress & Summaries**
  - `topic_mastery`: Current `(room_id, topic_id)` mastery & level (`weak`/`moderate`/`strong`). Completely isolated per room even for shared subjects like `MATH`.
  - `mastery_history`: Snapshot per `(room_id, topic_id, attempt_id)` produced by `update_mastery_from_attempt()`.
  - `weekly_summaries`: One summary per `timetable_id` (`average_score_percent`, `planned_minutes`, `actual_minutes`, `completion_percent`, `remarks`).
- **Support Config Tables**
  - `mastery_thresholds`: Configurable level bands (`weak < 50%`, `moderate 50–75%`, `strong > 75%`), `time_weight_multiplier`, and `revision_interval_days`.
  - `app_settings`: Stores `mastery.recent_attempt_weight` (`0.30` EWMA default).
  - `schema_migrations`: Applied migration version log.

---

## Core Workflows (`queries/`)

1. [01_create_room.sql](queries/01_create_room.sql) — Create a room and attach exam-scoped subjects.
2. [02_todays_tasks_across_rooms.sql](queries/02_todays_tasks_across_rooms.sql) — Fetch today's tasks across all active rooms for a student.
3. [03_build_quiz.sql](queries/03_build_quiz.sql) — Build diagnostic, daily, or weekly quizzes from room subjects + weak topics.
4. [04_score_attempt.sql](queries/04_score_attempt.sql) — Record answers, grade via `score_attempt()`, and review via `v_attempt_review`.
5. [05_update_mastery.sql](queries/05_update_mastery.sql) — Update room-isolated `topic_mastery` and log `mastery_history`.
6. [06_find_weak_topics.sql](queries/06_find_weak_topics.sql) — List weak topics in a room using `mastery_thresholds`.
7. [07_weekly_summary.sql](queries/07_weekly_summary.sql) — Build `weekly_summaries` and roll forward to the next timetable version.

---

## Scoring & Marking Rules

- Marks and negative marks are read from each pinned `question_versions` row so different exams (e.g. GATE `+1 / -1/3`, `+2 / -2/3` vs. JEE `+4 / -1`) coexist cleanly.
- If `negative_marks = ROUND(marks / 3.0, 4)`, `score_attempt()` uses an exact numerator over `3` so 3 wrong 1-mark MCQs deduct **exact `1.0000`**.
- **MSQ**: Exact set match awards `+marks`; no partial marks.
- **NAT**: `nat_answer BETWEEN nat_min AND nat_max` awards `+marks`.
- **Unanswered**: `0` marks and excluded from mastery percentage updates.
