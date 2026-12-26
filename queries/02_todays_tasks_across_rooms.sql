-- =============================================================================
-- Query 02: Today's Study Tasks Across ALL Active Rooms for a Student
-- Parameters:
--   :student_id  UUID  (e.g. '10000000-0000-4000-8000-000000000001')
--   :target_date DATE  (defaults to CURRENT_DATE if blank)
-- =============================================================================

SELECT
    sr.room_id,
    sr.room_name,
    e.code                                                        AS exam_code,
    sr.daily_study_hours,
    (sr.daily_study_hours * 60)::int                              AS room_daily_cap_minutes,
    tt.timetable_id,
    tt.version_no                                                 AS timetable_version_no,
    st.task_id,
    st.task_date,
    s.code                                                        AS subject_code,
    s.name                                                        AS subject_name,
    t.topic_id,
    t.name                                                        AS topic_name,
    st.task_type,
    st.planned_minutes,
    st.actual_minutes,
    st.status,
    tm.mastery_percent                                            AS room_mastery_percent,
    tm.level                                                      AS room_mastery_level,
    SUM(st.planned_minutes) OVER (PARTITION BY sr.room_id)        AS room_planned_today,
    (sr.daily_study_hours * 60)::int
      - SUM(st.planned_minutes) OVER (PARTITION BY sr.room_id)    AS room_unallocated_today
FROM study_rooms sr
JOIN exams e ON e.exam_id = sr.exam_id
JOIN timetables tt
     ON tt.room_id = sr.room_id
    AND tt.status = 'active'
JOIN study_tasks st
     ON st.timetable_id = tt.timetable_id
    AND st.task_date = COALESCE(NULLIF(:'target_date', '')::date, CURRENT_DATE)
JOIN topics t   ON t.topic_id = st.topic_id
JOIN subjects s ON s.subject_id = t.subject_id
LEFT JOIN topic_mastery tm
       ON tm.room_id = sr.room_id
      AND tm.topic_id = t.topic_id
WHERE sr.student_id = :'student_id'::uuid
  AND sr.status = 'active'
ORDER BY sr.room_name ASC, st.task_type ASC, st.planned_minutes DESC;
