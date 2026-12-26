-- =============================================================================
-- Test Suite 02: Variable Exam Scoring, Answer Security, Immutability & Isolation
-- Runs inside a transaction and rolls back cleanly.
-- =============================================================================

BEGIN;

DO $$
DECLARE
    v_room1      UUID := '20000000-0000-4000-8000-000000000001'; -- GATE-CS
    v_room2      UUID := '20000000-0000-4000-8000-000000000002'; -- JEE-MAIN
    v_tt1        UUID := '80000000-0000-4000-8000-000000000001';
    v_tt2        UUID := '80000000-0000-4000-8000-000000000002';
    v_quiz_gate  UUID;
    v_quiz_jee   UUID;
    v_att_gate   UUID;
    v_att_jee    UUID;
    v_ans_id     UUID;
    v_res        RECORD;
    v_rev_cnt    INTEGER;
    v_new_tt     UUID;
    v_q1_v2      UUID;
    v_caught     BOOLEAN;
BEGIN
    RAISE NOTICE '--- Running Scoring, Security & Versioning Tests ---';

    -- -------------------------------------------------------------------------
    -- TEST 1: GATE-CS quiz with exact 1/3 penalty, MSQ no partial, NAT bounds
    --   Q01 (1m MCQ, -1/3): WRONG A (correct B)        -> -1/3
    --   Q05 (1m MCQ, -1/3): WRONG A (correct D)        -> -1/3
    --   Q08 (1m MCQ, -1/3): WRONG A (correct D)        -> -1/3   (total neg = EXACT 1.0000!)
    --   Q03 (2m MSQ, 0):    PARTIAL A,B (corr A,B,D)   -> 0.0000 (no partial marks!)
    --   Q09 (2m MSQ, 0):    EXACT A,C                  -> +2.0000
    --   Q04 (2m NAT, 0):    2.650000 in [2.65, 2.68]   -> +2.0000
    --   Q14 (1m MCQ, -1/3): UNANSWERED                 -> 0.0000
    -- Expected: max=10.0000, score=4.0000 - 1.0000 = 3.0000!
    -- -------------------------------------------------------------------------
    INSERT INTO quizzes (room_id, timetable_id, quiz_type, scheduled_date, duration_minutes)
    VALUES (v_room1, v_tt1, 'daily', CURRENT_DATE, 30)
    RETURNING quiz_id INTO v_quiz_gate;

    INSERT INTO quiz_questions (quiz_id, version_id, position) VALUES
        (v_quiz_gate, '60000000-0000-4000-8000-000000000001', 1),
        (v_quiz_gate, '60000000-0000-4000-8000-000000000005', 2),
        (v_quiz_gate, '60000000-0000-4000-8000-000000000008', 3),
        (v_quiz_gate, '60000000-0000-4000-8000-000000000003', 4),
        (v_quiz_gate, '60000000-0000-4000-8000-000000000009', 5),
        (v_quiz_gate, '60000000-0000-4000-8000-000000000004', 6),
        (v_quiz_gate, '60000000-0000-4000-8000-000000000014', 7);

    INSERT INTO quiz_attempts (quiz_id, started_at)
    VALUES (v_quiz_gate, now() - interval '10 minutes')
    RETURNING attempt_id INTO v_att_gate;

    -- Wrong MCQs (3 x 1/3)
    INSERT INTO attempt_answers (attempt_id, version_id) VALUES (v_att_gate, '60000000-0000-4000-8000-000000000001') RETURNING answer_id INTO v_ans_id;
    INSERT INTO answer_options VALUES (v_ans_id, '70000000-0000-4000-8000-000000000101');
    INSERT INTO attempt_answers (attempt_id, version_id) VALUES (v_att_gate, '60000000-0000-4000-8000-000000000005') RETURNING answer_id INTO v_ans_id;
    INSERT INTO answer_options VALUES (v_ans_id, '70000000-0000-4000-8000-000000000501');
    INSERT INTO attempt_answers (attempt_id, version_id) VALUES (v_att_gate, '60000000-0000-4000-8000-000000000008') RETURNING answer_id INTO v_ans_id;
    INSERT INTO answer_options VALUES (v_ans_id, '70000000-0000-4000-8000-000000000801');

    -- Partial MSQ -> must score 0
    INSERT INTO attempt_answers (attempt_id, version_id) VALUES (v_att_gate, '60000000-0000-4000-8000-000000000003') RETURNING answer_id INTO v_ans_id;
    INSERT INTO answer_options VALUES (v_ans_id, '70000000-0000-4000-8000-000000000301'), (v_ans_id, '70000000-0000-4000-8000-000000000302');

    -- Exact MSQ -> +2
    INSERT INTO attempt_answers (attempt_id, version_id) VALUES (v_att_gate, '60000000-0000-4000-8000-000000000009') RETURNING answer_id INTO v_ans_id;
    INSERT INTO answer_options VALUES (v_ans_id, '70000000-0000-4000-8000-000000000901'), (v_ans_id, '70000000-0000-4000-8000-000000000903');

    -- NAT boundary -> +2
    INSERT INTO attempt_answers (attempt_id, version_id, nat_answer)
    VALUES (v_att_gate, '60000000-0000-4000-8000-000000000004', 2.650000);

    -- Before submission: review view MUST return 0 rows!
    SELECT COUNT(*) INTO v_rev_cnt FROM v_attempt_review WHERE attempt_id = v_att_gate;
    ASSERT v_rev_cnt = 0, 'TEST 1a FAILED: v_attempt_review leaked rows before submission';

    SELECT * INTO v_res FROM score_attempt(v_att_gate, now());
    ASSERT v_res.max_score = 10.0000, FORMAT('TEST 1b FAILED: max_score=%s', v_res.max_score);
    ASSERT v_res.score = 3.0000,      FORMAT('TEST 1c FAILED: expected exact score 3.0000, got %s', v_res.score);

    SELECT COUNT(*) INTO v_rev_cnt FROM v_attempt_review WHERE attempt_id = v_att_gate;
    ASSERT v_rev_cnt = 7, 'TEST 1d FAILED: expected 7 review rows after submission';
    RAISE NOTICE 'PASS 1: Exact GATE scoring (3 x -1/3 = -1.0000, MSQ no partial, NAT bounds) & pre-submit lock verified';

    -- -------------------------------------------------------------------------
    -- TEST 2: JEE-MAIN quiz with +4 / -1 scoring (proves marks come from version!)
    --   Q15 (+4/-1 MCQ): CORRECT C -> +4
    --   Q18 (+4/-1 MCQ): WRONG A   -> -1
    --   Q17 (+4/0 NAT):  CORRECT 1 -> +4
    -- Expected: max=12.0000, score=7.0000
    -- -------------------------------------------------------------------------
    INSERT INTO quizzes (room_id, timetable_id, quiz_type, scheduled_date, duration_minutes)
    VALUES (v_room2, v_tt2, 'daily', CURRENT_DATE, 20)
    RETURNING quiz_id INTO v_quiz_jee;

    INSERT INTO quiz_questions (quiz_id, version_id, position) VALUES
        (v_quiz_jee, '60000000-0000-4000-8000-000000000015', 1),
        (v_quiz_jee, '60000000-0000-4000-8000-000000000018', 2),
        (v_quiz_jee, '60000000-0000-4000-8000-000000000017', 3);

    INSERT INTO quiz_attempts (quiz_id, started_at)
    VALUES (v_quiz_jee, now() - interval '8 minutes')
    RETURNING attempt_id INTO v_att_jee;

    INSERT INTO attempt_answers (attempt_id, version_id) VALUES (v_att_jee, '60000000-0000-4000-8000-000000000015') RETURNING answer_id INTO v_ans_id;
    INSERT INTO answer_options VALUES (v_ans_id, '70000000-0000-4000-8000-000000001503');
    INSERT INTO attempt_answers (attempt_id, version_id) VALUES (v_att_jee, '60000000-0000-4000-8000-000000000018') RETURNING answer_id INTO v_ans_id;
    INSERT INTO answer_options VALUES (v_ans_id, '70000000-0000-4000-8000-000000001801');
    INSERT INTO attempt_answers (attempt_id, version_id, nat_answer)
    VALUES (v_att_jee, '60000000-0000-4000-8000-000000000017', 1.000000);

    SELECT * INTO v_res FROM score_attempt(v_att_jee, now());
    ASSERT v_res.max_score = 12.0000 AND v_res.score = 7.0000,
        FORMAT('TEST 2 FAILED: expected JEE score 7/12, got %s/%s', v_res.score, v_res.max_score);
    RAISE NOTICE 'PASS 2: JEE +4/-1 scoring verified (7.0000 / 12.0000)';

    -- -------------------------------------------------------------------------
    -- TEST 3: Room isolation on mastery (updating Room 2 MATH leaves Room 1 MATH untouched!)
    --   Room 1 MATH (topic 5) started at 82.00 (unanswered Q14 in v_att_gate -> unchanged).
    --   Room 2 MATH (topic 5) started at 45.00; in v_att_jee Q15 & Q17 both correct (100%):
    --     0.7 * 45.00 + 0.3 * 100.00 = 61.50 (moderate).
    -- -------------------------------------------------------------------------
    PERFORM update_mastery_from_attempt(v_att_jee, 0.30);

    ASSERT (SELECT mastery_percent FROM topic_mastery WHERE room_id = v_room1 AND topic_id = 5) = 82.00,
        'TEST 3a FAILED: Room 1 MATH mastery was affected by Room 2!';
    ASSERT (SELECT mastery_percent FROM topic_mastery WHERE room_id = v_room2 AND topic_id = 5) = 61.50,
        'TEST 3b FAILED: Room 2 MATH mastery should update to 61.50';
    ASSERT (SELECT level FROM topic_mastery WHERE room_id = v_room2 AND topic_id = 5) = 'moderate',
        'TEST 3c FAILED: Room 2 MATH level should promote to moderate';
    RAISE NOTICE 'PASS 3: Shared topic mastery strictly isolated between Room 1 and Room 2';

    -- -------------------------------------------------------------------------
    -- TEST 4: Never overwrite old question versions or timetables
    -- -------------------------------------------------------------------------
    v_caught := false;
    BEGIN
        UPDATE question_versions SET question_text = 'Overwritten!'
        WHERE version_id = '60000000-0000-4000-8000-000000000001';
    EXCEPTION WHEN object_not_in_prerequisite_state THEN
        v_caught := true;
    END;
    ASSERT v_caught, 'TEST 4a FAILED: referenced question version must be immutable';

    INSERT INTO question_versions (
        question_id, version_no, question_type, question_text, marks, negative_marks, difficulty
    ) VALUES (
        '50000000-0000-4000-8000-000000000001', 2, 'MCQ', 'NEW V2 WORDING', 2.0000, 0.6667, 'hard'
    ) RETURNING version_id INTO v_q1_v2;

    ASSERT (SELECT question_text FROM v_attempt_review
            WHERE attempt_id = v_att_gate AND version_id = '60000000-0000-4000-8000-000000000001')
           LIKE '[DUMMY] Which CPU scheduling%',
        'TEST 4b FAILED: past attempt review text altered after v2!';

    v_caught := false;
    BEGIN
        UPDATE timetables SET change_reason = 'Overwritten' WHERE timetable_id = v_tt1;
    EXCEPTION WHEN object_not_in_prerequisite_state THEN
        v_caught := true;
    END;
    ASSERT v_caught, 'TEST 4c FAILED: timetable row must not be overwritten';

    v_new_tt := create_next_timetable_version(
        v_room1, CURRENT_DATE + 7, CURRENT_DATE + 13, 'Week 2 replan'
    );
    ASSERT (SELECT status FROM timetables WHERE timetable_id = v_tt1) = 'archived',
        'TEST 4d FAILED: v1 timetable should be archived';
    ASSERT (SELECT version_no FROM timetables WHERE timetable_id = v_new_tt) = 2,
        'TEST 4e FAILED: v2 timetable should have version_no = 2';

    v_caught := false;
    BEGIN
        UPDATE study_tasks SET planned_minutes = 10 WHERE timetable_id = v_tt1;
    EXCEPTION WHEN object_not_in_prerequisite_state THEN
        v_caught := true;
    END;
    ASSERT v_caught, 'TEST 4f FAILED: tasks in archived timetable must be locked';
    RAISE NOTICE 'PASS 4: Question versions and timetables are strictly append-only';

    RAISE NOTICE '--- ALL SCORING, SECURITY & VERSIONING TESTS PASSED ---';
END;
$$;

ROLLBACK;
