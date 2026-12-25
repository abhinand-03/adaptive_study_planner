-- =============================================================================
-- Migration 006: Quizzes, Quiz Questions, Attempts, Attempt Answers, Answer Options
-- Exact columns from schema.mmd.
--   - UNIQUE (attempt_id, version_id) on attempt_answers.
--   - UNIQUE (quiz_id, position) on quiz_questions.
-- =============================================================================

BEGIN;

CREATE TABLE quizzes (
    quiz_id          UUID    PRIMARY KEY DEFAULT gen_random_uuid(),
    room_id          UUID    NOT NULL REFERENCES study_rooms (room_id) ON DELETE RESTRICT,
    timetable_id     UUID    REFERENCES timetables (timetable_id) ON DELETE RESTRICT,
    quiz_type        TEXT    NOT NULL CHECK (quiz_type IN ('diagnostic', 'daily', 'weekly')),
    scheduled_date   DATE    NOT NULL,
    duration_minutes INTEGER NOT NULL CHECK (duration_minutes > 0 AND duration_minutes <= 360),
    CONSTRAINT chk_quizzes_timetable_by_type CHECK (
        (quiz_type = 'diagnostic' AND timetable_id IS NULL)
        OR (quiz_type IN ('daily', 'weekly') AND timetable_id IS NOT NULL)
    )
);

CREATE INDEX idx_quizzes_room_date ON quizzes (room_id, scheduled_date DESC);
CREATE INDEX idx_quizzes_timetable ON quizzes (timetable_id) WHERE timetable_id IS NOT NULL;

CREATE TABLE quiz_questions (
    quiz_id    UUID    NOT NULL REFERENCES quizzes (quiz_id) ON DELETE CASCADE,
    version_id UUID    NOT NULL REFERENCES question_versions (version_id) ON DELETE RESTRICT,
    position   INTEGER NOT NULL CHECK (position >= 1),
    PRIMARY KEY (quiz_id, version_id),
    CONSTRAINT uq_quiz_questions_position UNIQUE (quiz_id, position)
);

CREATE INDEX idx_quiz_questions_version ON quiz_questions (version_id);

CREATE TABLE quiz_attempts (
    attempt_id         UUID         PRIMARY KEY DEFAULT gen_random_uuid(),
    quiz_id            UUID         NOT NULL REFERENCES quizzes (quiz_id) ON DELETE RESTRICT,
    started_at         TIMESTAMPTZ  NOT NULL DEFAULT now(),
    submitted_at       TIMESTAMPTZ,
    -- Score may be negative when wrong answers incur negative marks.
    score              NUMERIC(8,4),
    max_score          NUMERIC(8,4) CHECK (max_score IS NULL OR max_score >= 0),
    time_taken_seconds INTEGER      CHECK (time_taken_seconds IS NULL OR time_taken_seconds >= 0),
    CONSTRAINT chk_attempts_submitted_state CHECK (
        (
            submitted_at IS NOT NULL
            AND submitted_at >= started_at
            AND score IS NOT NULL
            AND max_score IS NOT NULL
            AND time_taken_seconds IS NOT NULL
        )
        OR submitted_at IS NULL
    )
);

CREATE INDEX idx_quiz_attempts_quiz_submitted ON quiz_attempts (quiz_id, submitted_at DESC);

CREATE TABLE attempt_answers (
    answer_id          UUID          PRIMARY KEY DEFAULT gen_random_uuid(),
    attempt_id         UUID          NOT NULL REFERENCES quiz_attempts (attempt_id) ON DELETE CASCADE,
    version_id         UUID          NOT NULL REFERENCES question_versions (version_id) ON DELETE RESTRICT,
    nat_answer         NUMERIC(14,6),
    is_correct         BOOLEAN,
    marks_awarded      NUMERIC(8,4),
    time_spent_seconds INTEGER       NOT NULL DEFAULT 0 CHECK (time_spent_seconds >= 0),
    CONSTRAINT uq_attempt_answers_pair UNIQUE (attempt_id, version_id)
);

CREATE INDEX idx_attempt_answers_attempt ON attempt_answers (attempt_id);
CREATE INDEX idx_attempt_answers_version ON attempt_answers (version_id);

CREATE TABLE answer_options (
    answer_id UUID NOT NULL REFERENCES attempt_answers (answer_id) ON DELETE CASCADE,
    option_id UUID NOT NULL REFERENCES question_options (option_id) ON DELETE RESTRICT,
    PRIMARY KEY (answer_id, option_id)
);

CREATE INDEX idx_answer_options_option ON answer_options (option_id);

INSERT INTO schema_migrations (version, description)
VALUES ('006', 'quizzes, quiz_questions, quiz_attempts, attempt_answers, and answer_options')
ON CONFLICT (version) DO NOTHING;

COMMIT;
