-- =============================================================================
-- Seed 001: DUMMY DATA (DEVELOPMENT & TESTING ONLY)
-- Contains:
--   - 2 students (placeholder Argon2id hashes, NOT real credentials)
--   - 2 exams (GATE-CS, JEE-MAIN)
--   - 4 subjects (OS, DBMS, MATH shared by both exams, PHY only in JEE-MAIN)
--   - 6 topics (with 1 subtopic example possible via parent_topic_id)
--   - 3 active study rooms (Aarav owns 2 active rooms; Priya owns 1)
--   - 20 dummy questions (10 MCQ, 5 MSQ, 5 NAT) with exam-specific marks/negatives
--   - Active timetables, today's tasks across both of Aarav's rooms, and mastery rows
-- =============================================================================

BEGIN;

-- -----------------------------------------------------------------------------
-- 1. Students (2)
-- -----------------------------------------------------------------------------
INSERT INTO students (student_id, full_name, email, password_hash, college, branch, graduation_year) VALUES
    ('10000000-0000-4000-8000-000000000001', 'Aarav Sharma (DUMMY)', 'aarav.dummy@example.com',
     '$argon2id$v=19$m=65536,t=3,p=4$DUMMYAARAVSALT123$DUMMYAARAVHASHNOTFORPRODUCTION01',
     'NIT Trichy (DUMMY)', 'CSE', 2027),
    ('10000000-0000-4000-8000-000000000002', 'Priya Nair (DUMMY)', 'priya.dummy@example.com',
     '$argon2id$v=19$m=65536,t=3,p=4$DUMMYPRIYASALT123$DUMMYPRIYAHASHNOTFORPRODUCTION02',
     'IIT Madras (DUMMY)', 'EE', 2027)
ON CONFLICT (email) DO NOTHING;

-- -----------------------------------------------------------------------------
-- 2. Exams (2), Subjects (4), Exam-Subject mapping, Topics (6)
-- -----------------------------------------------------------------------------
INSERT INTO exams (exam_id, code, name) VALUES
    (1, 'GATE-CS',  'GATE Computer Science (DUMMY)'),
    (2, 'JEE-MAIN', 'JEE Main Engineering (DUMMY)')
ON CONFLICT (exam_id) DO NOTHING;

SELECT setval(pg_get_serial_sequence('exams', 'exam_id'), COALESCE((SELECT MAX(exam_id) FROM exams), 1));

INSERT INTO subjects (subject_id, code, name) VALUES
    (1, 'OS',   'Operating Systems'),
    (2, 'DBMS', 'Database Management Systems'),
    (3, 'MATH', 'Mathematics'),
    (4, 'PHY',  'Physics')
ON CONFLICT (subject_id) DO NOTHING;

SELECT setval(pg_get_serial_sequence('subjects', 'subject_id'), COALESCE((SELECT MAX(subject_id) FROM subjects), 1));

-- OS & DBMS -> GATE-CS; MATH -> both exams; PHY -> JEE-MAIN only
INSERT INTO exam_subjects (exam_id, subject_id) VALUES
    (1, 1),
    (1, 2),
    (1, 3),
    (2, 3),
    (2, 4)
ON CONFLICT DO NOTHING;

INSERT INTO topics (topic_id, subject_id, parent_topic_id, name) VALUES
    (1, 1, NULL, 'CPU Scheduling'),
    (2, 1, NULL, 'Process Synchronization & Deadlocks'),
    (3, 2, NULL, 'Normalization & Functional Dependencies'),
    (4, 2, NULL, 'Transactions & Concurrency Control'),
    (5, 3, NULL, 'Linear Algebra'),
    (6, 4, NULL, 'Electrostatics')
ON CONFLICT (topic_id) DO NOTHING;

SELECT setval(pg_get_serial_sequence('topics', 'topic_id'), COALESCE((SELECT MAX(topic_id) FROM topics), 1));

-- -----------------------------------------------------------------------------
-- 3. Study Rooms: Aarav has 2 active rooms; Priya has 1 active room
-- -----------------------------------------------------------------------------
INSERT INTO study_rooms (room_id, student_id, exam_id, room_name, exam_date, daily_study_hours, status) VALUES
    ('20000000-0000-4000-8000-000000000001', '10000000-0000-4000-8000-000000000001',
     1, 'Aarav GATE CS 2027 (DUMMY)', CURRENT_DATE + 45, 4.00, 'active'),
    ('20000000-0000-4000-8000-000000000002', '10000000-0000-4000-8000-000000000001',
     2, 'Aarav JEE Main Practice (DUMMY)', CURRENT_DATE + 75, 2.50, 'active'),
    ('20000000-0000-4000-8000-000000000003', '10000000-0000-4000-8000-000000000002',
     1, 'Priya GATE CS 2027 (DUMMY)', CURRENT_DATE + 60, 3.00, 'active')
ON CONFLICT (room_id) DO NOTHING;

INSERT INTO room_subjects (room_id, subject_id) VALUES
    -- Aarav Room 1 (GATE-CS): OS, DBMS, MATH
    ('20000000-0000-4000-8000-000000000001', 1),
    ('20000000-0000-4000-8000-000000000001', 2),
    ('20000000-0000-4000-8000-000000000001', 3),
    -- Aarav Room 2 (JEE-MAIN): MATH, PHY
    ('20000000-0000-4000-8000-000000000002', 3),
    ('20000000-0000-4000-8000-000000000002', 4),
    -- Priya Room 1 (GATE-CS): OS, DBMS
    ('20000000-0000-4000-8000-000000000003', 1),
    ('20000000-0000-4000-8000-000000000003', 2)
ON CONFLICT DO NOTHING;

-- -----------------------------------------------------------------------------
-- 4. Questions (20 DUMMY questions: 10 MCQ, 5 MSQ, 5 NAT)
-- -----------------------------------------------------------------------------
INSERT INTO questions (question_id, topic_id, exam_id, source_paper, exam_year, question_number, is_active) VALUES
    -- Topic 1: CPU Scheduling (Q01-Q04, GATE-CS = 1)
    ('50000000-0000-4000-8000-000000000001', 1, 1, 'DUMMY-GATE-CS', 2021, 1, true),
    ('50000000-0000-4000-8000-000000000002', 1, 1, 'DUMMY-GATE-CS', 2022, 2, true),
    ('50000000-0000-4000-8000-000000000003', 1, 1, 'DUMMY-GATE-CS', 2023, 3, true),
    ('50000000-0000-4000-8000-000000000004', 1, 1, 'DUMMY-GATE-CS', 2024, 4, true),
    -- Topic 2: Sync & Deadlocks (Q05-Q07, GATE-CS = 1)
    ('50000000-0000-4000-8000-000000000005', 2, 1, 'DUMMY-GATE-CS', 2020, 5, true),
    ('50000000-0000-4000-8000-000000000006', 2, 1, 'DUMMY-GATE-CS', 2023, 6, true),
    ('50000000-0000-4000-8000-000000000007', 2, 1, 'DUMMY-GATE-CS', 2024, 7, true),
    -- Topic 3: Normalization (Q08-Q10, GATE-CS = 1)
    ('50000000-0000-4000-8000-000000000008', 3, 1, 'DUMMY-GATE-CS', 2021, 8, true),
    ('50000000-0000-4000-8000-000000000009', 3, 1, 'DUMMY-GATE-CS', 2023, 9, true),
    ('50000000-0000-4000-8000-000000000010', 3, 1, 'DUMMY-GATE-CS', 2024, 10, true),
    -- Topic 4: Transactions (Q11-Q13, GATE-CS = 1)
    ('50000000-0000-4000-8000-000000000011', 4, 1, 'DUMMY-GATE-CS', 2022, 11, true),
    ('50000000-0000-4000-8000-000000000012', 4, 1, 'DUMMY-GATE-CS', 2024, 12, true),
    ('50000000-0000-4000-8000-000000000013', 4, 1, 'DUMMY-GATE-CS', 2025, 13, true),
    -- Topic 5: Linear Algebra (shared subject: Q14/Q16 GATE-CS=1, Q15/Q17 JEE-MAIN=2)
    ('50000000-0000-4000-8000-000000000014', 5, 1, 'DUMMY-GATE-CS',  2021, 14, true),
    ('50000000-0000-4000-8000-000000000015', 5, 2, 'DUMMY-JEE-MAIN', 2023, 15, true),
    ('50000000-0000-4000-8000-000000000016', 5, 1, 'DUMMY-GATE-CS',  2024, 16, true),
    ('50000000-0000-4000-8000-000000000017', 5, 2, 'DUMMY-JEE-MAIN', 2025, 17, true),
    -- Topic 6: Electrostatics (Q18-Q20, JEE-MAIN = 2: +4/-1 MCQ)
    ('50000000-0000-4000-8000-000000000018', 6, 2, 'DUMMY-JEE-MAIN', 2022, 18, true),
    ('50000000-0000-4000-8000-000000000019', 6, 2, 'DUMMY-JEE-MAIN', 2023, 19, true),
    ('50000000-0000-4000-8000-000000000020', 6, 2, 'DUMMY-JEE-MAIN', 2025, 20, true)
ON CONFLICT (question_id) DO NOTHING;

INSERT INTO question_versions (
    version_id, question_id, version_no, question_type, question_text,
    image_path, marks, negative_marks, difficulty, nat_min, nat_max, explanation
) VALUES
    -- Topic 1: CPU Scheduling
    ('60000000-0000-4000-8000-000000000001', '50000000-0000-4000-8000-000000000001', 1, 'MCQ',
     '[DUMMY] Which CPU scheduling algorithm minimizes average waiting time for equal arrival times?',
     NULL, 1.0000, 0.3333, 'easy', NULL, NULL, 'DUMMY: SJF minimizes average waiting time when processes arrive together.'),
    ('60000000-0000-4000-8000-000000000002', '50000000-0000-4000-8000-000000000002', 1, 'MCQ',
     '[DUMMY] Round Robin with a time quantum larger than every burst behaves like:',
     '/images/dummy/rr_q02.png', 2.0000, 0.6667, 'medium', NULL, NULL, 'DUMMY: Each process finishes in one turn, equivalent to FCFS.'),
    ('60000000-0000-4000-8000-000000000003', '50000000-0000-4000-8000-000000000003', 1, 'MSQ',
     '[DUMMY] Which scheduling algorithms can suffer from starvation?',
     NULL, 2.0000, 0.0000, 'medium', NULL, NULL, 'DUMMY: SJF, Priority, and SRTF can starve jobs; Round Robin cannot.'),
    ('60000000-0000-4000-8000-000000000004', '50000000-0000-4000-8000-000000000004', 1, 'NAT',
     '[DUMMY] Three processes arrive at t=0 with bursts 2, 4, 6 ms. Average waiting time under SJF (ms)?',
     NULL, 2.0000, 0.0000, 'easy', 2.650000, 2.680000, 'DUMMY: (0 + 2 + 6) / 3 = 2.667 ms.'),

    -- Topic 2: Sync & Deadlocks
    ('60000000-0000-4000-8000-000000000005', '50000000-0000-4000-8000-000000000005', 1, 'MCQ',
     '[DUMMY] Which is NOT one of Coffman''s four necessary deadlock conditions?',
     NULL, 1.0000, 0.3333, 'easy', NULL, NULL, 'DUMMY: No preemption is required; preemption allowed breaks deadlock.'),
    ('60000000-0000-4000-8000-000000000006', '50000000-0000-4000-8000-000000000006', 1, 'MSQ',
     '[DUMMY] Which techniques prevent or avoid deadlocks?',
     '/images/dummy/rag_q06.png', 2.0000, 0.0000, 'hard', NULL, NULL, 'DUMMY: Banker''s algorithm avoids deadlock; resource ordering prevents circular wait.'),
    ('60000000-0000-4000-8000-000000000007', '50000000-0000-4000-8000-000000000007', 1, 'NAT',
     '[DUMMY] 3 processes each need at most 4 instances of resource R. Minimum instances for deadlock-free execution?',
     NULL, 1.0000, 0.0000, 'medium', 10.000000, 10.000000, 'DUMMY: 3*(4-1) + 1 = 10.'),

    -- Topic 3: Normalization
    ('60000000-0000-4000-8000-000000000008', '50000000-0000-4000-8000-000000000008', 1, 'MCQ',
     '[DUMMY] Every binary relation (2 attributes) is always in:',
     NULL, 1.0000, 0.3333, 'easy', NULL, NULL, 'DUMMY: A 2-attribute relation cannot violate BCNF.'),
    ('60000000-0000-4000-8000-000000000009', '50000000-0000-4000-8000-000000000009', 1, 'MSQ',
     '[DUMMY] Which statements about BCNF and 3NF are TRUE?',
     NULL, 2.0000, 0.0000, 'hard', NULL, NULL, 'DUMMY: Every BCNF relation is in 3NF, and BCNF always gives lossless join.'),
    ('60000000-0000-4000-8000-000000000010', '50000000-0000-4000-8000-000000000010', 1, 'NAT',
     '[DUMMY] For R(A,B,C,D) with {A->B, B->C, C->D}, how many candidate keys exist?',
     NULL, 1.0000, 0.0000, 'easy', 1.000000, 1.000000, 'DUMMY: Only {A} is a candidate key.'),

    -- Topic 4: Transactions
    ('60000000-0000-4000-8000-000000000011', '50000000-0000-4000-8000-000000000011', 1, 'MCQ',
     '[DUMMY] Strict 2PL guarantees schedules that are:',
     NULL, 1.0000, 0.3333, 'easy', NULL, NULL, 'DUMMY: Strict 2PL ensures conflict serializable and strict schedules.'),
    ('60000000-0000-4000-8000-000000000012', '50000000-0000-4000-8000-000000000012', 1, 'MSQ',
     '[DUMMY] Which protocols guarantee conflict serializability?',
     NULL, 2.0000, 0.0000, 'hard', NULL, NULL, 'DUMMY: Basic 2PL, Strict 2PL, and Basic Timestamp Ordering.'),
    ('60000000-0000-4000-8000-000000000013', '50000000-0000-4000-8000-000000000013', 1, 'NAT',
     '[DUMMY] How many serial schedules exist for 4 concurrent transactions?',
     NULL, 1.0000, 0.0000, 'easy', 24.000000, 24.000000, 'DUMMY: 4! = 24.'),

    -- Topic 5: Linear Algebra (mixed GATE-style & JEE-style marks/negatives!)
    ('60000000-0000-4000-8000-000000000014', '50000000-0000-4000-8000-000000000014', 1, 'MCQ',
     '[DUMMY] The determinant of a 3x3 identity matrix is:',
     NULL, 1.0000, 0.3333, 'easy', NULL, NULL, 'DUMMY: det(I_3) = 1.'),
    ('60000000-0000-4000-8000-000000000015', '50000000-0000-4000-8000-000000000015', 1, 'MCQ',
     '[DUMMY] If A is an invertible 2x2 matrix with det(A) = 5, what is det(2A)?',
     NULL, 4.0000, 1.0000, 'medium', NULL, NULL, 'DUMMY: det(kA) = k^n det(A) = 2^2 * 5 = 20.'),
    ('60000000-0000-4000-8000-000000000016', '50000000-0000-4000-8000-000000000016', 1, 'MSQ',
     '[DUMMY] Which matrices always have all real eigenvalues?',
     NULL, 2.0000, 0.0000, 'medium', NULL, NULL, 'DUMMY: Real symmetric and Hermitian matrices always have real eigenvalues.'),
    ('60000000-0000-4000-8000-000000000017', '50000000-0000-4000-8000-000000000017', 1, 'NAT',
     '[DUMMY] What is the rank of the 3x3 matrix whose every entry is 1?',
     NULL, 4.0000, 0.0000, 'easy', 1.000000, 1.000000, 'DUMMY: All rows are identical nonzero multiples, so rank = 1.'),

    -- Topic 6: Electrostatics (JEE-MAIN only: +4 / -1 MCQ)
    ('60000000-0000-4000-8000-000000000018', '50000000-0000-4000-8000-000000000018', 1, 'MCQ',
     '[DUMMY] The SI unit of electric field intensity is:',
     NULL, 4.0000, 1.0000, 'easy', NULL, NULL, 'DUMMY: Electric field E = F/q has unit N/C (or V/m).'),
    ('60000000-0000-4000-8000-000000000019', '50000000-0000-4000-8000-000000000019', 1, 'MCQ',
     '[DUMMY] Electric field inside a hollow spherical conductor in electrostatic equilibrium is:',
     NULL, 4.0000, 1.0000, 'medium', NULL, NULL, 'DUMMY: By Gauss''s law, enclosed charge is zero so E = 0.'),
    ('60000000-0000-4000-8000-000000000020', '50000000-0000-4000-8000-000000000020', 1, 'MCQ',
     '[DUMMY] Doubling the distance between two point charges scales the Coulomb force by:',
     NULL, 4.0000, 1.0000, 'easy', NULL, NULL, 'DUMMY: Inverse-square law gives F'' = F / 4.')
ON CONFLICT (question_id, version_no) DO NOTHING;

-- Options for all 15 MCQ/MSQ questions (60 rows; is_correct stored securely here)
INSERT INTO question_options (option_id, version_id, label, option_text, is_correct) VALUES
    -- Q01 (MCQ: B)
    ('70000000-0000-4000-8000-000000000101', '60000000-0000-4000-8000-000000000001', 'A', 'FCFS', false),
    ('70000000-0000-4000-8000-000000000102', '60000000-0000-4000-8000-000000000001', 'B', 'SJF', true),
    ('70000000-0000-4000-8000-000000000103', '60000000-0000-4000-8000-000000000001', 'C', 'Round Robin', false),
    ('70000000-0000-4000-8000-000000000104', '60000000-0000-4000-8000-000000000001', 'D', 'Priority', false),
    -- Q02 (MCQ: A)
    ('70000000-0000-4000-8000-000000000201', '60000000-0000-4000-8000-000000000002', 'A', 'FCFS', true),
    ('70000000-0000-4000-8000-000000000202', '60000000-0000-4000-8000-000000000002', 'B', 'SJF', false),
    ('70000000-0000-4000-8000-000000000203', '60000000-0000-4000-8000-000000000002', 'C', 'SRTF', false),
    ('70000000-0000-4000-8000-000000000204', '60000000-0000-4000-8000-000000000002', 'D', 'LIFO', false),
    -- Q03 (MSQ: A, B, D)
    ('70000000-0000-4000-8000-000000000301', '60000000-0000-4000-8000-000000000003', 'A', 'SJF', true),
    ('70000000-0000-4000-8000-000000000302', '60000000-0000-4000-8000-000000000003', 'B', 'Priority', true),
    ('70000000-0000-4000-8000-000000000303', '60000000-0000-4000-8000-000000000003', 'C', 'Round Robin', false),
    ('70000000-0000-4000-8000-000000000304', '60000000-0000-4000-8000-000000000003', 'D', 'SRTF', true),
    -- Q05 (MCQ: D)
    ('70000000-0000-4000-8000-000000000501', '60000000-0000-4000-8000-000000000005', 'A', 'Mutual Exclusion', false),
    ('70000000-0000-4000-8000-000000000502', '60000000-0000-4000-8000-000000000005', 'B', 'Hold and Wait', false),
    ('70000000-0000-4000-8000-000000000503', '60000000-0000-4000-8000-000000000005', 'C', 'Circular Wait', false),
    ('70000000-0000-4000-8000-000000000504', '60000000-0000-4000-8000-000000000005', 'D', 'Preemption Allowed', true),
    -- Q06 (MSQ: A, C)
    ('70000000-0000-4000-8000-000000000601', '60000000-0000-4000-8000-000000000006', 'A', 'Banker''s Algorithm', true),
    ('70000000-0000-4000-8000-000000000602', '60000000-0000-4000-8000-000000000006', 'B', 'Increasing CPU quantum', false),
    ('70000000-0000-4000-8000-000000000603', '60000000-0000-4000-8000-000000000006', 'C', 'Resource ordering', true),
    ('70000000-0000-4000-8000-000000000604', '60000000-0000-4000-8000-000000000006', 'D', 'Infinite buffering only', false),
    -- Q08 (MCQ: D)
    ('70000000-0000-4000-8000-000000000801', '60000000-0000-4000-8000-000000000008', 'A', '1NF only', false),
    ('70000000-0000-4000-8000-000000000802', '60000000-0000-4000-8000-000000000008', 'B', '2NF only', false),
    ('70000000-0000-4000-8000-000000000803', '60000000-0000-4000-8000-000000000008', 'C', '3NF but not BCNF', false),
    ('70000000-0000-4000-8000-000000000804', '60000000-0000-4000-8000-000000000008', 'D', 'BCNF', true),
    -- Q09 (MSQ: A, C)
    ('70000000-0000-4000-8000-000000000901', '60000000-0000-4000-8000-000000000009', 'A', 'Every BCNF relation is in 3NF', true),
    ('70000000-0000-4000-8000-000000000902', '60000000-0000-4000-8000-000000000009', 'B', 'Every 3NF relation is in BCNF', false),
    ('70000000-0000-4000-8000-000000000903', '60000000-0000-4000-8000-000000000009', 'C', 'BCNF guarantees lossless join', true),
    ('70000000-0000-4000-8000-000000000904', '60000000-0000-4000-8000-000000000009', 'D', 'BCNF preserves all FDs', false),
    -- Q11 (MCQ: C)
    ('70000000-0000-4000-8000-000000001101', '60000000-0000-4000-8000-000000000011', 'A', 'Deadlock-free only', false),
    ('70000000-0000-4000-8000-000000001102', '60000000-0000-4000-8000-000000000011', 'B', 'Unrecoverable', false),
    ('70000000-0000-4000-8000-000000001103', '60000000-0000-4000-8000-000000000011', 'C', 'Conflict serializable and strict', true),
    ('70000000-0000-4000-8000-000000001104', '60000000-0000-4000-8000-000000000011', 'D', 'View serializable only', false),
    -- Q12 (MSQ: A, B, D)
    ('70000000-0000-4000-8000-000000001201', '60000000-0000-4000-8000-000000000012', 'A', 'Basic 2PL', true),
    ('70000000-0000-4000-8000-000000001202', '60000000-0000-4000-8000-000000000012', 'B', 'Strict 2PL', true),
    ('70000000-0000-4000-8000-000000001203', '60000000-0000-4000-8000-000000000012', 'C', 'Read Uncommitted', false),
    ('70000000-0000-4000-8000-000000001204', '60000000-0000-4000-8000-000000000012', 'D', 'Basic Timestamp Ordering', true),
    -- Q14 (MCQ: A)
    ('70000000-0000-4000-8000-000000001401', '60000000-0000-4000-8000-000000000014', 'A', '1', true),
    ('70000000-0000-4000-8000-000000001402', '60000000-0000-4000-8000-000000000014', 'B', '3', false),
    ('70000000-0000-4000-8000-000000001403', '60000000-0000-4000-8000-000000000014', 'C', '0', false),
    ('70000000-0000-4000-8000-000000001404', '60000000-0000-4000-8000-000000000014', 'D', '9', false),
    -- Q15 (MCQ: C, +4 / -1)
    ('70000000-0000-4000-8000-000000001501', '60000000-0000-4000-8000-000000000015', 'A', '5', false),
    ('70000000-0000-4000-8000-000000001502', '60000000-0000-4000-8000-000000000015', 'B', '10', false),
    ('70000000-0000-4000-8000-000000001503', '60000000-0000-4000-8000-000000000015', 'C', '20', true),
    ('70000000-0000-4000-8000-000000001504', '60000000-0000-4000-8000-000000000015', 'D', '40', false),
    -- Q16 (MSQ: A, B)
    ('70000000-0000-4000-8000-000000001601', '60000000-0000-4000-8000-000000000016', 'A', 'Real symmetric matrix', true),
    ('70000000-0000-4000-8000-000000001602', '60000000-0000-4000-8000-000000000016', 'B', 'Hermitian matrix', true),
    ('70000000-0000-4000-8000-000000001603', '60000000-0000-4000-8000-000000000016', 'C', 'Skew-symmetric real matrix', false),
    ('70000000-0000-4000-8000-000000001604', '60000000-0000-4000-8000-000000000016', 'D', 'Orthogonal matrix', false),
    -- Q18 (MCQ: B, +4 / -1)
    ('70000000-0000-4000-8000-000000001801', '60000000-0000-4000-8000-000000000018', 'A', 'Joule', false),
    ('70000000-0000-4000-8000-000000001802', '60000000-0000-4000-8000-000000000018', 'B', 'N/C', true),
    ('70000000-0000-4000-8000-000000001803', '60000000-0000-4000-8000-000000000018', 'C', 'Coulomb', false),
    ('70000000-0000-4000-8000-000000001804', '60000000-0000-4000-8000-000000000018', 'D', 'Tesla', false),
    -- Q19 (MCQ: A, +4 / -1)
    ('70000000-0000-4000-8000-000000001901', '60000000-0000-4000-8000-000000000019', 'A', '0', true),
    ('70000000-0000-4000-8000-000000001902', '60000000-0000-4000-8000-000000000019', 'B', 'kq/R^2', false),
    ('70000000-0000-4000-8000-000000001903', '60000000-0000-4000-8000-000000000019', 'C', 'kq/R', false),
    ('70000000-0000-4000-8000-000000001904', '60000000-0000-4000-8000-000000000019', 'D', 'Infinite', false),
    -- Q20 (MCQ: D, +4 / -1)
    ('70000000-0000-4000-8000-000000002001', '60000000-0000-4000-8000-000000000020', 'A', '4x', false),
    ('70000000-0000-4000-8000-000000002002', '60000000-0000-4000-8000-000000000020', 'B', '2x', false),
    ('70000000-0000-4000-8000-000000002003', '60000000-0000-4000-8000-000000000020', 'C', '1/2x', false),
    ('70000000-0000-4000-8000-000000002004', '60000000-0000-4000-8000-000000000020', 'D', '1/4x', true)
ON CONFLICT (option_id) DO NOTHING;

-- -----------------------------------------------------------------------------
-- 5. Active Timetables & Today's Tasks Across BOTH of Aarav's Active Rooms
-- -----------------------------------------------------------------------------
INSERT INTO timetables (timetable_id, room_id, version_no, week_start, week_end, status, change_reason) VALUES
    ('80000000-0000-4000-8000-000000000001', '20000000-0000-4000-8000-000000000001',
     1, CURRENT_DATE, CURRENT_DATE + 6, 'active',
     'Initial GATE-CS plan from diagnostic: extra time on Sync & Normalization.'),
    ('80000000-0000-4000-8000-000000000002', '20000000-0000-4000-8000-000000000002',
     1, CURRENT_DATE, CURRENT_DATE + 6, 'active',
     'Initial JEE-MAIN plan from diagnostic: focus on Electrostatics + Linear Algebra.')
ON CONFLICT (room_id, version_no) DO NOTHING;

-- Room 1 (cap 4.00 hrs = 240 min): 90 + 75 + 45 + 30 = 240 min
INSERT INTO study_tasks (task_id, timetable_id, topic_id, task_date, task_type, planned_minutes, actual_minutes, status) VALUES
    ('90000000-0000-4000-8000-000000000001', '80000000-0000-4000-8000-000000000001', 2, CURRENT_DATE, 'learn',  90, 0, 'pending'),
    ('90000000-0000-4000-8000-000000000002', '80000000-0000-4000-8000-000000000001', 3, CURRENT_DATE, 'learn',  75, 0, 'pending'),
    ('90000000-0000-4000-8000-000000000003', '80000000-0000-4000-8000-000000000001', 4, CURRENT_DATE, 'revise', 45, 0, 'pending'),
    ('90000000-0000-4000-8000-000000000004', '80000000-0000-4000-8000-000000000001', 1, CURRENT_DATE, 'revise', 30, 0, 'pending'),
-- Room 2 (cap 2.50 hrs = 150 min): 90 + 60 = 150 min
    ('90000000-0000-4000-8000-000000000005', '80000000-0000-4000-8000-000000000002', 6, CURRENT_DATE, 'learn',  90, 0, 'pending'),
    ('90000000-0000-4000-8000-000000000006', '80000000-0000-4000-8000-000000000002', 5, CURRENT_DATE, 'revise', 60, 0, 'pending')
ON CONFLICT (task_id) DO NOTHING;

-- -----------------------------------------------------------------------------
-- 6. Initial Room-Isolated Mastery (note MATH differs completely in Room 1 vs Room 2!)
-- -----------------------------------------------------------------------------
INSERT INTO topic_mastery (room_id, topic_id, mastery_percent, level) VALUES
    -- Aarav Room 1 (GATE-CS)
    ('20000000-0000-4000-8000-000000000001', 1, 80.00, 'strong'),
    ('20000000-0000-4000-8000-000000000001', 2, 35.00, 'weak'),
    ('20000000-0000-4000-8000-000000000001', 3, 40.00, 'weak'),
    ('20000000-0000-4000-8000-000000000001', 4, 65.00, 'moderate'),
    ('20000000-0000-4000-8000-000000000001', 5, 82.00, 'strong'),
    -- Aarav Room 2 (JEE-MAIN) — independent progress for shared topic MATH (topic 5)!
    ('20000000-0000-4000-8000-000000000002', 5, 45.00, 'weak'),
    ('20000000-0000-4000-8000-000000000002', 6, 30.00, 'weak')
ON CONFLICT (room_id, topic_id) DO NOTHING;

COMMIT;
