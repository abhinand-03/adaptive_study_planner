-- =============================================================================
-- Migration 008: Integrity Triggers, Room Isolation, Scoring, Mastery & Versioning
-- =============================================================================

BEGIN;

-- -----------------------------------------------------------------------------
-- 1. Configurable mastery_thresholds overlap guard & resolver
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION validate_mastery_thresholds_no_overlap()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_conflict TEXT;
BEGIN
    IF NOT NEW.is_active THEN
        RETURN NEW;
    END IF;

    SELECT mt.code INTO v_conflict
    FROM mastery_thresholds mt
    WHERE mt.is_active = true
      AND mt.code <> NEW.code
      AND NOT (
          mt.max_percent < NEW.min_percent
          OR (mt.max_percent = NEW.min_percent AND NOT (mt.max_inclusive AND NEW.min_inclusive))
          OR NEW.max_percent < mt.min_percent
          OR (NEW.max_percent = mt.min_percent AND NOT (NEW.max_inclusive AND mt.min_inclusive))
      )
    LIMIT 1;

    IF v_conflict IS NOT NULL THEN
        RAISE EXCEPTION 'Mastery threshold "%" overlaps active band "%"', NEW.code, v_conflict
            USING ERRCODE = '23P01';
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_mastery_thresholds_no_overlap
    BEFORE INSERT OR UPDATE ON mastery_thresholds
    FOR EACH ROW EXECUTE FUNCTION validate_mastery_thresholds_no_overlap();

CREATE OR REPLACE FUNCTION resolve_mastery_level(p_percent NUMERIC)
RETURNS TEXT
LANGUAGE plpgsql
STABLE
AS $$
DECLARE
    v_level TEXT;
BEGIN
    SELECT mt.code INTO v_level
    FROM mastery_thresholds mt
    WHERE mt.is_active = true
      AND (CASE WHEN mt.min_inclusive THEN p_percent >= mt.min_percent ELSE p_percent > mt.min_percent END)
      AND (CASE WHEN mt.max_inclusive THEN p_percent <= mt.max_percent ELSE p_percent < mt.max_percent END)
    ORDER BY mt.sort_order
    LIMIT 1;

    IF v_level IS NULL THEN
        RAISE EXCEPTION 'No active mastery_thresholds band matches percent %', p_percent
            USING ERRCODE = '22003';
    END IF;

    RETURN v_level;
END;
$$;

-- -----------------------------------------------------------------------------
-- 2. Room subjects must belong to the room's exam
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION enforce_room_subject_in_exam()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_exam_id INTEGER;
BEGIN
    SELECT r.exam_id INTO v_exam_id
    FROM study_rooms r
    WHERE r.room_id = NEW.room_id;

    IF NOT EXISTS (
        SELECT 1
        FROM exam_subjects es
        WHERE es.exam_id = v_exam_id
          AND es.subject_id = NEW.subject_id
    ) THEN
        RAISE EXCEPTION 'Subject % does not belong to exam % of study room %',
            NEW.subject_id, v_exam_id, NEW.room_id
            USING ERRCODE = '23514';
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_room_subjects_in_exam
    BEFORE INSERT OR UPDATE ON room_subjects
    FOR EACH ROW EXECUTE FUNCTION enforce_room_subject_in_exam();

-- Prevent changing a room's exam once subjects are assigned to it.
CREATE OR REPLACE FUNCTION enforce_room_exam_immutable()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF NEW.exam_id IS DISTINCT FROM OLD.exam_id THEN
        IF EXISTS (SELECT 1 FROM room_subjects rs WHERE rs.room_id = OLD.room_id) THEN
            RAISE EXCEPTION 'Cannot change exam_id of room % after subjects are attached', OLD.room_id
                USING ERRCODE = '55000';
        END IF;
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_room_exam_immutable
    BEFORE UPDATE ON study_rooms
    FOR EACH ROW EXECUTE FUNCTION enforce_room_exam_immutable();

-- -----------------------------------------------------------------------------
-- 3. Question exam-subject check & version/option immutability + cardinality
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION enforce_question_exam_subject()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_subject_id INTEGER;
BEGIN
    SELECT t.subject_id INTO v_subject_id
    FROM topics t
    WHERE t.topic_id = NEW.topic_id;

    IF NOT EXISTS (
        SELECT 1
        FROM exam_subjects es
        WHERE es.exam_id = NEW.exam_id
          AND es.subject_id = v_subject_id
    ) THEN
        RAISE EXCEPTION 'Question topic % (subject %) does not belong to exam %',
            NEW.topic_id, v_subject_id, NEW.exam_id
            USING ERRCODE = '23514';
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_questions_exam_subject
    BEFORE INSERT OR UPDATE OF exam_id, topic_id ON questions
    FOR EACH ROW EXECUTE FUNCTION enforce_question_exam_subject();

CREATE OR REPLACE FUNCTION enforce_question_version_immutable()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF EXISTS (SELECT 1 FROM quiz_questions qq WHERE qq.version_id = OLD.version_id)
       OR EXISTS (SELECT 1 FROM attempt_answers aa WHERE aa.version_id = OLD.version_id)
    THEN
        RAISE EXCEPTION 'Question version % is referenced by a quiz/attempt and cannot be overwritten or deleted. Create a new version_no instead.', OLD.version_id
            USING ERRCODE = '55000';
    END IF;

    IF TG_OP = 'DELETE' THEN
        RETURN OLD;
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_question_versions_immutable
    BEFORE UPDATE OR DELETE ON question_versions
    FOR EACH ROW EXECUTE FUNCTION enforce_question_version_immutable();

CREATE OR REPLACE FUNCTION enforce_question_option_rules()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_ver_id        UUID;
    v_type          TEXT;
    v_correct_count INTEGER;
BEGIN
    v_ver_id := CASE WHEN TG_OP = 'DELETE' THEN OLD.version_id ELSE NEW.version_id END;

    IF EXISTS (SELECT 1 FROM quiz_questions qq WHERE qq.version_id = v_ver_id)
       OR EXISTS (SELECT 1 FROM attempt_answers aa WHERE aa.version_id = v_ver_id)
    THEN
        RAISE EXCEPTION 'Cannot modify options for question version % because it is already used in a quiz/attempt', v_ver_id
            USING ERRCODE = '55000';
    END IF;

    IF TG_OP = 'DELETE' THEN
        RETURN OLD;
    END IF;

    SELECT qv.question_type INTO v_type
    FROM question_versions qv
    WHERE qv.version_id = NEW.version_id;

    IF v_type = 'NAT' THEN
        RAISE EXCEPTION 'NAT question version % cannot have options', NEW.version_id
            USING ERRCODE = '23514';
    END IF;

    IF v_type = 'MCQ' AND NEW.is_correct = true THEN
        SELECT COUNT(*) INTO v_correct_count
        FROM question_options qo
        WHERE qo.version_id = NEW.version_id
          AND qo.is_correct = true
          AND qo.option_id <> NEW.option_id;

        IF v_correct_count >= 1 THEN
            RAISE EXCEPTION 'MCQ question version % cannot have more than 1 correct option', NEW.version_id
                USING ERRCODE = '23514';
        END IF;
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_question_options_rules
    BEFORE INSERT OR UPDATE OR DELETE ON question_options
    FOR EACH ROW EXECUTE FUNCTION enforce_question_option_rules();

-- -----------------------------------------------------------------------------
-- 4. Quizzes & quiz_questions isolation and readiness checks
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION validate_quiz_timetable_room()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_tt_room UUID;
BEGIN
    IF NEW.timetable_id IS NULL THEN
        RETURN NEW;
    END IF;

    SELECT t.room_id INTO v_tt_room
    FROM timetables t
    WHERE t.timetable_id = NEW.timetable_id;

    IF v_tt_room IS DISTINCT FROM NEW.room_id THEN
        RAISE EXCEPTION 'Quiz room % does not match timetable room %', NEW.room_id, v_tt_room
            USING ERRCODE = '23514';
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_quizzes_timetable_room
    BEFORE INSERT OR UPDATE ON quizzes
    FOR EACH ROW EXECUTE FUNCTION validate_quiz_timetable_room();

CREATE OR REPLACE FUNCTION validate_quiz_question_ready()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_quiz          RECORD;
    v_qv            RECORD;
    v_subject_id    INTEGER;
    v_correct_count INTEGER;
BEGIN
    SELECT q.quiz_id, q.room_id, sr.exam_id
    INTO v_quiz
    FROM quizzes q
    JOIN study_rooms sr ON sr.room_id = q.room_id
    WHERE q.quiz_id = NEW.quiz_id;

    IF EXISTS (SELECT 1 FROM quiz_attempts qa WHERE qa.quiz_id = NEW.quiz_id) THEN
        RAISE EXCEPTION 'Cannot change questions of quiz % after an attempt has started', NEW.quiz_id
            USING ERRCODE = '55000';
    END IF;

    SELECT qv.version_id, qv.question_id, qv.question_type, q.topic_id, q.exam_id
    INTO v_qv
    FROM question_versions qv
    JOIN questions q ON q.question_id = qv.question_id
    WHERE qv.version_id = NEW.version_id;

    -- Question's exam must match the study room's exam (so marking rules stay consistent).
    IF v_qv.exam_id IS DISTINCT FROM v_quiz.exam_id THEN
        RAISE EXCEPTION 'Question version % (exam %) does not match room % exam %',
            NEW.version_id, v_qv.exam_id, v_quiz.room_id, v_quiz.exam_id
            USING ERRCODE = '23514';
    END IF;

    SELECT t.subject_id INTO v_subject_id
    FROM topics t
    WHERE t.topic_id = v_qv.topic_id;

    -- Keep rooms strictly isolated to their chosen exam subjects.
    IF NOT EXISTS (
        SELECT 1
        FROM room_subjects rs
        WHERE rs.room_id = v_quiz.room_id
          AND rs.subject_id = v_subject_id
    ) THEN
        RAISE EXCEPTION 'Question version % belongs to subject %, which is not in room %',
            NEW.version_id, v_subject_id, v_quiz.room_id
            USING ERRCODE = '23514';
    END IF;

    -- Prevent two versions of the same logical question in one quiz.
    IF EXISTS (
        SELECT 1
        FROM quiz_questions qq
        JOIN question_versions qv ON qv.version_id = qq.version_id
        WHERE qq.quiz_id = NEW.quiz_id
          AND qv.question_id = v_qv.question_id
          AND qq.version_id <> NEW.version_id
    ) THEN
        RAISE EXCEPTION 'Quiz % already includes another version of question %', NEW.quiz_id, v_qv.question_id
            USING ERRCODE = '23505';
    END IF;

    -- Validate answer key completeness before adding to a quiz.
    SELECT COUNT(*) INTO v_correct_count
    FROM question_options qo
    WHERE qo.version_id = NEW.version_id
      AND qo.is_correct = true;

    IF v_qv.question_type = 'MCQ' AND v_correct_count <> 1 THEN
        RAISE EXCEPTION 'MCQ version % must have exactly 1 correct option (found %)', NEW.version_id, v_correct_count
            USING ERRCODE = '23514';
    END IF;

    IF v_qv.question_type = 'MSQ' AND v_correct_count < 1 THEN
        RAISE EXCEPTION 'MSQ version % must have at least 1 correct option', NEW.version_id
            USING ERRCODE = '23514';
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_quiz_questions_ready
    BEFORE INSERT OR UPDATE ON quiz_questions
    FOR EACH ROW EXECUTE FUNCTION validate_quiz_question_ready();

-- -----------------------------------------------------------------------------
-- 5. Attempt & answer integrity (option matches question; lock after submit)
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION enforce_attempt_immutability()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF current_setting('app.scoring_in_progress', true) = 'on' THEN
        RETURN CASE WHEN TG_OP = 'DELETE' THEN OLD ELSE NEW END;
    END IF;

    IF OLD.submitted_at IS NOT NULL THEN
        RAISE EXCEPTION 'Submitted attempt % cannot be modified or deleted', OLD.attempt_id
            USING ERRCODE = '55000';
    END IF;

    IF TG_OP = 'DELETE' THEN
        RETURN OLD;
    END IF;

    IF NEW.submitted_at IS NOT NULL THEN
        RAISE EXCEPTION 'Use score_attempt() to submit and grade attempt %', OLD.attempt_id
            USING ERRCODE = '55000';
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_quiz_attempts_immutable
    BEFORE UPDATE OR DELETE ON quiz_attempts
    FOR EACH ROW EXECUTE FUNCTION enforce_attempt_immutability();

CREATE OR REPLACE FUNCTION enforce_attempt_answer_rules()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_att  RECORD;
    v_type TEXT;
BEGIN
    IF current_setting('app.scoring_in_progress', true) = 'on' THEN
        RETURN CASE WHEN TG_OP = 'DELETE' THEN OLD ELSE NEW END;
    END IF;

    SELECT qa.attempt_id, qa.quiz_id, qa.submitted_at
    INTO v_att
    FROM quiz_attempts qa
    WHERE qa.attempt_id = CASE WHEN TG_OP = 'DELETE' THEN OLD.attempt_id ELSE NEW.attempt_id END;

    IF v_att.submitted_at IS NOT NULL THEN
        RAISE EXCEPTION 'Cannot modify answers for submitted attempt %', v_att.attempt_id
            USING ERRCODE = '55000';
    END IF;

    IF TG_OP = 'DELETE' THEN
        RETURN OLD;
    END IF;

    -- Version must actually belong to this attempt's quiz.
    IF NOT EXISTS (
        SELECT 1
        FROM quiz_questions qq
        WHERE qq.quiz_id = v_att.quiz_id
          AND qq.version_id = NEW.version_id
    ) THEN
        RAISE EXCEPTION 'Question version % does not belong to quiz % of attempt %',
            NEW.version_id, v_att.quiz_id, NEW.attempt_id
            USING ERRCODE = '23514';
    END IF;

    SELECT qv.question_type INTO v_type
    FROM question_versions qv
    WHERE qv.version_id = NEW.version_id;

    IF v_type IN ('MCQ', 'MSQ') AND NEW.nat_answer IS NOT NULL THEN
        RAISE EXCEPTION '% answer cannot contain nat_answer', v_type
            USING ERRCODE = '23514';
    END IF;

    -- Clients may never self-assign grading columns.
    NEW.is_correct := NULL;
    NEW.marks_awarded := NULL;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_attempt_answers_rules
    BEFORE INSERT OR UPDATE OR DELETE ON attempt_answers
    FOR EACH ROW EXECUTE FUNCTION enforce_attempt_answer_rules();

CREATE OR REPLACE FUNCTION enforce_answer_option_rules()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_ans         RECORD;
    v_opt_version UUID;
    v_type        TEXT;
    v_submitted   TIMESTAMPTZ;
    v_count       INTEGER;
BEGIN
    SELECT aa.answer_id, aa.attempt_id, aa.version_id
    INTO v_ans
    FROM attempt_answers aa
    WHERE aa.answer_id = CASE WHEN TG_OP = 'DELETE' THEN OLD.answer_id ELSE NEW.answer_id END;

    IF v_ans.answer_id IS NULL THEN
        -- Happens only during cascading delete of parent attempt_answers.
        RETURN CASE WHEN TG_OP = 'DELETE' THEN OLD ELSE NEW END;
    END IF;

    SELECT qa.submitted_at INTO v_submitted
    FROM quiz_attempts qa
    WHERE qa.attempt_id = v_ans.attempt_id;

    IF v_submitted IS NOT NULL AND current_setting('app.scoring_in_progress', true) <> 'on' THEN
        RAISE EXCEPTION 'Cannot modify selected options on submitted attempt %', v_ans.attempt_id
            USING ERRCODE = '55000';
    END IF;

    IF TG_OP = 'DELETE' THEN
        RETURN OLD;
    END IF;

    SELECT qo.version_id INTO v_opt_version
    FROM question_options qo
    WHERE qo.option_id = NEW.option_id;

    -- CRITICAL RULE: Selected option must belong to the question version being answered.
    IF v_opt_version IS DISTINCT FROM v_ans.version_id THEN
        RAISE EXCEPTION 'Option % (version %) does not belong to answered question version %',
            NEW.option_id, v_opt_version, v_ans.version_id
            USING ERRCODE = '23514';
    END IF;

    SELECT qv.question_type INTO v_type
    FROM question_versions qv
    WHERE qv.version_id = v_ans.version_id;

    IF v_type = 'NAT' THEN
        RAISE EXCEPTION 'NAT answer cannot have selected options'
            USING ERRCODE = '23514';
    END IF;

    IF v_type = 'MCQ' THEN
        SELECT COUNT(*) INTO v_count
        FROM answer_options ao
        WHERE ao.answer_id = NEW.answer_id;

        IF v_count > 1 THEN
            RAISE EXCEPTION 'MCQ answer % cannot have more than 1 selected option', NEW.answer_id
                USING ERRCODE = '23514';
        END IF;
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_answer_options_rules
    AFTER INSERT OR UPDATE OR DELETE ON answer_options
    FOR EACH ROW EXECUTE FUNCTION enforce_answer_option_rules();

-- -----------------------------------------------------------------------------
-- 6. Timetable immutability, task scope & deferred daily study cap
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION enforce_timetable_immutable()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF TG_OP = 'DELETE' THEN
        RAISE EXCEPTION 'Timetable % is append-only and cannot be deleted', OLD.timetable_id
            USING ERRCODE = '55000';
    END IF;

    -- Only status: 'active' -> 'archived' is allowed when creating a new version.
    IF NEW.timetable_id IS DISTINCT FROM OLD.timetable_id
       OR NEW.room_id IS DISTINCT FROM OLD.room_id
       OR NEW.version_no IS DISTINCT FROM OLD.version_no
       OR NEW.week_start IS DISTINCT FROM OLD.week_start
       OR NEW.week_end IS DISTINCT FROM OLD.week_end
       OR NEW.based_on_summary_id IS DISTINCT FROM OLD.based_on_summary_id
       OR NEW.change_reason IS DISTINCT FROM OLD.change_reason
       OR NEW.created_at IS DISTINCT FROM OLD.created_at
    THEN
        RAISE EXCEPTION 'Timetable % cannot be overwritten; create a new version_no instead', OLD.timetable_id
            USING ERRCODE = '55000';
    END IF;

    IF OLD.status = 'archived' AND NEW.status = 'active' THEN
        RAISE EXCEPTION 'Archived timetable % cannot be reactivated; create a new version instead', OLD.timetable_id
            USING ERRCODE = '55000';
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_timetables_immutable
    BEFORE UPDATE OR DELETE ON timetables
    FOR EACH ROW EXECUTE FUNCTION enforce_timetable_immutable();

CREATE OR REPLACE FUNCTION enforce_study_task_rules()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_tt         RECORD;
    v_subject_id INTEGER;
BEGIN
    SELECT t.timetable_id, t.room_id, t.week_start, t.week_end, t.status
    INTO v_tt
    FROM timetables t
    WHERE t.timetable_id = CASE WHEN TG_OP = 'DELETE' THEN OLD.timetable_id ELSE NEW.timetable_id END;

    IF v_tt.status = 'archived' THEN
        RAISE EXCEPTION 'Tasks in archived timetable % are locked for history', v_tt.timetable_id
            USING ERRCODE = '55000';
    END IF;

    IF TG_OP = 'DELETE' THEN
        RETURN OLD;
    END IF;

    IF NEW.task_date < v_tt.week_start OR NEW.task_date > v_tt.week_end THEN
        RAISE EXCEPTION 'task_date % is outside timetable week [% .. %]',
            NEW.task_date, v_tt.week_start, v_tt.week_end
            USING ERRCODE = '23514';
    END IF;

    SELECT tp.subject_id INTO v_subject_id
    FROM topics tp
    WHERE tp.topic_id = NEW.topic_id;

    IF NOT EXISTS (
        SELECT 1
        FROM room_subjects rs
        WHERE rs.room_id = v_tt.room_id
          AND rs.subject_id = v_subject_id
    ) THEN
        RAISE EXCEPTION 'Topic % (subject %) is not part of room %',
            NEW.topic_id, v_subject_id, v_tt.room_id
            USING ERRCODE = '23514';
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_study_tasks_rules
    BEFORE INSERT OR UPDATE OR DELETE ON study_tasks
    FOR EACH ROW EXECUTE FUNCTION enforce_study_task_rules();

CREATE OR REPLACE FUNCTION check_daily_study_cap()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_tt_status TEXT;
    v_cap_min   NUMERIC;
    v_total_min INTEGER;
BEGIN
    SELECT t.status, (r.daily_study_hours * 60)
    INTO v_tt_status, v_cap_min
    FROM timetables t
    JOIN study_rooms r ON r.room_id = t.room_id
    WHERE t.timetable_id = NEW.timetable_id;

    IF v_tt_status <> 'active' THEN
        RETURN NULL;
    END IF;

    SELECT COALESCE(SUM(st.planned_minutes), 0) INTO v_total_min
    FROM study_tasks st
    WHERE st.timetable_id = NEW.timetable_id
      AND st.task_date = NEW.task_date;

    IF v_total_min > v_cap_min THEN
        RAISE EXCEPTION 'Planned minutes (%) on % exceed room daily cap (% min) for timetable %',
            v_total_min, NEW.task_date, v_cap_min, NEW.timetable_id
            USING ERRCODE = '23514';
    END IF;

    RETURN NULL;
END;
$$;

CREATE CONSTRAINT TRIGGER trg_check_daily_study_cap
    AFTER INSERT OR UPDATE ON study_tasks
    DEFERRABLE INITIALLY DEFERRED
    FOR EACH ROW EXECUTE FUNCTION check_daily_study_cap();

-- -----------------------------------------------------------------------------
-- 7. Strict room isolation on topic_mastery and mastery_history
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION enforce_mastery_room_scope()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_subject_id INTEGER;
    v_att_room   UUID;
BEGIN
    SELECT t.subject_id INTO v_subject_id
    FROM topics t
    WHERE t.topic_id = NEW.topic_id;

    IF NOT EXISTS (
        SELECT 1
        FROM room_subjects rs
        WHERE rs.room_id = NEW.room_id
          AND rs.subject_id = v_subject_id
    ) THEN
        RAISE EXCEPTION 'Topic % (subject %) does not belong to room %',
            NEW.topic_id, v_subject_id, NEW.room_id
            USING ERRCODE = '23514';
    END IF;

    IF TG_TABLE_NAME = 'mastery_history' THEN
        SELECT q.room_id INTO v_att_room
        FROM quiz_attempts qa
        JOIN quizzes q ON q.quiz_id = qa.quiz_id
        WHERE qa.attempt_id = NEW.attempt_id;

        IF v_att_room IS DISTINCT FROM NEW.room_id THEN
            RAISE EXCEPTION 'Attempt % belongs to room %, not room %',
                NEW.attempt_id, v_att_room, NEW.room_id
                USING ERRCODE = '23514';
        END IF;
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_topic_mastery_room_scope
    BEFORE INSERT OR UPDATE ON topic_mastery
    FOR EACH ROW EXECUTE FUNCTION enforce_mastery_room_scope();

CREATE TRIGGER trg_mastery_history_room_scope
    BEFORE INSERT OR UPDATE ON mastery_history
    FOR EACH ROW EXECUTE FUNCTION enforce_mastery_room_scope();

-- -----------------------------------------------------------------------------
-- 8. Scoring function (variable marks & negative marks per question version)
--    - MSQ: exact set match, no partial marks.
--    - Exact rational handling when negative_marks = ROUND(marks / 3.0, 4)
--      so 3 wrong 1-mark GATE MCQs deduct exactly 1.0000 (no rounding drift).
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
    v_q            RECORD;
    v_ans_id       UUID;
    v_nat_ans      NUMERIC(14,6);
    v_answered     BOOLEAN;
    v_correct      BOOLEAN;
    v_pos_total    NUMERIC := 0;
    v_neg_third    NUMERIC := 0; -- numerator sum of marks when negative_marks is marks/3
    v_neg_exact    NUMERIC := 0; -- sum of explicit negative_marks for other exam schemes
    v_awarded      NUMERIC;
    v_max_score    NUMERIC := 0;
    v_final_score  NUMERIC(8,4);
    v_elapsed      INTEGER;
BEGIN
    SELECT * INTO v_attempt
    FROM quiz_attempts qa
    WHERE qa.attempt_id = p_attempt_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'quiz_attempt % not found', p_attempt_id;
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
                -- Exact set equality (MSQ has zero partial marks).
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

-- -----------------------------------------------------------------------------
-- 9. Room-isolated mastery updater
-- -----------------------------------------------------------------------------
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
    v_room_id   UUID;
    v_weight    NUMERIC;
    v_rec       RECORD;
    v_old_pct   NUMERIC(5,2);
    v_new_pct   NUMERIC(5,2);
    v_sess_pct  NUMERIC;
    v_new_level TEXT;
BEGIN
    SELECT qa.*, q.room_id
    INTO v_attempt
    FROM quiz_attempts qa
    JOIN quizzes q ON q.quiz_id = qa.quiz_id
    WHERE qa.attempt_id = p_attempt_id;

    IF NOT FOUND OR v_attempt.submitted_at IS NULL THEN
        RAISE EXCEPTION 'Attempt % must exist and be submitted before updating mastery', p_attempt_id
            USING ERRCODE = '55000';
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

    -- Skip unanswered questions (is_correct IS NULL).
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

-- -----------------------------------------------------------------------------
-- 10. Helper to create the next append-only timetable version for a room
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION create_next_timetable_version(
    p_room_id             UUID,
    p_week_start          DATE,
    p_week_end            DATE,
    p_change_reason       TEXT,
    p_based_on_summary_id UUID DEFAULT NULL
)
RETURNS UUID
LANGUAGE plpgsql
AS $$
DECLARE
    v_next_ver INTEGER;
    v_new_id   UUID;
BEGIN
    PERFORM 1 FROM study_rooms WHERE room_id = p_room_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'study_room % not found', p_room_id;
    END IF;

    UPDATE timetables
    SET status = 'archived'
    WHERE room_id = p_room_id
      AND status = 'active';

    SELECT COALESCE(MAX(version_no), 0) + 1 INTO v_next_ver
    FROM timetables
    WHERE room_id = p_room_id;

    INSERT INTO timetables (
        room_id, version_no, week_start, week_end,
        status, based_on_summary_id, change_reason
    ) VALUES (
        p_room_id, v_next_ver, p_week_start, p_week_end,
        'active', p_based_on_summary_id, p_change_reason
    )
    RETURNING timetable_id INTO v_new_id;

    RETURN v_new_id;
END;
$$;

INSERT INTO schema_migrations (version, description)
VALUES ('008', 'Integrity triggers, room isolation, scoring, mastery, and timetable versioning')
ON CONFLICT (version) DO NOTHING;

COMMIT;
