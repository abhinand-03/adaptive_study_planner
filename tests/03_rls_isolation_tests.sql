-- =============================================================================
-- Test Suite 03: Two-Student Row-Level Security (RLS) Isolation Proof
-- Runs inside a transaction using non-owner NOBYPASSRLS role app_backend_rw
-- and rolls back cleanly so no test data persists.
--
-- Scenario:
--   - Register Student A and Student B via pre-login helper register_student().
--   - Student A creates 2 active rooms for DIFFERENT exams (GATE-CS, JEE-MAIN).
--   - Confirm unset app.current_student_id fails closed (0 rows visible).
--   - Confirm Student A sees both rooms and their subjects/timetables/tasks/quizzes.
--   - Confirm Student B sees 0 of Student A's rows and cannot INSERT/UPDATE/DELETE
--     or grade/update mastery on Student A's room data.
-- =============================================================================

BEGIN;

-- Switch to the real application runtime role (must have NOBYPASSRLS).
SET LOCAL ROLE app_backend_rw;

DO $$
DECLARE
    v_stu_a     UUID;
    v_stu_b     UUID;
    v_login_rec RECORD;
    v_room_a1   UUID;
    v_room_a2   UUID;
    v_tt_a1     UUID;
    v_quiz_a1   UUID;
    v_att_a1    UUID;
    v_cnt       INTEGER;
    v_row_cnt   INTEGER;
    v_caught    BOOLEAN;
    v_bypass    BOOLEAN;
BEGIN
    RAISE NOTICE '--- Running Two-Student RLS Isolation Proof ---';

    -- 0. Verify app_backend_rw cannot bypass RLS
    SELECT rolbypassrls INTO v_bypass FROM pg_roles WHERE rolname = 'app_backend_rw';
    ASSERT v_bypass = false, 'TEST 0 FAILED: app_backend_rw must have NOBYPASSRLS';
    RAISE NOTICE 'PASS 0: app_backend_rw has rolbypassrls = false';

    -- 1. Register two students pre-login (app.current_student_id is unset)
    PERFORM set_config('app.current_student_id', '', true);

    SELECT student_id INTO v_stu_a
    FROM register_student(
        'RLS Student A',
        'rls.student.a@example.com',
        '$argon2id$v=19$m=65536,t=3,p=4$DUMMYRLSSALTAAAA$DUMMYRLSHASHA000000000000000001',
        'Test College', 'CSE', 2027
    );

    SELECT student_id INTO v_stu_b
    FROM register_student(
        'RLS Student B',
        'rls.student.b@example.com',
        '$argon2id$v=19$m=65536,t=3,p=4$DUMMYRLSSALTBBBB$DUMMYRLSHASHB000000000000000002',
        'Test College', 'ECE', 2027
    );

    -- Confirm pre-login lookup works for authentication
    SELECT * INTO v_login_rec FROM get_student_for_login('rls.student.a@example.com');
    ASSERT v_login_rec.student_id = v_stu_a, 'TEST 1 FAILED: login lookup did not find Student A';

    -- Fail-closed check: with app.current_student_id unset, app sees 0 students & 0 rooms
    SELECT COUNT(*) INTO v_cnt FROM students;
    ASSERT v_cnt = 0, FORMAT('TEST 1b FAILED: unset student context saw %s students', v_cnt);
    SELECT COUNT(*) INTO v_cnt FROM study_rooms;
    ASSERT v_cnt = 0, FORMAT('TEST 1c FAILED: unset student context saw %s rooms', v_cnt);
    RAISE NOTICE 'PASS 1: Pre-login register/lookup work and unset context fails closed';

    -- 2. Log in as Student A and create TWO rooms for DIFFERENT exams
    PERFORM set_config('app.current_student_id', v_stu_a::text, true);

    INSERT INTO study_rooms (student_id, exam_id, room_name, exam_date, daily_study_hours, status)
    VALUES (v_stu_a, 1, 'Student A GATE-CS Room', CURRENT_DATE + 60, 4.00, 'active')
    RETURNING room_id INTO v_room_a1;

    INSERT INTO study_rooms (student_id, exam_id, room_name, exam_date, daily_study_hours, status)
    VALUES (v_stu_a, 2, 'Student A JEE-MAIN Room', CURRENT_DATE + 90, 2.00, 'active')
    RETURNING room_id INTO v_room_a2;

    INSERT INTO room_subjects (room_id, subject_id) VALUES
        (v_room_a1, 1), -- OS in GATE-CS
        (v_room_a2, 4); -- PHY in JEE-MAIN

    v_tt_a1 := create_next_timetable_version(
        v_room_a1, CURRENT_DATE, CURRENT_DATE + 6, 'Student A initial GATE plan'
    );

    INSERT INTO study_tasks (timetable_id, topic_id, task_date, task_type, planned_minutes)
    VALUES (v_tt_a1, 1, CURRENT_DATE, 'learn', 60);

    INSERT INTO quizzes (room_id, timetable_id, quiz_type, scheduled_date, duration_minutes)
    VALUES (v_room_a1, v_tt_a1, 'daily', CURRENT_DATE, 15)
    RETURNING quiz_id INTO v_quiz_a1;

    INSERT INTO quiz_questions (quiz_id, version_id, position)
    VALUES (v_quiz_a1, '60000000-0000-4000-8000-000000000001', 1);

    INSERT INTO quiz_attempts (quiz_id)
    VALUES (v_quiz_a1)
    RETURNING attempt_id INTO v_att_a1;

    INSERT INTO topic_mastery (room_id, topic_id, mastery_percent, level)
    VALUES (v_room_a1, 1, 55.00, 'moderate');

    -- Student A MUST see BOTH of their own rooms
    SELECT COUNT(*) INTO v_cnt FROM study_rooms;
    ASSERT v_cnt = 2, FORMAT('TEST 2a FAILED: Student A expected 2 rooms, saw %s', v_cnt);

    SELECT COUNT(*) INTO v_cnt FROM v_active_quiz_questions WHERE quiz_id = v_quiz_a1;
    ASSERT v_cnt = 1, FORMAT('TEST 2b FAILED: Student A expected 1 active quiz question, saw %s', v_cnt);
    RAISE NOTICE 'PASS 2: Student A created and sees both rooms (GATE-CS & JEE-MAIN) and room data';

    -- 3. Switch session to Student B: must see NONE of Student A's data
    PERFORM set_config('app.current_student_id', v_stu_b::text, true);

    SELECT COUNT(*) INTO v_cnt FROM study_rooms WHERE room_id IN (v_room_a1, v_room_a2);
    ASSERT v_cnt = 0, 'TEST 3a FAILED: Student B saw Student A rooms';

    SELECT COUNT(*) INTO v_cnt FROM room_subjects WHERE room_id IN (v_room_a1, v_room_a2);
    ASSERT v_cnt = 0, 'TEST 3b FAILED: Student B saw Student A room_subjects';

    SELECT COUNT(*) INTO v_cnt FROM timetables WHERE room_id = v_room_a1;
    ASSERT v_cnt = 0, 'TEST 3c FAILED: Student B saw Student A timetables';

    SELECT COUNT(*) INTO v_cnt FROM study_tasks WHERE timetable_id = v_tt_a1;
    ASSERT v_cnt = 0, 'TEST 3d FAILED: Student B saw Student A study_tasks';

    SELECT COUNT(*) INTO v_cnt FROM quizzes WHERE quiz_id = v_quiz_a1;
    ASSERT v_cnt = 0, 'TEST 3e FAILED: Student B saw Student A quizzes';

    SELECT COUNT(*) INTO v_cnt FROM quiz_attempts WHERE attempt_id = v_att_a1;
    ASSERT v_cnt = 0, 'TEST 3f FAILED: Student B saw Student A quiz_attempts';

    SELECT COUNT(*) INTO v_cnt FROM topic_mastery WHERE room_id = v_room_a1;
    ASSERT v_cnt = 0, 'TEST 3g FAILED: Student B saw Student A topic_mastery';

    SELECT COUNT(*) INTO v_cnt FROM v_active_quiz_questions WHERE quiz_id = v_quiz_a1;
    ASSERT v_cnt = 0, 'TEST 3h FAILED: Student B saw Student A questions via view';

    SELECT COUNT(*) INTO v_cnt FROM v_student_profiles WHERE student_id = v_stu_a;
    ASSERT v_cnt = 0, 'TEST 3i FAILED: Student B saw Student A profile via view';
    RAISE NOTICE 'PASS 3: Student B cannot read any of Student A rooms, data, or views';

    -- 4. Student B cannot UPDATE, DELETE, or INSERT into Student A's rooms
    UPDATE study_rooms SET room_name = 'Hijacked' WHERE room_id = v_room_a1;
    GET DIAGNOSTICS v_row_cnt = ROW_COUNT;
    ASSERT v_row_cnt = 0, 'TEST 4a FAILED: Student B updated Student A room';

    DELETE FROM study_rooms WHERE room_id = v_room_a1;
    GET DIAGNOSTICS v_row_cnt = ROW_COUNT;
    ASSERT v_row_cnt = 0, 'TEST 4b FAILED: Student B deleted Student A room';

    UPDATE topic_mastery SET mastery_percent = 0.00 WHERE room_id = v_room_a1;
    GET DIAGNOSTICS v_row_cnt = ROW_COUNT;
    ASSERT v_row_cnt = 0, 'TEST 4c FAILED: Student B modified Student A topic_mastery';

    v_caught := false;
    BEGIN
        INSERT INTO study_rooms (student_id, exam_id, room_name, exam_date, daily_study_hours)
        VALUES (v_stu_a, 1, 'Spoofed Room', CURRENT_DATE + 30, 1.00);
    EXCEPTION WHEN insufficient_privilege THEN
        v_caught := true;
    END;
    ASSERT v_caught, 'TEST 4d FAILED: Student B inserted a room owned by Student A';

    v_caught := false;
    BEGIN
        INSERT INTO study_tasks (timetable_id, topic_id, task_date, task_type, planned_minutes)
        VALUES (v_tt_a1, 1, CURRENT_DATE, 'learn', 30);
    EXCEPTION WHEN insufficient_privilege THEN
        v_caught := true;
    END;
    ASSERT v_caught, 'TEST 4e FAILED: Student B inserted a task into Student A timetable';

    v_caught := false;
    BEGIN
        PERFORM score_attempt(v_att_a1, now());
    EXCEPTION WHEN insufficient_privilege THEN
        v_caught := true;
    END;
    ASSERT v_caught, 'TEST 4f FAILED: Student B scored Student A attempt';
    RAISE NOTICE 'PASS 4: Student B cannot insert, update, delete, or score Student A data';

    -- 5. Confirm Student A's rooms are completely untouched
    PERFORM set_config('app.current_student_id', v_stu_a::text, true);
    ASSERT (SELECT room_name FROM study_rooms WHERE room_id = v_room_a1) = 'Student A GATE-CS Room',
        'TEST 5a FAILED: Student A room was altered!';
    ASSERT (SELECT COUNT(*) FROM study_rooms) = 2,
        'TEST 5b FAILED: Student A should still have 2 intact rooms';
    RAISE NOTICE 'PASS 5: Student A rooms remain untouched and intact';

    RAISE NOTICE '--- ALL TWO-STUDENT RLS ISOLATION TESTS PASSED ---';
END;
$$;

ROLLBACK;
