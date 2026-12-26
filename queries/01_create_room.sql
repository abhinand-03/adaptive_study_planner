-- =============================================================================
-- Query 01: Create a Private Study Room & Attach Exam-Scoped Subjects
-- Parameters:
--   :student_id        UUID
--   :exam_id           INTEGER
--   :room_name         TEXT
--   :exam_date         DATE
--   :daily_study_hours NUMERIC (e.g. 3.50)
--   :subject_ids       INT[] (e.g. '{1,2}')
--
-- Trigger trg_room_subjects_in_exam rejects any subject that does not belong
-- to the selected exam in exam_subjects.
-- =============================================================================

BEGIN;

WITH new_room AS (
    INSERT INTO study_rooms (
        student_id, exam_id, room_name, exam_date, daily_study_hours, status
    )
    VALUES (
        :'student_id'::uuid,
        :'exam_id'::int,
        :'room_name',
        :'exam_date'::date,
        :'daily_study_hours'::numeric,
        'active'
    )
    RETURNING room_id, exam_id
),
inserted_subjects AS (
    INSERT INTO room_subjects (room_id, subject_id)
    SELECT nr.room_id, unnest(:'subject_ids'::int[])
    FROM new_room nr
    RETURNING room_id, subject_id
)
SELECT
    nr.room_id,
    nr.exam_id,
    array_agg(ins.subject_id ORDER BY ins.subject_id) AS attached_subject_ids
FROM new_room nr
JOIN inserted_subjects ins ON ins.room_id = nr.room_id
GROUP BY nr.room_id, nr.exam_id;

COMMIT;
