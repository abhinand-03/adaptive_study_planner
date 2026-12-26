-- =============================================================================
-- Test Suite 01: Constraints, Unique Pairs & Strict Room Isolation
-- Runs inside a transaction and rolls back cleanly.
-- =============================================================================

BEGIN;

DO $$
DECLARE
    v_aarav      UUID := '10000000-0000-4000-8000-000000000001';
    v_room1      UUID := '20000000-0000-4000-8000-000000000001'; -- GATE-CS (OS, DBMS, MATH)
    v_room2      UUID := '20000000-0000-4000-8000-000000000002'; -- JEE-MAIN (MATH, PHY)
    v_tt1        UUID := '80000000-0000-4000-8000-000000000001';
    v_tt2        UUID := '80000000-0000-4000-8000-000000000002';
    v_q1         UUID := '50000000-0000-4000-8000-000000000001';
    v_q1_v1      UUID := '60000000-0000-4000-8000-000000000001';
    v_q1_opt_a   UUID := '70000000-0000-4000-8000-000000000101';
    v_q2_opt_a   UUID := '70000000-0000-4000-8000-000000000201';
    v_q4_nat_v1  UUID := '60000000-0000-4000-8000-000000000004';
    v_quiz1      UUID;
    v_quiz2      UUID;
    v_att1       UUID;
    v_att2       UUID;
    v_ans_id     UUID;
    v_sum_id     UUID;
    v_caught     BOOLEAN;
BEGIN
    RAISE NOTICE '--- Running Constraint & Isolation Tests ---';

    -- 1. Plaintext password rejected
    v_caught := false;
    BEGIN
        INSERT INTO students (full_name, email, password_hash)
        VALUES ('Bad Hash', 'badhash@example.com', 'supersecret123');
    EXCEPTION WHEN check_violation THEN
        v_caught := true;
    END;
    ASSERT v_caught, 'TEST 1 FAILED: plaintext password must be rejected';
    RAISE NOTICE 'PASS 1: Plaintext password rejected';

    -- 2. Room can only include subjects belonging to its exam (PHY=4 is JEE-MAIN only)
    v_caught := false;
    BEGIN
        INSERT INTO room_subjects (room_id, subject_id) VALUES (v_room1, 4);
    EXCEPTION WHEN check_violation THEN
        v_caught := true;
    END;
    ASSERT v_caught, 'TEST 2a FAILED: PHY must not be allowed in a GATE-CS room';

    v_caught := false;
    BEGIN
        UPDATE study_rooms SET exam_id = 2 WHERE room_id = v_room1;
    EXCEPTION WHEN object_not_in_prerequisite_state THEN
        v_caught := true;
    END;
    ASSERT v_caught, 'TEST 2b FAILED: changing exam_id after subjects exist must fail';
    RAISE NOTICE 'PASS 2: Exam-scoped room_subjects enforced';

    -- 3. Required unique pair: (question_id, version_no)
    v_caught := false;
    BEGIN
        INSERT INTO question_versions (
            question_id, version_no, question_type, question_text, marks, negative_marks, difficulty
        ) VALUES (v_q1, 1, 'MCQ', 'Duplicate v1', 1, 0.3333, 'easy');
    EXCEPTION WHEN unique_violation THEN
        v_caught := true;
    END;
    ASSERT v_caught, 'TEST 3 FAILED: duplicate (question_id, version_no) must fail';
    RAISE NOTICE 'PASS 3: UNIQUE (question_id, version_no) enforced';

    -- 4. Required unique pair: (room_id, version_no) on timetables
    v_caught := false;
    BEGIN
        INSERT INTO timetables (room_id, version_no, week_start, week_end, status, change_reason)
        VALUES (v_room1, 1, CURRENT_DATE + 7, CURRENT_DATE + 13, 'archived', 'Duplicate v1');
    EXCEPTION WHEN unique_violation THEN
        v_caught := true;
    END;
    ASSERT v_caught, 'TEST 4 FAILED: duplicate (room_id, version_no) must fail';
    RAISE NOTICE 'PASS 4: UNIQUE (room_id, version_no) enforced';

    -- 5. nat_min must not exceed nat_max
    v_caught := false;
    BEGIN
        INSERT INTO question_versions (
            question_id, version_no, question_type, question_text,
            marks, negative_marks, difficulty, nat_min, nat_max
        ) VALUES (v_q1, 2, 'NAT', 'Bad NAT bounds', 2, 0, 'easy', 5.0, 4.0);
    EXCEPTION WHEN check_violation THEN
        v_caught := true;
    END;
    ASSERT v_caught, 'TEST 5a FAILED: nat_min > nat_max must fail';

    v_caught := false;
    BEGIN
        INSERT INTO question_versions (
            question_id, version_no, question_type, question_text,
            marks, negative_marks, difficulty, nat_min, nat_max
        ) VALUES (v_q1, 2, 'MCQ', 'MCQ with NAT bounds', 1, 0.3333, 'easy', 1.0, 2.0);
    EXCEPTION WHEN check_violation THEN
        v_caught := true;
    END;
    ASSERT v_caught, 'TEST 5b FAILED: MCQ with NAT bounds must fail';
    RAISE NOTICE 'PASS 5: nat_min <= nat_max and NAT-only bounds enforced';

    -- 6. Configurable level thresholds exact boundaries
    ASSERT resolve_mastery_level(49.99)  = 'weak',     '49.99 should be weak';
    ASSERT resolve_mastery_level(50.00)  = 'moderate', '50.00 should be moderate';
    ASSERT resolve_mastery_level(75.00)  = 'moderate', '75.00 should be moderate';
    ASSERT resolve_mastery_level(75.01)  = 'strong',   '75.01 should be strong';
    RAISE NOTICE 'PASS 6: Level threshold boundaries verified';

    -- 7. Cross-room timetable mismatch on quizzes rejected
    v_caught := false;
    BEGIN
        INSERT INTO quizzes (room_id, timetable_id, quiz_type, scheduled_date, duration_minutes)
        VALUES (v_room1, v_tt2, 'daily', CURRENT_DATE, 20);
    EXCEPTION WHEN check_violation THEN
        v_caught := true;
    END;
    ASSERT v_caught, 'TEST 7 FAILED: room1 quiz linked to room2 timetable must fail';
    RAISE NOTICE 'PASS 7: Cross-room quiz/timetable mismatch rejected';

    -- 8. Required unique pair (attempt_id, version_id) + selected option must match question
    INSERT INTO quizzes (room_id, timetable_id, quiz_type, scheduled_date, duration_minutes)
    VALUES (v_room1, v_tt1, 'daily', CURRENT_DATE, 20)
    RETURNING quiz_id INTO v_quiz1;

    INSERT INTO quiz_questions (quiz_id, version_id, position) VALUES
        (v_quiz1, v_q1_v1, 1),
        (v_quiz1, v_q4_nat_v1, 2);

    INSERT INTO quiz_attempts (quiz_id) VALUES (v_quiz1) RETURNING attempt_id INTO v_att1;

    INSERT INTO attempt_answers (attempt_id, version_id)
    VALUES (v_att1, v_q1_v1)
    RETURNING answer_id INTO v_ans_id;

    v_caught := false;
    BEGIN
        INSERT INTO attempt_answers (attempt_id, version_id) VALUES (v_att1, v_q1_v1);
    EXCEPTION WHEN unique_violation THEN
        v_caught := true;
    END;
    ASSERT v_caught, 'TEST 8a FAILED: duplicate (attempt_id, version_id) must fail';

    v_caught := false;
    BEGIN
        -- Pick an option belonging to Q02 while answering Q01!
        INSERT INTO answer_options (answer_id, option_id) VALUES (v_ans_id, v_q2_opt_a);
    EXCEPTION WHEN check_violation THEN
        v_caught := true;
    END;
    ASSERT v_caught, 'TEST 8b FAILED: option from wrong question must fail';

    -- NAT answer cannot have selected options
    INSERT INTO attempt_answers (attempt_id, version_id, nat_answer)
    VALUES (v_att1, v_q4_nat_v1, 2.66)
    RETURNING answer_id INTO v_ans_id;

    v_caught := false;
    BEGIN
        INSERT INTO answer_options (answer_id, option_id) VALUES (v_ans_id, v_q1_opt_a);
    EXCEPTION WHEN check_violation THEN
        v_caught := true;
    END;
    ASSERT v_caught, 'TEST 8c FAILED: NAT answer with selected option must fail';
    RAISE NOTICE 'PASS 8: UNIQUE (attempt_id, version_id) & option-question matching enforced';

    -- 9. Cross-room topic & attempt isolation in mastery_history / study_tasks
    INSERT INTO quizzes (room_id, timetable_id, quiz_type, scheduled_date, duration_minutes)
    VALUES (v_room2, v_tt2, 'daily', CURRENT_DATE, 20)
    RETURNING quiz_id INTO v_quiz2;
    INSERT INTO quiz_attempts (quiz_id) VALUES (v_quiz2) RETURNING attempt_id INTO v_att2;

    v_caught := false;
    BEGIN
        INSERT INTO mastery_history (room_id, topic_id, attempt_id, mastery_percent, level)
        VALUES (v_room1, 1, v_att2, 70.00, 'moderate');
    EXCEPTION WHEN check_violation THEN
        v_caught := true;
    END;
    ASSERT v_caught, 'TEST 9a FAILED: room2 attempt logged into room1 mastery_history must fail';

    v_caught := false;
    BEGIN
        INSERT INTO study_tasks (timetable_id, topic_id, task_date, task_type, planned_minutes)
        VALUES (v_tt1, 6, CURRENT_DATE, 'learn', 30); -- topic 6 is PHY (not in room1!)
    EXCEPTION WHEN check_violation THEN
        v_caught := true;
    END;
    ASSERT v_caught, 'TEST 9b FAILED: PHY task in GATE-CS room must fail';
    RAISE NOTICE 'PASS 9: Room isolation on study_tasks & mastery_history verified';

    -- 10. Deferred daily study cap check (room1 already at 240/240 min on CURRENT_DATE)
    v_caught := false;
    BEGIN
        INSERT INTO study_tasks (timetable_id, topic_id, task_date, task_type, planned_minutes)
        VALUES (v_tt1, 1, CURRENT_DATE, 'revise', 15);
        SET CONSTRAINTS trg_check_daily_study_cap IMMEDIATE;
    EXCEPTION WHEN check_violation THEN
        v_caught := true;
    END;
    ASSERT v_caught, 'TEST 10 FAILED: exceeding daily_study_hours * 60 must fail';
    RAISE NOTICE 'PASS 10: Daily study hour cap enforced';

    -- 11. Question exam-subject consistency & quiz room exam matching
    v_caught := false;
    BEGIN
        -- Topic 6 is PHY (JEE-MAIN only), cannot attach to GATE-CS (exam_id=1)
        INSERT INTO questions (topic_id, exam_id, source_paper)
        VALUES (6, 1, 'BAD-EXAM-TOPIC');
    EXCEPTION WHEN check_violation THEN
        v_caught := true;
    END;
    ASSERT v_caught, 'TEST 11a FAILED: question topic/exam mismatch must fail';

    v_caught := false;
    BEGIN
        -- Q15 is MATH (shared topic) but belongs to JEE-MAIN (exam_id=2), not GATE-CS room1!
        INSERT INTO quiz_questions (quiz_id, version_id, position)
        VALUES (v_quiz1, '60000000-0000-4000-8000-000000000015', 3);
    EXCEPTION WHEN check_violation THEN
        v_caught := true;
    END;
    ASSERT v_caught, 'TEST 11b FAILED: JEE-MAIN question in GATE-CS quiz must fail';
    RAISE NOTICE 'PASS 11: Question exam_id enforced on questions and quizzes';

    -- 12. UNIQUE based_on_summary_id (one weekly summary leads to at most one timetable)
    INSERT INTO weekly_summaries (
        timetable_id, average_score_percent, planned_minutes,
        actual_minutes, completion_percent, remarks
    ) VALUES (v_tt1, 70.00, 240, 200, 83.33, 'Week 1 summary')
    RETURNING summary_id INTO v_sum_id;

    UPDATE timetables SET status = 'archived' WHERE timetable_id = v_tt1;

    INSERT INTO timetables (
        room_id, version_no, week_start, week_end, status, based_on_summary_id, change_reason
    ) VALUES (
        v_room1, 2, CURRENT_DATE + 7, CURRENT_DATE + 13, 'active', v_sum_id, 'Week 2 from summary'
    );

    v_caught := false;
    BEGIN
        INSERT INTO timetables (
            room_id, version_no, week_start, week_end, status, based_on_summary_id, change_reason
        ) VALUES (
            v_room1, 3, CURRENT_DATE + 14, CURRENT_DATE + 20, 'archived', v_sum_id, 'Duplicate summary link'
        );
    EXCEPTION WHEN unique_violation THEN
        v_caught := true;
    END;
    ASSERT v_caught, 'TEST 12 FAILED: duplicate based_on_summary_id must fail';
    RAISE NOTICE 'PASS 12: UNIQUE (based_on_summary_id) enforced (1:1 summary -> timetable)';

    RAISE NOTICE '--- ALL CONSTRAINT & ISOLATION TESTS PASSED ---';
END;
$$;

ROLLBACK;
