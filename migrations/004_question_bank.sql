-- =============================================================================
-- Migration 004: Question Bank (Questions, Versions, and Options)
-- Exact columns from schema.mmd.
--   - UNIQUE (question_id, version_no) enforced on question_versions.
--   - nat_min <= nat_max, NAT-only bounds enforced by CHECK.
--   - Flexible marks & negative_marks per version because exams differ.
--   - is_correct, nat_min, nat_max, explanation protected from client roles in 009.
-- =============================================================================

BEGIN;

CREATE TABLE questions (
    question_id     UUID    PRIMARY KEY DEFAULT gen_random_uuid(),
    topic_id        INTEGER NOT NULL REFERENCES topics (topic_id) ON DELETE RESTRICT,
    exam_id         INTEGER NOT NULL REFERENCES exams (exam_id) ON DELETE RESTRICT,
    source_paper    TEXT,
    exam_year       INTEGER CHECK (exam_year IS NULL OR exam_year BETWEEN 1980 AND 2100),
    question_number INTEGER CHECK (question_number IS NULL OR question_number >= 1),
    is_active       BOOLEAN NOT NULL DEFAULT true
);

CREATE INDEX idx_questions_topic_active ON questions (topic_id) WHERE is_active = true;
CREATE INDEX idx_questions_exam_topic ON questions (exam_id, topic_id) WHERE is_active = true;

CREATE TABLE question_versions (
    version_id     UUID          PRIMARY KEY DEFAULT gen_random_uuid(),
    question_id    UUID          NOT NULL REFERENCES questions (question_id) ON DELETE RESTRICT,
    version_no     INTEGER       NOT NULL CHECK (version_no >= 1),
    question_type  TEXT          NOT NULL CHECK (question_type IN ('MCQ', 'MSQ', 'NAT')),
    question_text  TEXT          NOT NULL CHECK (btrim(question_text) <> ''),
    image_path     TEXT,
    -- Variable per exam/question version (e.g. 1, 2, 3, 4 marks; 0, 0.25, 0.3333, 0.6667, 1 negative).
    marks          NUMERIC(8,4)  NOT NULL CHECK (marks > 0),
    -- Stored as non-negative magnitude (subtracted when answered wrong).
    negative_marks NUMERIC(8,4)  NOT NULL DEFAULT 0.0000 CHECK (negative_marks >= 0),
    difficulty     TEXT          NOT NULL CHECK (difficulty IN ('easy', 'medium', 'hard')),
    nat_min        NUMERIC(14,6),
    nat_max        NUMERIC(14,6),
    explanation    TEXT,
    created_at     TIMESTAMPTZ   NOT NULL DEFAULT now(),
    CONSTRAINT uq_question_versions_pair UNIQUE (question_id, version_no),
    CONSTRAINT chk_qv_nat_bounds CHECK (
        (
            question_type = 'NAT'
            AND nat_min IS NOT NULL
            AND nat_max IS NOT NULL
            AND nat_min <= nat_max
        )
        OR (
            question_type IN ('MCQ', 'MSQ')
            AND nat_min IS NULL
            AND nat_max IS NULL
        )
    )
);

CREATE INDEX idx_question_versions_question_latest
    ON question_versions (question_id, version_no DESC);
CREATE INDEX idx_question_versions_filter
    ON question_versions (question_type, difficulty);

COMMENT ON COLUMN question_versions.nat_min IS
    'NAT only. Protected from client roles before quiz submission.';
COMMENT ON COLUMN question_versions.nat_max IS
    'NAT only. Protected from client roles before quiz submission.';
COMMENT ON COLUMN question_versions.explanation IS
    'Protected from client roles before quiz submission.';

CREATE TABLE question_options (
    option_id   UUID    PRIMARY KEY DEFAULT gen_random_uuid(),
    version_id  UUID    NOT NULL REFERENCES question_versions (version_id) ON DELETE CASCADE,
    label       TEXT    NOT NULL CHECK (label IN ('A', 'B', 'C', 'D')),
    option_text TEXT    NOT NULL CHECK (btrim(option_text) <> ''),
    image_path  TEXT,
    is_correct  BOOLEAN NOT NULL DEFAULT false,
    CONSTRAINT uq_question_options_version_label UNIQUE (version_id, label)
);

CREATE INDEX idx_question_options_version ON question_options (version_id);

COMMENT ON COLUMN question_options.is_correct IS
    'NEVER expose to clients before quiz submission. Revoked from app_client_ro.';

INSERT INTO schema_migrations (version, description)
VALUES ('004', 'questions, question_versions, and question_options')
ON CONFLICT (version) DO NOTHING;

COMMIT;
