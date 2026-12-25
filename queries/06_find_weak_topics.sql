-- =============================================================================
-- Query 06: Find Weak Topics in a Study Room (Configurable Thresholds)
-- Never hardcodes 50% / 75% — always joins mastery_thresholds.
-- =============================================================================

SELECT
    sr.room_id,
    sr.room_name,
    s.code AS subject_code,
    s.name AS subject_name,
    t.topic_id,
    t.name AS topic_name,
    tm.mastery_percent,
    mt.display_name AS level_label,
    mt.time_weight_multiplier,
    mt.revision_interval_days,
    tm.updated_at
FROM study_rooms sr
JOIN room_subjects rs ON rs.room_id = sr.room_id
JOIN subjects s       ON s.subject_id = rs.subject_id
JOIN topics t         ON t.subject_id = s.subject_id
JOIN topic_mastery tm
     ON tm.room_id = sr.room_id
    AND tm.topic_id = t.topic_id
JOIN mastery_thresholds mt
     ON mt.code = tm.level
WHERE sr.room_id = :'room_id'::uuid
  AND sr.student_id = :'student_id'::uuid
  AND mt.code = 'weak'
ORDER BY tm.mastery_percent ASC, t.name ASC;
