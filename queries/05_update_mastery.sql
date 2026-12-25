-- =============================================================================
-- Query 05: Update Room-Scoped Topic Mastery & Read Mastery History
-- Progress in one room NEVER affects another room, even for shared subjects.
-- =============================================================================

-- Step 1: Update topic_mastery & insert mastery_history for the submitted attempt.
SELECT
    u.room_id,
    u.topic_id,
    t.name AS topic_name,
    u.mastery_percent,
    u.level
FROM update_mastery_from_attempt(:'attempt_id'::uuid) u
JOIN topics t ON t.topic_id = u.topic_id
ORDER BY u.mastery_percent ASC;

-- Step 2: Inspect mastery evolution inside this room.
SELECT
    mh.recorded_at,
    t.topic_id,
    t.name AS topic_name,
    mh.attempt_id,
    mh.mastery_percent,
    mh.level
FROM mastery_history mh
JOIN topics t ON t.topic_id = mh.topic_id
WHERE mh.room_id = :'room_id'::uuid
ORDER BY mh.recorded_at DESC, t.topic_id ASC;
