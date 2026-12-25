-- =============================================================================
-- Migration 007: Topic Mastery, Mastery History, and Weekly Summaries
-- Exact columns from schema.mmd. Completes the circular FK on timetables.
-- =============================================================================

BEGIN;

CREATE TABLE topic_mastery (
    room_id         UUID         NOT NULL REFERENCES study_rooms (room_id) ON DELETE CASCADE,
    topic_id        INTEGER      NOT NULL REFERENCES topics (topic_id) ON DELETE RESTRICT,
    mastery_percent NUMERIC(5,2) NOT NULL CHECK (mastery_percent >= 0 AND mastery_percent <= 100),
    level           TEXT         NOT NULL REFERENCES mastery_thresholds (code) ON DELETE RESTRICT,
    updated_at      TIMESTAMPTZ  NOT NULL DEFAULT now(),
    PRIMARY KEY (room_id, topic_id)
);

CREATE INDEX idx_topic_mastery_room_level
    ON topic_mastery (room_id, level, mastery_percent ASC);

CREATE TABLE mastery_history (
    history_id      UUID         PRIMARY KEY DEFAULT gen_random_uuid(),
    room_id         UUID         NOT NULL REFERENCES study_rooms (room_id) ON DELETE CASCADE,
    topic_id        INTEGER      NOT NULL REFERENCES topics (topic_id) ON DELETE RESTRICT,
    attempt_id      UUID         NOT NULL REFERENCES quiz_attempts (attempt_id) ON DELETE RESTRICT,
    mastery_percent NUMERIC(5,2) NOT NULL CHECK (mastery_percent >= 0 AND mastery_percent <= 100),
    level           TEXT         NOT NULL REFERENCES mastery_thresholds (code) ON DELETE RESTRICT,
    recorded_at     TIMESTAMPTZ  NOT NULL DEFAULT now(),
    -- Prevents duplicate history rows if update_mastery is re-run for the same attempt.
    CONSTRAINT uq_mastery_history_room_topic_attempt
        UNIQUE (room_id, topic_id, attempt_id)
);

CREATE INDEX idx_mastery_history_room_topic_time
    ON mastery_history (room_id, topic_id, recorded_at DESC);

CREATE TABLE weekly_summaries (
    summary_id            UUID         PRIMARY KEY DEFAULT gen_random_uuid(),
    timetable_id          UUID         NOT NULL REFERENCES timetables (timetable_id) ON DELETE RESTRICT,
    -- Average quiz percentage may be negative with negative marking.
    average_score_percent NUMERIC(6,2),
    planned_minutes       INTEGER      NOT NULL DEFAULT 0 CHECK (planned_minutes >= 0),
    actual_minutes        INTEGER      NOT NULL DEFAULT 0 CHECK (actual_minutes >= 0),
    completion_percent    NUMERIC(6,2) NOT NULL DEFAULT 0.00 CHECK (completion_percent >= 0),
    remarks               TEXT,
    created_at            TIMESTAMPTZ  NOT NULL DEFAULT now(),
    CONSTRAINT uq_weekly_summaries_timetable UNIQUE (timetable_id)
);

-- Complete FK deferred from migration 005.
ALTER TABLE timetables
    ADD CONSTRAINT fk_timetables_based_on_summary
    FOREIGN KEY (based_on_summary_id)
    REFERENCES weekly_summaries (summary_id) ON DELETE RESTRICT;

INSERT INTO schema_migrations (version, description)
VALUES ('007', 'topic_mastery, mastery_history, weekly_summaries, and summary FK')
ON CONFLICT (version) DO NOTHING;

COMMIT;
