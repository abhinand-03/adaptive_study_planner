-- =============================================================================
-- Query 03: Build a Quiz for a Room (diagnostic, daily, or weekly)
-- Parameters:
--   :room_id          UUID
--   :timetable_id     UUID or empty string '' (must be NULL for 'diagnostic')
--   :quiz_type        TEXT ('diagnostic' | 'daily' | 'weekly')
--   :scheduled_date   DATE
--   :duration_minutes INTEGER
--   :max_questions    INTEGER
--
-- Strategy:
--   - Uses ONLY subjects attached to :room_id (strict room isolation).
--   - Uses the latest version_no of each active question.
--   - For daily/weekly, prioritizes weak topics + scheduled tasks, then revision.
--   - Prefers questions not yet attempted inside this room.
-- =============================================================================

BEGIN;

WITH new_quiz AS (
    INSERT INTO quizzes (
        room_id, timetable_id, quiz_type, scheduled_date, duration_minutes
    )
    VALUES (
        :'room_id'::uuid,
        NULLIF(:'timetable_id', '')::uuid,
        :'quiz_type',
        :'scheduled_date'::date,
        :'duration_minutes'::int
    )
    RETURNING quiz_id, room_id, timetable_id, quiz_type, scheduled_date
),
scheduled_topics AS (
    SELECT DISTINCT st.topic_id
    FROM study_tasks st
    JOIN new_quiz nq ON nq.timetable_id = st.timetable_id
    WHERE st.task_date = nq.scheduled_date
),
weak_topics AS (
    SELECT tm.topic_id
    FROM topic_mastery tm
    WHERE tm.room_id = :'room_id'::uuid
      AND tm.level = 'weak'
),
latest_versions AS (
    SELECT DISTINCT ON (qv.question_id)
        qv.version_id,
        qv.question_id,
        q.topic_id
    FROM question_versions qv
    JOIN questions q ON q.question_id = qv.question_id
    JOIN study_rooms sr ON sr.room_id = :'room_id'::uuid
    JOIN topics t ON t.topic_id = q.topic_id
    JOIN room_subjects rs
         ON rs.room_id = sr.room_id
        AND rs.subject_id = t.subject_id
    WHERE q.is_active = true
      AND q.exam_id = sr.exam_id
    ORDER BY qv.question_id, qv.version_no DESC
),
room_history AS (
    SELECT
        qv.question_id,
        MAX(qa.submitted_at) AS last_seen_at
    FROM attempt_answers aa
    JOIN quiz_attempts qa ON qa.attempt_id = aa.attempt_id
    JOIN quizzes qz ON qz.quiz_id = qa.quiz_id
    JOIN question_versions qv ON qv.version_id = aa.version_id
    WHERE qz.room_id = :'room_id'::uuid
    GROUP BY qv.question_id
),
picked AS (
    SELECT
        lv.version_id,
        ROW_NUMBER() OVER (
            ORDER BY
                CASE
                    WHEN wt.topic_id IS NOT NULL THEN 1
                    WHEN st.topic_id IS NOT NULL THEN 2
                    ELSE 3
                END,
                COALESCE(rh.last_seen_at, TIMESTAMPTZ '1970-01-01') ASC,
                random()
        ) AS position
    FROM latest_versions lv
    LEFT JOIN scheduled_topics st ON st.topic_id = lv.topic_id
    LEFT JOIN weak_topics wt      ON wt.topic_id = lv.topic_id
    LEFT JOIN room_history rh     ON rh.question_id = lv.question_id
    LIMIT :'max_questions'::int
)
INSERT INTO quiz_questions (quiz_id, version_id, position)
SELECT nq.quiz_id, p.version_id, p.position
FROM new_quiz nq
CROSS JOIN picked p
ORDER BY p.position;

COMMIT;

-- Read the generated quiz safely (no correct answers or explanations exposed):
-- SELECT * FROM v_active_quiz_questions
-- WHERE quiz_id = :quiz_id::uuid
-- ORDER BY position;
