-- =============================================================================
-- Query 04: Record Answers, Score an Attempt, and Review After Submission
-- Uses score_attempt() which reads marks & negative_marks from each pinned
-- question version (exam-agnostic; MSQ exact match, no partial marks).
-- =============================================================================

-- Step 1: Start attempt
INSERT INTO quiz_attempts (quiz_id, started_at)
VALUES (:'quiz_id'::uuid, now())
RETURNING attempt_id, started_at;

-- Step 2a: Record MCQ / MSQ answer + selected option(s)
INSERT INTO attempt_answers (attempt_id, version_id, time_spent_seconds)
VALUES (:'attempt_id'::uuid, :'version_id'::uuid, 45)
ON CONFLICT (attempt_id, version_id) DO UPDATE
SET time_spent_seconds = EXCLUDED.time_spent_seconds
RETURNING answer_id;

INSERT INTO answer_options (answer_id, option_id)
VALUES (:'answer_id'::uuid, :'option_id'::uuid)
ON CONFLICT (answer_id, option_id) DO NOTHING;

-- Step 2b: Record NAT answer
INSERT INTO attempt_answers (attempt_id, version_id, nat_answer, time_spent_seconds)
VALUES (:'attempt_id'::uuid, :'nat_version_id'::uuid, 2.660000, 60)
ON CONFLICT (attempt_id, version_id) DO UPDATE
SET nat_answer         = EXCLUDED.nat_answer,
    time_spent_seconds = EXCLUDED.time_spent_seconds;

-- Step 3: Submit & grade atomically (backend service role only)
SELECT * FROM score_attempt(:'attempt_id'::uuid, now());

-- Step 4: Return review (returns 0 rows before submission!)
SELECT
    position,
    question_type,
    question_text,
    marks,
    negative_marks,
    nat_answer,
    selected_option_ids,
    correct_option_ids,
    nat_min,
    nat_max,
    is_correct,
    marks_awarded,
    explanation,
    time_spent_seconds
FROM v_attempt_review
WHERE attempt_id = :'attempt_id'::uuid
  AND student_id = :'student_id'::uuid
ORDER BY position;
