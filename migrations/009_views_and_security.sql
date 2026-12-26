-- =============================================================================
-- Migration 009: Client-Safe Views, Column-Level Privileges & DB Roles
-- Keeps schema.mmd columns verbatim while guaranteeing password_hash,
-- is_correct, nat_min, nat_max, and explanation are NEVER exposed before submit.
-- =============================================================================

BEGIN;

-- 1. Safe student profile view (excludes password_hash).
CREATE OR REPLACE VIEW v_student_profiles AS
SELECT
    student_id,
    full_name,
    email,
    college,
    branch,
    graduation_year,
    created_at
FROM students;

-- 2. Latest active question bank view (excludes is_correct, nat_min, nat_max, explanation).
CREATE OR REPLACE VIEW v_question_bank AS
SELECT
    q.question_id,
    qv.version_id,
    qv.version_no,
    q.exam_id,
    q.topic_id,
    t.subject_id,
    t.name AS topic_name,
    q.source_paper,
    q.exam_year,
    q.question_number,
    qv.question_type,
    qv.question_text,
    qv.image_path,
    qv.marks,
    qv.negative_marks,
    qv.difficulty,
    COALESCE(
        (
            SELECT jsonb_agg(
                jsonb_build_object(
                    'option_id', qo.option_id,
                    'label', qo.label,
                    'option_text', qo.option_text,
                    'image_path', qo.image_path
                )
                ORDER BY qo.label
            )
            FROM question_options qo
            WHERE qo.version_id = qv.version_id
        ),
        '[]'::jsonb
    ) AS options
FROM questions q
JOIN LATERAL (
    SELECT qv2.*
    FROM question_versions qv2
    WHERE qv2.question_id = q.question_id
    ORDER BY qv2.version_no DESC
    LIMIT 1
) qv ON true
JOIN topics t ON t.topic_id = q.topic_id
WHERE q.is_active = true;

-- 3. Active quiz taking view (never exposes is_correct, nat_min, nat_max, or explanation).
CREATE OR REPLACE VIEW v_active_quiz_questions AS
SELECT
    qq.quiz_id,
    qq.position,
    qq.version_id,
    qv.question_id,
    q.exam_id,
    q.topic_id,
    t.name AS topic_name,
    qv.question_type,
    qv.question_text,
    qv.image_path,
    qv.marks,
    qv.negative_marks,
    qv.difficulty,
    COALESCE(
        (
            SELECT jsonb_agg(
                jsonb_build_object(
                    'option_id', qo.option_id,
                    'label', qo.label,
                    'option_text', qo.option_text,
                    'image_path', qo.image_path
                )
                ORDER BY qo.label
            )
            FROM question_options qo
            WHERE qo.version_id = qv.version_id
        ),
        '[]'::jsonb
    ) AS options
FROM quiz_questions qq
JOIN question_versions qv ON qv.version_id = qq.version_id
JOIN questions q ON q.question_id = qv.question_id
JOIN topics t ON t.topic_id = q.topic_id;

-- 4. Post-submission review view: returns 0 rows until submitted_at IS NOT NULL.
CREATE OR REPLACE VIEW v_attempt_review AS
SELECT
    qa.attempt_id,
    qa.quiz_id,
    qz.room_id,
    sr.student_id,
    qa.submitted_at,
    qq.position,
    qq.version_id,
    qv.question_type,
    qv.question_text,
    qv.image_path,
    qv.marks,
    qv.negative_marks,
    aa.nat_answer,
    aa.is_correct,
    aa.marks_awarded,
    aa.time_spent_seconds,
    COALESCE(
        (
            SELECT jsonb_agg(ao.option_id ORDER BY qo.label)
            FROM answer_options ao
            JOIN question_options qo ON qo.option_id = ao.option_id
            WHERE ao.answer_id = aa.answer_id
        ),
        '[]'::jsonb
    ) AS selected_option_ids,
    COALESCE(
        (
            SELECT jsonb_agg(qo.option_id ORDER BY qo.label)
            FROM question_options qo
            WHERE qo.version_id = qv.version_id
              AND qo.is_correct = true
        ),
        '[]'::jsonb
    ) AS correct_option_ids,
    qv.nat_min,
    qv.nat_max,
    qv.explanation
FROM quiz_attempts qa
JOIN quizzes qz ON qz.quiz_id = qa.quiz_id
JOIN study_rooms sr ON sr.room_id = qz.room_id
JOIN quiz_questions qq ON qq.quiz_id = qa.quiz_id
JOIN question_versions qv ON qv.version_id = qq.version_id
LEFT JOIN attempt_answers aa
       ON aa.attempt_id = qa.attempt_id
      AND aa.version_id = qq.version_id
WHERE qa.submitted_at IS NOT NULL;

-- 5. Least-privilege roles (created idempotently)
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'app_client_ro') THEN
        CREATE ROLE app_client_ro NOLOGIN;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'app_backend_rw') THEN
        CREATE ROLE app_backend_rw NOLOGIN;
    END IF;
END;
$$;

-- Revoke broad access to tables holding secrets / answer keys.
REVOKE ALL ON students, question_versions, question_options FROM PUBLIC, app_client_ro;

GRANT USAGE ON SCHEMA public TO app_client_ro;

-- Safe views
GRANT SELECT ON
    v_student_profiles,
    v_question_bank,
    v_active_quiz_questions,
    v_attempt_review,
    exams,
    subjects,
    exam_subjects,
    topics,
    mastery_thresholds,
    app_settings,
    study_rooms,
    room_subjects,
    quizzes,
    quiz_attempts,
    timetables,
    study_tasks,
    topic_mastery,
    mastery_history,
    weekly_summaries
TO app_client_ro;

-- Column-level safe grants (explicitly excluding password_hash, is_correct, nat_min, nat_max, explanation).
GRANT SELECT (student_id, full_name, email, college, branch, graduation_year, created_at)
    ON students TO app_client_ro;

GRANT SELECT (version_id, question_id, version_no, question_type, question_text, image_path, marks, negative_marks, difficulty, created_at)
    ON question_versions TO app_client_ro;

GRANT SELECT (option_id, version_id, label, option_text, image_path)
    ON question_options TO app_client_ro;

-- Trusted backend service role
GRANT USAGE ON SCHEMA public TO app_backend_rw;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public TO app_backend_rw;
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO app_backend_rw;
GRANT EXECUTE ON FUNCTION
    resolve_mastery_level(NUMERIC),
    score_attempt(UUID, TIMESTAMPTZ),
    update_mastery_from_attempt(UUID, NUMERIC),
    create_next_timetable_version(UUID, DATE, DATE, TEXT, UUID)
TO app_backend_rw;

REVOKE EXECUTE ON FUNCTION score_attempt(UUID, TIMESTAMPTZ) FROM PUBLIC, app_client_ro;

INSERT INTO schema_migrations (version, description)
VALUES ('009', 'Client-safe views, column-level security, and DB roles')
ON CONFLICT (version) DO NOTHING;

COMMIT;
