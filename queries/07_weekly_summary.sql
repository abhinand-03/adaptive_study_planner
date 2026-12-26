-- =============================================================================
-- Query 07: Build Weekly Summary & Roll Forward to Next Timetable Version
-- Parameters:
--   :timetable_id    UUID
--   :next_week_start DATE
--   :next_week_end   DATE
-- =============================================================================

BEGIN;

WITH task_rollup AS (
    SELECT
        COALESCE(SUM(st.planned_minutes), 0)::int AS planned_minutes,
        COALESCE(SUM(st.actual_minutes), 0)::int  AS actual_minutes,
        COUNT(*)                                  AS total_tasks,
        COUNT(*) FILTER (WHERE st.status = 'done') AS done_tasks
    FROM study_tasks st
    WHERE st.timetable_id = :'timetable_id'::uuid
),
quiz_rollup AS (
    SELECT
        ROUND(AVG(
            CASE WHEN qa.max_score > 0
                 THEN (qa.score / qa.max_score) * 100.0
                 ELSE NULL END
        ), 2) AS avg_score_pct
    FROM quizzes qz
    JOIN quiz_attempts qa ON qa.quiz_id = qz.quiz_id
    WHERE qz.timetable_id = :'timetable_id'::uuid
      AND qa.submitted_at IS NOT NULL
),
weak_count AS (
    SELECT COUNT(*) AS cnt
    FROM timetables tt
    JOIN topic_mastery tm ON tm.room_id = tt.room_id
    WHERE tt.timetable_id = :'timetable_id'::uuid
      AND tm.level = 'weak'
)
INSERT INTO weekly_summaries (
    timetable_id, average_score_percent, planned_minutes,
    actual_minutes, completion_percent, remarks
)
SELECT
    :'timetable_id'::uuid,
    qr.avg_score_pct,
    tr.planned_minutes,
    tr.actual_minutes,
    CASE WHEN tr.total_tasks > 0
         THEN ROUND((tr.done_tasks::NUMERIC / tr.total_tasks) * 100.0, 2)
         ELSE 0.00 END,
    FORMAT(
        'Completed %s/%s tasks (%s/%s min). Weak topics remaining: %s.',
        tr.done_tasks, tr.total_tasks, tr.actual_minutes, tr.planned_minutes, wc.cnt
    )
FROM task_rollup tr
CROSS JOIN quiz_rollup qr
CROSS JOIN weak_count wc
ON CONFLICT (timetable_id) DO UPDATE SET
    average_score_percent = EXCLUDED.average_score_percent,
    planned_minutes       = EXCLUDED.planned_minutes,
    actual_minutes        = EXCLUDED.actual_minutes,
    completion_percent    = EXCLUDED.completion_percent,
    remarks               = EXCLUDED.remarks
RETURNING summary_id, timetable_id, average_score_percent, completion_percent, remarks;

-- Create next immutable timetable version referencing the summary above:
-- SELECT create_next_timetable_version(
--     (SELECT room_id FROM timetables WHERE timetable_id = :'timetable_id'::uuid),
--     :'next_week_start'::date,
--     :'next_week_end'::date,
--     'Weekly adaptation: increased time on weak topics, kept revision on strong topics.',
--     (SELECT summary_id FROM weekly_summaries WHERE timetable_id = :'timetable_id'::uuid)
-- );

COMMIT;
