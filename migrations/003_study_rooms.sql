-- =============================================================================
-- Migration 003: Study Rooms and Room Subjects
-- A student can have multiple active private rooms at the same time.
-- Rule: room_subjects may only include subjects belonging to the room's exam
--       (enforced by trigger in migration 008 to keep schema.mmd columns exact).
-- =============================================================================

BEGIN;

CREATE TABLE study_rooms (
    room_id           UUID         PRIMARY KEY DEFAULT gen_random_uuid(),
    student_id        UUID         NOT NULL REFERENCES students (student_id) ON DELETE CASCADE,
    exam_id           INTEGER      NOT NULL REFERENCES exams (exam_id) ON DELETE RESTRICT,
    room_name         TEXT         NOT NULL CHECK (btrim(room_name) <> ''),
    exam_date         DATE         NOT NULL,
    daily_study_hours NUMERIC(4,2) NOT NULL CHECK (
                                       daily_study_hours > 0
                                       AND daily_study_hours <= 24
                                   ),
    status            TEXT         NOT NULL DEFAULT 'active'
                                   CHECK (status IN ('active', 'paused', 'completed')),
    created_at        TIMESTAMPTZ  NOT NULL DEFAULT now(),
    CONSTRAINT chk_study_rooms_exam_date CHECK (exam_date >= created_at::date)
);

CREATE INDEX idx_study_rooms_student_status ON study_rooms (student_id, status);
CREATE INDEX idx_study_rooms_exam ON study_rooms (exam_id);

CREATE TABLE room_subjects (
    room_id    UUID    NOT NULL REFERENCES study_rooms (room_id) ON DELETE CASCADE,
    subject_id INTEGER NOT NULL REFERENCES subjects (subject_id) ON DELETE RESTRICT,
    PRIMARY KEY (room_id, subject_id)
);

CREATE INDEX idx_room_subjects_subject ON room_subjects (subject_id);

INSERT INTO schema_migrations (version, description)
VALUES ('003', 'study_rooms and room_subjects')
ON CONFLICT (version) DO NOTHING;

COMMIT;
