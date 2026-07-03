# University Records - Normalization and Schema Design

Redesigning the flat `StudentRecords` table into something that's actually
normalized. This repo has:

- `schema.sql` - all the CREATE TABLE statements
- `queries.sql` - inserts/updates/deletes plus the analysis queries
- `README.md` - this file

## Normalization

### Where we started

```
StudentRecords(student_id, student_name, department, advisor_name, advisor_email,
               course_code, course_name, instructor_name, instructor_email,
               enrollment_year, marks_obtained)
```

Composite key is `(student_id, course_code)`. Given dependencies:

- `advisor_name -> advisor_email`
- `instructor_name -> instructor_email`
- `course_code -> course_name, instructor_name, instructor_email`

### Partial dependencies

These are the attributes that only need half the key, not the whole thing:

- `student_id -> student_name, department, advisor_name, advisor_email`
- `course_code -> course_name, instructor_name, instructor_email`

### Transitive dependencies

- `student_id -> advisor_name -> advisor_email`
- `course_code -> instructor_name -> instructor_email`

Basically this is why changing one advisor's email means updating a bunch
of rows, and why deleting a student's row can take course info down with
it - none of that stuff should be living in the same table as enrollment
records in the first place.

### BCNF tables

| Table | Primary Key | Foreign Key(s) | What it fixes |
|---|---|---|---|
| `advisors` | `advisor_id` | - | the advisor_name -> advisor_email transitive dependency, email now only lives in one row |
| `instructors` | `instructor_id` | - | same thing but for instructors |
| `students` | `student_id` | `advisor_id -> advisors` | partial dependency on student_id, student info stops repeating per course |
| `courses` | `course_code` | `instructor_id -> instructors` | partial dependency on course_code, a course can now exist with zero students |
| `enrollments` | `(student_id, course_code)` | `student_id -> students`, `course_code -> courses` | only enrollment_year and marks live here since those actually need the full key |

Used `advisor_id`/`instructor_id` instead of the names as PKs since names
aren't guaranteed unique (two advisors could easily share a name). Every
determinant in this final version is a candidate key of its own table, so
it's in BCNF.

### Integrity check

- **Entity integrity** - fine, every table has a PK and none of them allow null.
- **Referential integrity** - fine, all the FKs point at real PKs (advisor_id, instructor_id, student_id, course_code), so an enrollment can't reference something that doesn't exist.
- **Domain integrity** - fine, types are sized reasonably (VARCHAR lengths, DECIMAL(5,2) for marks) and there's a CHECK keeping marks between 0-100.
- **User-defined integrity** - fine, the marks CHECK and the UNIQUE constraints on advisor/instructor email are both business rules on top of the basic types.

## Design choices worth explaining

- Went with surrogate ids for advisors/instructors instead of using their names, for the reason above (names change / aren't unique).
- `ON DELETE CASCADE` on enrollments - if a student or course actually gets deleted there's no reason to keep an enrollment row pointing at nothing.
- `ON DELETE SET NULL` on the advisor/instructor FKs though - losing an advisor shouldn't nuke the student record, just leave it unassigned.
- `DECIMAL(5,2)` for marks instead of FLOAT, mostly to avoid floating point rounding weirdness on percentages.
- enrollment_year defaults to a plain constant (2026) rather than something like `EXTRACT(YEAR FROM CURRENT_DATE)` since that syntax differs between Postgres/MySQL and the brief says a constant is fine.
- Added indexes on `enrollments.course_code` and `students.department` since both get hit a lot by the joins/group bys in queries.sql.

## Transactions (task 1.5)

**1.5a - transfer.** Wrapped the delete+insert in one transaction so they
either both happen or neither does. If the target course doesn't exist,
the insert fails on the FK and the whole thing needs to roll back,
otherwise you'd end up with the old enrollment deleted and nothing to
replace it.

**1.5b - non-repeatable read.** One transaction reads a row, reads it
again later, and gets a different answer because someone else updated and
committed a change in between. Minimum isolation level to stop this is
REPEATABLE READ.

**1.5c - phantom read.** Two transactions both check the same count,
both think there's room, both insert - and together they blow past the
limit. REPEATABLE READ doesn't actually help here since each transaction
is still just working off its own snapshot without seeing what the other
one is about to do. Need SERIALIZABLE to actually prevent it.

**1.5d - MVCC.** A reporting transaction starts, reads a row, someone
else updates + commits that same row, reporting transaction reads it
again - and still sees the old value. That's because MVCC never
overwrites a row in place, it just writes a new version and keeps the old
one around for anyone whose snapshot predates the change. So the
reporting transaction keeps seeing its own snapshot the whole time it's
running. REPEATABLE READ is what guarantees this (Postgres implements it
as proper snapshot isolation). Trade-off compared to something like READ
COMMITTED: you're giving up freshness, and if the transaction tries to
write something later on it can hit a serialization failure and have to
retry.
