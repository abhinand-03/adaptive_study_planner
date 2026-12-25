-- =============================================================================
-- Migration 010: Row-Level Security (RLS) for Student & Study Room Isolation
--
-- Requirements:
--   - Logged-in student ID is set per transaction by the backend:
--       SET LOCAL app.current_student_id = '<student_uuid>';
--   - Fail-closed: when unset or blank, current_student_id() returns NULL and
--     every student/room-owned table returns 0 rows / blocks all writes.
--   - Application roles (app_client_ro, app_backend_rw) MUST be NOBYPASSRLS and
--     must NOT own these tables.
--   - No existing tables are dropped and no data is deleted.
-- =============================================================================

BEGIN;

-- -----------------------------------------------------------------------------
-- 1. Session-scoped current student helper (fail-closed)
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION current_student_id()
RETURNS UUID
LANGUAGE sql
STABLE
AS $$
    SELECT NULLIF(current_setting('app.current_student_id', true), '')::uuid;
$$;

COMMENT ON FUNCTION current_student_id() IS
    'Returns the authenticated student UUID from app.current_student_id, or NULL (fail-closed) when unset.';

-- -----------------------------------------------------------------------------
-- 2. Ensure application database roles never bypass RLS
-- -----------------------------------------------------------------------------
ALTER ROLE app_client_ro NOBYPASSRLS;
ALTER ROLE app_backend_rw NOBYPASSRLS;

-- -----------------------------------------------------------------------------
-- 3. Pre-login auth helper functions (SECURITY DEFINER, owner-scoped)
--    students has ENABLE ROW LEVEL SECURITY (without FORCE) so ONLY these two
--    narrow owner functions can register/lookup by email before login, while
--    app_backend_rw and app_client_ro are strictly locked to their own row.
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION register_student(
    p_full_name       TEXT,
    p_email           TEXT,
    p_password_hash   TEXT,
    p_college         TEXT    DEFAULT NULL,
    p_branch          TEXT    DEFAULT NULL,
    p_graduation_year INTEGER DEFAULT NULL
)
RETURNS TABLE (
    student_id      UUID,
    full_name       TEXT,
    email           TEXT,
    college         TEXT,
    branch          TEXT,
    graduation_year INTEGER,
    created_at      TIMESTAMPTZ
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
    RETURN QUERY
    INSERT INTO students (
        full_name, email, password_hash, college, branch, graduation_year
    )
    VALUES (
        btrim(p_full_name),
        lower(btrim(p_email)),
        p_password_hash,
        p_college,
        p_branch,
        p_graduation_year
    )
    RETURNING
        students.student_id,
        students.full_name,
        students.email,
        students.college,
        students.branch,
        students.graduation_year,
        students.created_at;
END;
$$;

CREATE OR REPLACE FUNCTION get_student_for_login(p_email TEXT)
RETURNS TABLE (
    student_id    UUID,
    full_name     TEXT,
    email         TEXT,
    password_hash TEXT
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
    SELECT s.student_id, s.full_name, s.email, s.password_hash
    FROM students s
    WHERE s.email = lower(btrim(p_email));
$$;

REVOKE EXECUTE ON FUNCTION register_student(TEXT, TEXT, TEXT, TEXT, TEXT, INTEGER) FROM PUBLIC, app_client_ro;
REVOKE EXECUTE ON FUNCTION get_student_for_login(TEXT) FROM PUBLIC, app_client_ro;
GRANT EXECUTE ON FUNCTION register_student(TEXT, TEXT, TEXT, TEXT, TEXT, INTEGER) TO app_backend_rw;
GRANT EXECUTE ON FUNCTION get_student_for_login(TEXT) TO app_backend_rw;
GRANT EXECUTE ON FUNCTION current_student_id() TO app_client_ro, app_backend_rw;

-- -----------------------------------------------------------------------------
-- 4. Enable RLS on students (non-FORCE so pre-login SECURITY DEFINER helpers
--    work cleanly; app_backend_rw / app_client_ro are non-owners and cannot bypass)
-- -----------------------------------------------------------------------------
ALTER TABLE students ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS rls_students_owner ON students;
CREATE POLICY rls_students_owner
    ON students
    FOR ALL
    USING (student_id = current_student_id())
    WITH CHECK (student_id = current_student_id());

-- -----------------------------------------------------------------------------
-- 5. Enable + FORCE RLS on all 12 room-owned tables
-- -----------------------------------------------------------------------------
ALTER TABLE study_rooms      ENABLE ROW LEVEL SECURITY;
ALTER TABLE study_rooms      FORCE ROW LEVEL SECURITY;
ALTER TABLE room_subjects    ENABLE ROW LEVEL SECURITY;
ALTER TABLE room_subjects    FORCE ROW LEVEL SECURITY;
ALTER TABLE timetables       ENABLE ROW LEVEL SECURITY;
ALTER TABLE timetables       FORCE ROW LEVEL SECURITY;
ALTER TABLE study_tasks      ENABLE ROW LEVEL SECURITY;
ALTER TABLE study_tasks      FORCE ROW LEVEL SECURITY;
ALTER TABLE weekly_summaries ENABLE ROW LEVEL SECURITY;
ALTER TABLE weekly_summaries FORCE ROW LEVEL SECURITY;
ALTER TABLE quizzes          ENABLE ROW LEVEL SECURITY;
ALTER TABLE quizzes          FORCE ROW LEVEL SECURITY;
ALTER TABLE quiz_questions   ENABLE ROW LEVEL SECURITY;
ALTER TABLE quiz_questions   FORCE ROW LEVEL SECURITY;
ALTER TABLE quiz_attempts    ENABLE ROW LEVEL SECURITY;
ALTER TABLE quiz_attempts    FORCE ROW LEVEL SECURITY;
ALTER TABLE attempt_answers  ENABLE ROW LEVEL SECURITY;
ALTER TABLE attempt_answers  FORCE ROW LEVEL SECURITY;
ALTER TABLE answer_options   ENABLE ROW LEVEL SECURITY;
ALTER TABLE answer_options   FORCE ROW LEVEL SECURITY;
ALTER TABLE topic_mastery    ENABLE ROW LEVEL SECURITY;
ALTER TABLE topic_mastery    FORCE ROW LEVEL SECURITY;
ALTER TABLE mastery_history  ENABLE ROW LEVEL SECURITY;
ALTER TABLE mastery_history  FORCE ROW LEVEL SECURITY;

-- study_rooms
DROP POLICY IF EXISTS rls_study_rooms_owner ON study_rooms;
CREATE POLICY rls_study_rooms_owner
    ON study_rooms
    FOR ALL
    USING (student_id = current_student_id())
    WITH CHECK (student_id = current_student_id());

-- room_subjects
DROP POLICY IF EXISTS rls_room_subjects_owner ON room_subjects;
CREATE POLICY rls_room_subjects_owner
    ON room_subjects
    FOR ALL
    USING (
        EXISTS (
            SELECT 1 FROM study_rooms sr
            WHERE sr.room_id = room_subjects.room_id
              AND sr.student_id = current_student_id()
        )
    )
    WITH CHECK (
        EXISTS (
            SELECT 1 FROM study_rooms sr
            WHERE sr.room_id = room_subjects.room_id
              AND sr.student_id = current_student_id()
        )
    );

-- timetables
DROP POLICY IF EXISTS rls_timetables_owner ON timetables;
CREATE POLICY rls_timetables_owner
    ON timetables
    FOR ALL
    USING (
        EXISTS (
            SELECT 1 FROM study_rooms sr
            WHERE sr.room_id = timetables.room_id
              AND sr.student_id = current_student_id()
        )
    )
    WITH CHECK (
        EXISTS (
            SELECT 1 FROM study_rooms sr
            WHERE sr.room_id = timetables.room_id
              AND sr.student_id = current_student_id()
        )
    );

-- study_tasks
DROP POLICY IF EXISTS rls_study_tasks_owner ON study_tasks;
CREATE POLICY rls_study_tasks_owner
    ON study_tasks
    FOR ALL
    USING (
        EXISTS (
            SELECT 1
            FROM timetables tt
            JOIN study_rooms sr ON sr.room_id = tt.room_id
            WHERE tt.timetable_id = study_tasks.timetable_id
              AND sr.student_id = current_student_id()
        )
    )
    WITH CHECK (
        EXISTS (
            SELECT 1
            FROM timetables tt
            JOIN study_rooms sr ON sr.room_id = tt.room_id
            WHERE tt.timetable_id = study_tasks.timetable_id
              AND sr.student_id = current_student_id()
        )
    );

-- weekly_summaries
DROP POLICY IF EXISTS rls_weekly_summaries_owner ON weekly_summaries;
CREATE POLICY rls_weekly_summaries_owner
    ON weekly_summaries
    FOR ALL
    USING (
        EXISTS (
            SELECT 1
            FROM timetables tt
            JOIN study_rooms sr ON sr.room_id = tt.room_id
            WHERE tt.timetable_id = weekly_summaries.timetable_id
              AND sr.student_id = current_student_id()
        )
    )
    WITH CHECK (
        EXISTS (
            SELECT 1
            FROM timetables tt
            JOIN study_rooms sr ON sr.room_id = tt.room_id
            WHERE tt.timetable_id = weekly_summaries.timetable_id
              AND sr.student_id = current_student_id()
        )
    );

-- quizzes
DROP POLICY IF EXISTS rls_quizzes_owner ON quizzes;
CREATE POLICY rls_quizzes_owner
    ON quizzes
    FOR ALL
    USING (
        EXISTS (
            SELECT 1 FROM study_rooms sr
            WHERE sr.room_id = quizzes.room_id
              AND sr.student_id = current_student_id()
        )
    )
    WITH CHECK (
        EXISTS (
            SELECT 1 FROM study_rooms sr
            WHERE sr.room_id = quizzes.room_id
              AND sr.student_id = current_student_id()
        )
    );

-- quiz_questions
DROP POLICY IF EXISTS rls_quiz_questions_owner ON quiz_questions;
CREATE POLICY rls_quiz_questions_owner
    ON quiz_questions
    FOR ALL
    USING (
        EXISTS (
            SELECT 1
            FROM quizzes qz
            JOIN study_rooms sr ON sr.room_id = qz.room_id
            WHERE qz.quiz_id = quiz_questions.quiz_id
              AND sr.student_id = current_student_id()
        )
    )
    WITH CHECK (
        EXISTS (
            SELECT 1
            FROM quizzes qz
            JOIN study_rooms sr ON sr.room_id = qz.room_id
            WHERE qz.quiz_id = quiz_questions.quiz_id
              AND sr.student_id = current_student_id()
        )
    );

-- quiz_attempts
DROP POLICY IF EXISTS rls_quiz_attempts_owner ON quiz_attempts;
CREATE POLICY rls_quiz_attempts_owner
    ON quiz_attempts
    FOR ALL
    USING (
        EXISTS (
            SELECT 1
            FROM quizzes qz
            JOIN study_rooms sr ON sr.room_id = qz.room_id
            WHERE qz.quiz_id = quiz_attempts.quiz_id
              AND sr.student_id = current_student_id()
        )
    )
    WITH CHECK (
        EXISTS (
            SELECT 1
            FROM quizzes qz
            JOIN study_rooms sr ON sr.room_id = qz.room_id
            WHERE qz.quiz_id = quiz_attempts.quiz_id
              AND sr.student_id = current_student_id()
        )
    );

-- attempt_answers
DROP POLICY IF EXISTS rls_attempt_answers_owner ON attempt_answers;
CREATE POLICY rls_attempt_answers_owner
    ON attempt_answers
    FOR ALL
    USING (
        EXISTS (
            SELECT 1
            FROM quiz_attempts qa
            JOIN quizzes qz ON qz.quiz_id = qa.quiz_id
            JOIN study_rooms sr ON sr.room_id = qz.room_id
            WHERE qa.attempt_id = attempt_answers.attempt_id
              AND sr.student_id = current_student_id()
        )
    )
    WITH CHECK (
        EXISTS (
            SELECT 1
            FROM quiz_attempts qa
            JOIN quizzes qz ON qz.quiz_id = qa.quiz_id
            JOIN study_rooms sr ON sr.room_id = qz.room_id
            WHERE qa.attempt_id = attempt_answers.attempt_id
              AND sr.student_id = current_student_id()
        )
    );

-- answer_options
DROP POLICY IF EXISTS rls_answer_options_owner ON answer_options;
CREATE POLICY rls_answer_options_owner
    ON answer_options
    FOR ALL
    USING (
        EXISTS (
            SELECT 1
            FROM attempt_answers aa
            JOIN quiz_attempts qa ON qa.attempt_id = aa.attempt_id
            JOIN quizzes qz ON qz.quiz_id = qa.quiz_id
            JOIN study_rooms sr ON sr.room_id = qz.room_id
            WHERE aa.answer_id = answer_options.answer_id
              AND sr.student_id = current_student_id()
        )
    )
    WITH CHECK (
        EXISTS (
            SELECT 1
            FROM attempt_answers aa
            JOIN quiz_attempts qa ON qa.attempt_id = aa.attempt_id
            JOIN quizzes qz ON qz.quiz_id = qa.quiz_id
            JOIN study_rooms sr ON sr.room_id = qz.room_id
            WHERE aa.answer_id = answer_options.answer_id
              AND sr.student_id = current_student_id()
        )
    );

-- topic_mastery
DROP POLICY IF EXISTS rls_topic_mastery_owner ON topic_mastery;
CREATE POLICY rls_topic_mastery_owner
    ON topic_mastery
    FOR ALL
    USING (
        EXISTS (
            SELECT 1 FROM study_rooms sr
            WHERE sr.room_id = topic_mastery.room_id
              AND sr.student_id = current_student_id()
        )
    )
    WITH CHECK (
        EXISTS (
            SELECT 1 FROM study_rooms sr
            WHERE sr.room_id = topic_mastery.room_id
              AND sr.student_id = current_student_id()
        )
    );

-- mastery_history
DROP POLICY IF EXISTS rls_mastery_history_owner ON mastery_history;
CREATE POLICY rls_mastery_history_owner
    ON mastery_history
    FOR ALL
    USING (
        EXISTS (
            SELECT 1 FROM study_rooms sr
            WHERE sr.room_id = mastery_history.room_id
              AND sr.student_id = current_student_id()
        )
    )
    WITH CHECK (
        EXISTS (
            SELECT 1 FROM study_rooms sr
            WHERE sr.room_id = mastery_history.room_id
              AND sr.student_id = current_student_id()
        )
    );

-- -----------------------------------------------------------------------------
-- 6. Scope views to current_student_id() so views can never bypass RLS
-- -----------------------------------------------------------------------------
CREATE OR REPLACE VIEW v_student_profiles
WITH (security_invoker = true) AS
SELECT
    student_id,
    full_name,
    email,
    college,
    branch,
    graduation_year,
    created_at
FROM students;

-- Keep owner privileges on v_active_quiz_questions / v_attempt_review so column-level
-- hiding of is_correct/nat_min/nat_max/explanation keeps working, AND enforce
-- sr.student_id = current_student_id() directly in WHERE.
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
JOIN quizzes qz ON qz.quiz_id = qq.quiz_id
JOIN study_rooms sr ON sr.room_id = qz.room_id
JOIN question_versions qv ON qv.version_id = qq.version_id
JOIN questions q ON q.question_id = qv.question_id
JOIN topics t ON t.topic_id = q.topic_id
WHERE sr.student_id = current_student_id();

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
WHERE qa.submitted_at IS NOT NULL
  AND sr.student_id = current_student_id();

-- -----------------------------------------------------------------------------
-- 7. Explicit ownership guards inside scoring & mastery functions
--    Prevents Student B from calling score_attempt(student_a_attempt_id).
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION score_attempt(
    p_attempt_id   UUID,
    p_submitted_at TIMESTAMPTZ DEFAULT now()
)
RETURNS TABLE (
    attempt_id         UUID,
    score              NUMERIC(8,4),
    max_score          NUMERIC(8,4),
    time_taken_seconds INTEGER
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
    v_attempt      RECORD;
    v_owner_id     UUID;
    v_q            RECORD;
    v_ans_id       UUID;
    v_nat_ans      NUMERIC(14,6);
    v_answered     BOOLEAN;
    v_correct      BOOLEAN;
    v_pos_total    NUMERIC := 0;
    v_neg_third    NUMERIC := 0;
    v_neg_exact    NUMERIC := 0;
    v_awarded      NUMERIC;
    v_max_score    NUMERIC := 0;
    v_final_score  NUMERIC(8,4);
    v_elapsed      INTEGER;
BEGIN
    SELECT qa.*, sr.student_id AS owner_student_id
    INTO v_attempt
    FROM quiz_attempts qa
    JOIN quizzes qz ON qz.quiz_id = qa.quiz_id
    JOIN study_rooms sr ON sr.room_id = qz.room_id
    WHERE qa.attempt_id = p_attempt_id
    FOR UPDATE OF qa;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'quiz_attempt % not found', p_attempt_id;
    END IF;

    v_owner_id := current_student_id();
    IF v_owner_id IS NOT NULL AND v_attempt.owner_student_id <> v_owner_id THEN
        RAISE EXCEPTION 'Access denied: attempt % does not belong to current student', p_attempt_id
            USING ERRCODE = '42501';
    END IF;

    IF v_attempt.submitted_at IS NOT NULL THEN
        RAISE EXCEPTION 'quiz_attempt % is already submitted', p_attempt_id
            USING ERRCODE = '55000';
    END IF;

    IF p_submitted_at < v_attempt.started_at THEN
        RAISE EXCEPTION 'submitted_at cannot precede started_at';
    END IF;

    PERFORM set_config('app.scoring_in_progress', 'on', true);

    FOR v_q IN
        SELECT
            qv.version_id,
            qv.question_type,
            qv.marks,
            qv.negative_marks,
            qv.nat_min,
            qv.nat_max
        FROM quiz_questions qq
        JOIN question_versions qv ON qv.version_id = qq.version_id
        WHERE qq.quiz_id = v_attempt.quiz_id
        ORDER BY qq.position
    LOOP
        v_max_score := v_max_score + v_q.marks;

        INSERT INTO attempt_answers (attempt_id, version_id)
        VALUES (p_attempt_id, v_q.version_id)
        ON CONFLICT (attempt_id, version_id) DO NOTHING;

        SELECT aa.answer_id, aa.nat_answer
        INTO v_ans_id, v_nat_ans
        FROM attempt_answers aa
        WHERE aa.attempt_id = p_attempt_id
          AND aa.version_id = v_q.version_id;

        IF v_q.question_type = 'NAT' THEN
            v_answered := (v_nat_ans IS NOT NULL);
            IF NOT v_answered THEN
                v_correct := NULL;
                v_awarded := 0;
            ELSIF v_nat_ans BETWEEN v_q.nat_min AND v_q.nat_max THEN
                v_correct := true;
                v_awarded := v_q.marks;
            ELSE
                v_correct := false;
                v_awarded := -v_q.negative_marks;
            END IF;
        ELSE
            SELECT EXISTS (
                SELECT 1 FROM answer_options ao WHERE ao.answer_id = v_ans_id
            ) INTO v_answered;

            IF NOT v_answered THEN
                v_correct := NULL;
                v_awarded := 0;
            ELSE
                SELECT NOT EXISTS (
                    (
                        SELECT qo.option_id
                        FROM question_options qo
                        WHERE qo.version_id = v_q.version_id
                          AND qo.is_correct = true
                        EXCEPT
                        SELECT ao.option_id
                        FROM answer_options ao
                        WHERE ao.answer_id = v_ans_id
                    )
                    UNION ALL
                    (
                        SELECT ao.option_id
                        FROM answer_options ao
                        WHERE ao.answer_id = v_ans_id
                        EXCEPT
                        SELECT qo.option_id
                        FROM question_options qo
                        WHERE qo.version_id = v_q.version_id
                          AND qo.is_correct = true
                    )
                ) INTO v_correct;

                IF v_correct THEN
                    v_awarded := v_q.marks;
                ELSE
                    v_awarded := -v_q.negative_marks;
                END IF;
            END IF;
        END IF;

        IF v_answered THEN
            IF v_correct THEN
                v_pos_total := v_pos_total + v_q.marks;
            ELSIF v_q.negative_marks > 0 THEN
                IF v_q.negative_marks = ROUND(v_q.marks / 3.0, 4) THEN
                    v_neg_third := v_neg_third + v_q.marks;
                ELSE
                    v_neg_exact := v_neg_exact + v_q.negative_marks;
                END IF;
            END IF;
        END IF;

        UPDATE attempt_answers
        SET is_correct    = v_correct,
            marks_awarded = ROUND(v_awarded, 4)
        WHERE answer_id = v_ans_id;
    END LOOP;

    v_final_score := ROUND(v_pos_total - v_neg_exact - (v_neg_third / 3.0), 4);
    v_elapsed := GREATEST(0, FLOOR(EXTRACT(EPOCH FROM (p_submitted_at - v_attempt.started_at)))::INTEGER);

    UPDATE quiz_attempts
    SET submitted_at       = p_submitted_at,
        score              = v_final_score,
        max_score          = ROUND(v_max_score, 4),
        time_taken_seconds = v_elapsed
    WHERE quiz_attempts.attempt_id = p_attempt_id;

    PERFORM set_config('app.scoring_in_progress', 'off', true);

    RETURN QUERY SELECT p_attempt_id, v_final_score, ROUND(v_max_score, 4), v_elapsed;
END;
$$;

CREATE OR REPLACE FUNCTION update_mastery_from_attempt(
    p_attempt_id    UUID,
    p_recent_weight NUMERIC DEFAULT NULL
)
RETURNS TABLE (
    room_id         UUID,
    topic_id        INTEGER,
    mastery_percent NUMERIC(5,2),
    level           TEXT
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_attempt   RECORD;
    v_owner_id  UUID;
    v_room_id   UUID;
    v_weight    NUMERIC;
    v_rec       RECORD;
    v_old_pct   NUMERIC(5,2);
    v_new_pct   NUMERIC(5,2);
    v_sess_pct  NUMERIC;
    v_new_level TEXT;
BEGIN
    SELECT qa.*, q.room_id, sr.student_id AS owner_student_id
    INTO v_attempt
    FROM quiz_attempts qa
    JOIN quizzes q ON q.quiz_id = qa.quiz_id
    JOIN study_rooms sr ON sr.room_id = q.room_id
    WHERE qa.attempt_id = p_attempt_id;

    IF NOT FOUND OR v_attempt.submitted_at IS NULL THEN
        RAISE EXCEPTION 'Attempt % must exist and be submitted before updating mastery', p_attempt_id
            USING ERRCODE = '55000';
    END IF;

    v_owner_id := current_student_id();
    IF v_owner_id IS NOT NULL AND v_attempt.owner_student_id <> v_owner_id THEN
        RAISE EXCEPTION 'Access denied: attempt % does not belong to current student', p_attempt_id
            USING ERRCODE = '42501';
    END IF;

    v_room_id := v_attempt.room_id;

    SELECT COALESCE(p_recent_weight, value_num, 0.3000) INTO v_weight
    FROM app_settings
    WHERE key = 'mastery.recent_attempt_weight';

    IF v_weight IS NULL THEN
        v_weight := 0.3000;
    END IF;

    IF v_weight <= 0 OR v_weight > 1 THEN
        RAISE EXCEPTION 'recent_weight must be in (0, 1], got %', v_weight;
    END IF;

    FOR v_rec IN
        SELECT
            q.topic_id,
            COUNT(*)::INTEGER                                      AS attempted_cnt,
            COUNT(*) FILTER (WHERE aa.is_correct = true)::INTEGER  AS correct_cnt
        FROM attempt_answers aa
        JOIN question_versions qv ON qv.version_id = aa.version_id
        JOIN questions q ON q.question_id = qv.question_id
        WHERE aa.attempt_id = p_attempt_id
          AND aa.is_correct IS NOT NULL
        GROUP BY q.topic_id
    LOOP
        v_sess_pct := (v_rec.correct_cnt::NUMERIC / v_rec.attempted_cnt) * 100.0;

        SELECT tm.mastery_percent INTO v_old_pct
        FROM topic_mastery tm
        WHERE tm.room_id = v_room_id
          AND tm.topic_id = v_rec.topic_id
        FOR UPDATE;

        IF v_old_pct IS NULL THEN
            v_new_pct := LEAST(100.00, GREATEST(0.00, ROUND(v_sess_pct, 2)));
        ELSE
            v_new_pct := LEAST(
                100.00,
                GREATEST(0.00, ROUND(((1 - v_weight) * v_old_pct) + (v_weight * v_sess_pct), 2))
            );
        END IF;

        v_new_level := resolve_mastery_level(v_new_pct);

        INSERT INTO topic_mastery (room_id, topic_id, mastery_percent, level, updated_at)
        VALUES (v_room_id, v_rec.topic_id, v_new_pct, v_new_level, now())
        ON CONFLICT (room_id, topic_id) DO UPDATE SET
            mastery_percent = EXCLUDED.mastery_percent,
            level           = EXCLUDED.level,
            updated_at      = now();

        INSERT INTO mastery_history (
            room_id, topic_id, attempt_id, mastery_percent, level, recorded_at
        ) VALUES (
            v_room_id, v_rec.topic_id, p_attempt_id, v_new_pct, v_new_level, v_attempt.submitted_at
        )
        ON CONFLICT (room_id, topic_id, attempt_id) DO UPDATE SET
            mastery_percent = EXCLUDED.mastery_percent,
            level           = EXCLUDED.level,
            recorded_at     = EXCLUDED.recorded_at;

        RETURN QUERY SELECT v_room_id, v_rec.topic_id, v_new_pct, v_new_level;
    END LOOP;
END;
$$;

INSERT INTO schema_migrations (version, description)
VALUES ('010', 'Row-level security for student & study room ownership, auth helpers, and scoped views')
ON CONFLICT (version) DO NOTHING;

COMMIT;
