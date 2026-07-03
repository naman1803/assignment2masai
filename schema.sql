-- schema.sql
-- Normalized version of the old StudentRecords flat table.
-- Tested against sqlite locally, should also run fine on Postgres/MySQL
-- (only real diff would be AUTO_INCREMENT vs SERIAL if you want auto ids,
-- I've just used plain INT and assigned ids manually in queries.sql)

-- keeping the old flat table around just so we have something to
-- run the DELETE on in task 1.3d
CREATE TABLE StudentRecords (
    student_id        INT,
    student_name      VARCHAR(100),
    department        VARCHAR(100),
    advisor_name      VARCHAR(100),
    advisor_email     VARCHAR(150),
    course_code       VARCHAR(10),
    course_name       VARCHAR(150),
    instructor_name   VARCHAR(100),
    instructor_email  VARCHAR(150),
    enrollment_year   INT,
    marks_obtained    DECIMAL(5,2)
);

-- advisors get their own table so advisor_email only lives in one
-- place (fixes the update-multiple-rows problem from the original table)
CREATE TABLE advisors (
    advisor_id      INT PRIMARY KEY,
    advisor_name    VARCHAR(100) NOT NULL,
    advisor_email   VARCHAR(150) NOT NULL UNIQUE
);

-- same idea for instructors
CREATE TABLE instructors (
    instructor_id      INT PRIMARY KEY,
    instructor_name    VARCHAR(100) NOT NULL,
    instructor_email   VARCHAR(150) NOT NULL UNIQUE
);

-- student info no longer repeats once per course they're enrolled in
CREATE TABLE students (
    student_id      INT PRIMARY KEY,
    student_name    VARCHAR(100) NOT NULL,
    department      VARCHAR(100) NOT NULL,
    advisor_id      INT,
    FOREIGN KEY (advisor_id) REFERENCES advisors(advisor_id)
        ON UPDATE CASCADE ON DELETE SET NULL
);

-- course info can now exist without a student attached to it
CREATE TABLE courses (
    course_code     VARCHAR(10) PRIMARY KEY,
    course_name     VARCHAR(150) NOT NULL,
    instructor_id   INT,
    FOREIGN KEY (instructor_id) REFERENCES instructors(instructor_id)
        ON UPDATE CASCADE ON DELETE SET NULL
);

-- the actual junction table - only stuff that depends on BOTH
-- student_id and course_code together lives here
CREATE TABLE enrollments (
    student_id        INT NOT NULL,
    course_code       VARCHAR(10) NOT NULL,
    enrollment_year   INT NOT NULL DEFAULT 2026, -- just hardcoding "this year" per the brief
    marks_obtained    DECIMAL(5,2) CHECK (marks_obtained BETWEEN 0 AND 100),
    PRIMARY KEY (student_id, course_code),
    FOREIGN KEY (student_id) REFERENCES students(student_id)
        ON UPDATE CASCADE ON DELETE CASCADE,
    FOREIGN KEY (course_code) REFERENCES courses(course_code)
        ON UPDATE CASCADE ON DELETE CASCADE
);

-- indexes for the joins/group bys in queries.sql
CREATE INDEX idx_enrollments_course ON enrollments(course_code);
CREATE INDEX idx_students_department ON students(department);
