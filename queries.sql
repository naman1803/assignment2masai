-- queries.sql
-- run this after schema.sql

-- =========================================================
-- 1.3 data manipulation
-- =========================================================

-- 1.3a inserting more than the minimum so the later group by /
-- window function queries actually have something interesting to show

INSERT INTO advisors (advisor_id, advisor_name, advisor_email) VALUES
(1, 'Dr. Alice Kim',   'alice.kim@university.edu'),
(2, 'Dr. Brian Osei',  'brian.osei@university.edu');

INSERT INTO instructors (instructor_id, instructor_name, instructor_email) VALUES
(1, 'Prof. Carla Nunes', 'carla.nunes@university.edu'),
(2, 'Prof. David Singh', 'david.singh@university.edu');

INSERT INTO students (student_id, student_name, department, advisor_id) VALUES
(101, 'Emma Watson',   'Computer Science', 1),
(102, 'Liam Chen',     'Computer Science', 1),
(103, 'Sofia Rossi',   'Mathematics',      2),
(104, 'Noah Ibrahim',  'Computer Science', 2),
(105, 'Mia Tanaka',    'Mathematics',      1),
(106, 'Ethan Brooks',  'Physics',          2),
(107, 'Zara Ali',      'Arts',             2);

INSERT INTO courses (course_code, course_name, instructor_id) VALUES
('CS101', 'Introduction to Programming', 1),
('CS202', 'Data Structures',             2),
('CS303', 'Algorithms',                  1),
('MA201', 'Calculus II',                 2),
('PH101', 'Classical Mechanics',         2);

INSERT INTO enrollments (student_id, course_code, enrollment_year, marks_obtained) VALUES
(101, 'CS101', 2025, 78.50),
(101, 'CS202', 2024, 45.00),
(102, 'CS101', 2025, 30.00),
(102, 'CS303', 2025, 82.00),
(103, 'MA201', 2024, 88.00),
(104, 'CS202', 2025, 92.00),
(104, 'CS101', 2024, 65.00),
(105, 'MA201', 2025, 88.00),   -- same mark as 103 on purpose, want a tie for the ranking query later
(105, 'PH101', 2024, 55.00),
(106, 'PH101', 2025, 70.00),
(107, 'CS101', 2025, 20.00);

-- 1.3b update one instructor's email, targeted by PK
UPDATE instructors
SET instructor_email = 'carla.nunes@newmail.edu'
WHERE instructor_id = 1;

-- 1.3c drop failing enrollments but leave student/course rows alone
DELETE FROM enrollments
WHERE marks_obtained < 35;
-- this takes out (102, CS101, 30) and (107, CS101, 20)

-- 1.3d clear out the old flat table
-- using DELETE here and not TRUNCATE - reason is TRUNCATE isn't
-- consistent across engines. MySQL treats it as DDL so it auto-commits
-- and can't be rolled back, Postgres actually lets you roll it back.
-- DELETE behaves the same everywhere and respects BEGIN/ROLLBACK, so
-- it's the safer choice if this needs to sit inside a transaction.
BEGIN;
DELETE FROM StudentRecords;
COMMIT;


-- =========================================================
-- 1.4 querying
-- =========================================================

-- a) students in CS101/CS202/CS303
SELECT s.student_name, c.course_name
FROM students s
JOIN enrollments e ON e.student_id = s.student_id
JOIN courses c ON c.course_code = e.course_code
WHERE e.course_code IN ('CS101', 'CS202', 'CS303');

-- b) marks 60-85, and advisor_email must be set
SELECT s.student_name, e.marks_obtained, a.advisor_email
FROM students s
JOIN enrollments e ON e.student_id = s.student_id
JOIN advisors a ON a.advisor_id = s.advisor_id
WHERE e.marks_obtained BETWEEN 60 AND 85
  AND a.advisor_email IS NOT NULL;

-- c) avg/min/max per department, only keep avg > 55
SELECT s.department,
       AVG(e.marks_obtained) AS avg_marks,
       MIN(e.marks_obtained) AS min_marks,
       MAX(e.marks_obtained) AS max_marks
FROM students s
JOIN enrollments e ON e.student_id = s.student_id
GROUP BY s.department
HAVING AVG(e.marks_obtained) > 55;

-- d) inner join first
SELECT s.student_name, c.course_name, e.marks_obtained
FROM students s
INNER JOIN enrollments e ON e.student_id = s.student_id
INNER JOIN courses c ON c.course_code = e.course_code;

-- then left join so students with zero enrollments still show up
-- (course_name comes back NULL for them)
SELECT s.student_name, c.course_name, e.marks_obtained
FROM students s
LEFT JOIN enrollments e ON e.student_id = s.student_id
LEFT JOIN courses c ON c.course_code = e.course_code;

-- e) students who beat their own department's average
SELECT s.student_name, e.marks_obtained
FROM students s
JOIN enrollments e ON e.student_id = s.student_id
WHERE e.marks_obtained > (
    SELECT AVG(e2.marks_obtained)
    FROM enrollments e2
    JOIN students s2 ON s2.student_id = e2.student_id
    WHERE s2.department = s.department
);

-- f) enrolled in 2024 but not 2025
SELECT student_id FROM enrollments WHERE enrollment_year = 2024
EXCEPT
SELECT student_id FROM enrollments WHERE enrollment_year = 2025;

-- g) second-highest scorer per department
-- quick note on how I'm treating "marks" here: a student can have
-- several enrollment rows, so to compare "students" against each other
-- I'm using each student's average mark. otherwise "second highest"
-- doesn't really mean anything if someone has multiple scores.
WITH student_dept_marks AS (
    SELECT s.student_id, s.student_name, s.department,
           AVG(e.marks_obtained) AS avg_marks
    FROM students s
    JOIN enrollments e ON e.student_id = s.student_id
    GROUP BY s.student_id, s.student_name, s.department
)
SELECT sdm.department, sdm.student_name, sdm.avg_marks
FROM student_dept_marks sdm
WHERE sdm.avg_marks = (
        SELECT MAX(sdm2.avg_marks)
        FROM student_dept_marks sdm2
        WHERE sdm2.department = sdm.department
          AND sdm2.avg_marks < (
              SELECT MAX(sdm3.avg_marks)
              FROM student_dept_marks sdm3
              WHERE sdm3.department = sdm.department
          )
  )
  AND (
        SELECT COUNT(*) FROM student_dept_marks sdm4
        WHERE sdm4.department = sdm.department
      ) > 1;   -- skip departments that only have one student

-- h) row_number / rank / dense_rank together
-- this one uses the raw per-enrollment marks (not averaged) so the
-- tie I set up earlier shows up - Sofia Rossi and Mia Tanaka both got
-- 88 in Mathematics, so rank should jump to 3 for the next row while
-- dense_rank just goes to 2
SELECT s.department,
       s.student_name,
       e.marks_obtained,
       ROW_NUMBER() OVER (PARTITION BY s.department ORDER BY e.marks_obtained DESC) AS row_num,
       RANK()       OVER (PARTITION BY s.department ORDER BY e.marks_obtained DESC) AS rank_val,
       DENSE_RANK() OVER (PARTITION BY s.department ORDER BY e.marks_obtained DESC) AS dense_rank_val
FROM students s
JOIN enrollments e ON e.student_id = s.student_id
ORDER BY s.department, e.marks_obtained DESC;


-- =========================================================
-- 1.5 transactions / isolation
-- =========================================================

-- a) move a student from CS101 to CS404
-- heads up: CS404 was never added to the courses table, so the
-- insert below will actually fail on the FK constraint. that's kind
-- of the point - it's what the rollback branch is for. if we didn't
-- roll back here, the delete would go through with no matching
-- insert and the student would just be enrolled in nothing.
BEGIN;

DELETE FROM enrollments
WHERE student_id = 104 AND course_code = 'CS101';

INSERT INTO enrollments (student_id, course_code, enrollment_year, marks_obtained)
VALUES (104, 'CS404', 2026, NULL);

-- happy path (assuming CS404 already exists as a course):
COMMIT;
-- if the insert blew up instead, this is what runs:
-- ROLLBACK;

-- for real conditional handling you'd want something like this
-- (postgres plpgsql, just leaving it here as a comment):
--
-- DO $$
-- BEGIN
--     DELETE FROM enrollments WHERE student_id = 104 AND course_code = 'CS101';
--     INSERT INTO enrollments (student_id, course_code, enrollment_year, marks_obtained)
--     VALUES (104, 'CS404', 2026, NULL);
-- EXCEPTION WHEN foreign_key_violation THEN
--     RAISE NOTICE 'CS404 doesn''t exist yet, rolling back the transfer';
-- END $$;

-- b) txn A reads marks, txn B updates+commits, txn A reads again and
-- gets a different value than before
-- this is a NON-REPEATABLE READ. REPEATABLE READ isolation (at minimum)
-- stops it.

-- c) two txns both check the same enrollment count, both think there's
-- room, both insert -> capacity gets exceeded
-- this is a PHANTOM READ (specifically causes write skew via a phantom
-- insert). REPEATABLE READ alone doesn't actually save you here since
-- each txn is just working off its own snapshot - you need SERIALIZABLE.

-- d) MVCC - reporting txn starts, reads marks, some other txn updates
-- + commits that row, reporting txn reads again
-- it still sees the OLD value. MVCC doesn't overwrite rows in place,
-- it writes a new version and keeps the old one around for anyone
-- whose snapshot predates the write. so the reporting txn just keeps
-- reading its own snapshot for its whole lifetime.
-- REPEATABLE READ is the level that guarantees this consistent
-- snapshot behaviour (postgres implements it as full snapshot
-- isolation). trade-off vs something looser like READ COMMITTED:
-- you lose freshness (you won't see anything committed after your
-- txn started) and if you try to write later you risk a serialization
-- failure and have to retry.
