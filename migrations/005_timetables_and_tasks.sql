-- =============================================================================
-- Migration 005: Timetables and Study Tasks
-- Exact columns from schema.mmd.
--   - UNIQUE (room_id, version_no) enforced.
--   - At most one active timetable per room (partial unique index).
--   - Old timetables are never overwritten or deleted (trigger in migration 008).
--   - based_on_summary_id FK added in migration 007 after weekly_summaries exists.
-- =============================================================================

BEGIN;

CREATE TABLE timetables (
    timetable_id        UUID        PRIMARY KEY DEFAULT gen_random_uuid(),
    room_id             UUID        NOT NULL REFERENCES study_rooms (room_id) ON DELETE RESTRICT,
    version_no          INTEGER     NOT NULL CHECK (version_no >= 1),
    week_start          DATE        NOT NULL,
    week_end            DATE        NOT NULL,
    status              TEXT        NOT NULL DEFAULT 'active'
                                    CHECK (status IN ('active', 'archived')),
    based_on_summary_id UUID,
    change_reason       TEXT        NOT NULL CHECK (btrim(change_reason) <> ''),
    created_at          TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT uq_timetables_room_version UNIQUE (room_id, version_no),
    -- 1:1 with weekly_summaries (multiple NULLs allowed for first plans).
    CONSTRAINT uq_timetables_based_on_summary UNIQUE (based_on_summary_id),
    CONSTRAINT chk_timetables_week_range CHECK (week_end >= week_start)
);

CREATE UNIQUE INDEX uq_timetables_one_active_per_room
    ON timetables (room_id)
    WHERE status = 'active';

CREATE INDEX idx_timetables_room_week
    ON timetables (room_id, week_start DESC, version_no DESC);

CREATE TABLE study_tasks (
    task_id         UUID    PRIMARY KEY DEFAULT gen_random_uuid(),
    timetable_id    UUID    NOT NULL REFERENCES timetables (timetable_id) ON DELETE RESTRICT,
    topic_id        INTEGER NOT NULL REFERENCES topics (topic_id) ON DELETE RESTRICT,
    task_date       DATE    NOT NULL,
    task_type       TEXT    NOT NULL CHECK (task_type IN ('learn', 'revise')),
    planned_minutes INTEGER NOT NULL CHECK (planned_minutes > 0 AND planned_minutes <= 1440),
    actual_minutes  INTEGER NOT NULL DEFAULT 0 CHECK (actual_minutes >= 0 AND actual_minutes <= 1440),
    status          TEXT    NOT NULL DEFAULT 'pending'
                            CHECK (status IN ('pending', 'done', 'missed'))
);

CREATE INDEX idx_study_tasks_timetable_date ON study_tasks (timetable_id, task_date);
CREATE INDEX idx_study_tasks_topic_date ON study_tasks (topic_id, task_date DESC);

INSERT INTO schema_migrations (version, description)
VALUES ('005', 'timetables and study_tasks')
ON CONFLICT (version) DO NOTHING;

COMMIT;
