"""
lld_classes.py - Task 2.3a-b

Student + Enrollment classes for the Student Portal, plus the
EnrollmentRepository interface.

SOLID stuff going on here:
  - SRP: Student doesn't know anything about sending emails, that's a
    separate job that belongs to the notification services.
  - OCP: WaitlistedEnrollment adds new behaviour by subclassing Enrollment,
    Enrollment itself doesn't need to change.
  - DIP: business logic should depend on EnrollmentRepository (the
    abstraction), not on some concrete db class.
"""

from __future__ import annotations

from abc import ABC, abstractmethod
from typing import List, Optional


class Student:
    """
    Just student identity/profile stuff. On purpose there's no
    send_email() or notify() method here - that's a different job with
    a different reason to change (mail provider, template wording,
    whatever), so it doesn't belong on Student. See observer_demo.py
    for where that logic actually lives.
    """

    def __init__(
        self,
        student_id: int,
        name: str,
        department: str,
        advisor_id: Optional[int] = None,
    ) -> None:
        self.student_id = student_id
        self.name = name
        self.department = department
        self.advisor_id = advisor_id

    def get_id(self) -> int:
        return self.student_id

    def get_name(self) -> str:
        return self.name

    def get_department(self) -> str:
        return self.department

    def update_department(self, new_department: str) -> None:
        self.department = new_department

    def assign_advisor(self, advisor_id: int) -> None:
        self.advisor_id = advisor_id

    def __repr__(self) -> str:
        return f"Student(id={self.student_id}, name={self.name!r}, department={self.department!r})"


class Enrollment:
    """
    Base enrollment. Meant to be extended rather than edited - if we need
    a new kind of enrollment (waitlisted, audit-only, whatever) it should
    be a subclass, not a change to this class.
    """

    def __init__(
        self,
        student_id: int,
        course_code: str,
        enrollment_year: int,
        marks_obtained: Optional[float] = None,
    ) -> None:
        self.student_id = student_id
        self.course_code = course_code
        self.enrollment_year = enrollment_year
        self.marks_obtained = marks_obtained

    def get_status(self) -> str:
        return "CONFIRMED"

    def confirm(self) -> None:
        # subclasses can override this if "confirming" means something
        # different for them
        pass

    def record_marks(self, marks: float) -> None:
        if not (0 <= marks <= 100):
            raise ValueError("marks_obtained must be between 0 and 100")
        self.marks_obtained = marks

    def __repr__(self) -> str:
        return (
            f"{self.__class__.__name__}(student_id={self.student_id}, "
            f"course_code={self.course_code!r}, year={self.enrollment_year}, "
            f"marks={self.marks_obtained}, status={self.get_status()!r})"
        )


class WaitlistedEnrollment(Enrollment):
    """
    This is the OCP part - adding waitlist support without touching
    Enrollment at all.
    """

    def __init__(
        self,
        student_id: int,
        course_code: str,
        enrollment_year: int,
        waitlist_position: int,
    ) -> None:
        super().__init__(student_id, course_code, enrollment_year)
        self.waitlist_position = waitlist_position

    def get_status(self) -> str:
        return f"WAITLISTED (position {self.waitlist_position})"

    def confirm(self) -> None:
        # got bumped off the waitlist into a real spot
        self.waitlist_position = 0


class EnrollmentRepository(ABC):
    """
    Abstraction for enrollment persistence. Business logic should depend
    on this, not on a concrete DB class - that's what lets you swap in a
    different backend (or a fake one for tests) without touching the
    business logic at all. That's the Dependency Inversion Principle.
    """

    @abstractmethod
    def save(self, enrollment: Enrollment) -> None:
        raise NotImplementedError

    @abstractmethod
    def find_by_student_and_course(
        self, student_id: int, course_code: str
    ) -> Optional[Enrollment]:
        raise NotImplementedError

    @abstractmethod
    def find_all_by_student(self, student_id: int) -> List[Enrollment]:
        raise NotImplementedError

    @abstractmethod
    def delete(self, student_id: int, course_code: str) -> None:
        raise NotImplementedError


class InMemoryEnrollmentRepository(EnrollmentRepository):
    """Fake in-memory version, mostly here so the interface has a real
    implementation to test against - a Postgres/MySQL one would look
    different internally but implement the exact same interface."""

    def __init__(self) -> None:
        self._store: dict[tuple[int, str], Enrollment] = {}

    def save(self, enrollment: Enrollment) -> None:
        self._store[(enrollment.student_id, enrollment.course_code)] = enrollment

    def find_by_student_and_course(
        self, student_id: int, course_code: str
    ) -> Optional[Enrollment]:
        return self._store.get((student_id, course_code))

    def find_all_by_student(self, student_id: int) -> List[Enrollment]:
        return [e for (sid, _), e in self._store.items() if sid == student_id]

    def delete(self, student_id: int, course_code: str) -> None:
        self._store.pop((student_id, course_code), None)


if __name__ == "__main__":
    repo: EnrollmentRepository = InMemoryEnrollmentRepository()

    alice = Student(student_id=101, name="Alice Kim", department="Computer Science")
    e1 = Enrollment(student_id=101, course_code="CS101", enrollment_year=2026)
    e2 = WaitlistedEnrollment(
        student_id=101, course_code="CS303", enrollment_year=2026, waitlist_position=2
    )

    repo.save(e1)
    repo.save(e2)

    print(alice)
    for enrollment in repo.find_all_by_student(101):
        print(enrollment)
