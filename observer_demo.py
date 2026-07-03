"""
observer_demo.py - Task 2.3d

Observer pattern: MarksUpdateNotifier is the subject, EmailNotifier and
AuditLogNotifier are the observers that react when the Admin Panel
changes a student's marks.

Why bother - the Admin Panel's job is literally just "update marks in the
db". Emailing the student and writing an audit entry are two totally
separate concerns that shouldn't live inside that same method. If the
Admin Panel called the email client and audit client directly, adding a
third notification consumer later (SMS alerts, say) means going back and
editing that same update method again.

Here the Admin Panel only talks to MarksUpdateNotifier's attach/detach/
notify_all - it has no idea EmailNotifier or AuditLogNotifier exist.
Each observer just registers itself and implements update(student_id,
new_marks). Adding/removing a notification consumer is now just
attach()/detach(), the Admin Panel code never has to change. That's what
keeps it decoupled from the notification services.
"""

from __future__ import annotations

from abc import ABC, abstractmethod
from typing import List


class MarksUpdateObserver(ABC):
    @abstractmethod
    def update(self, student_id: int, new_marks: float) -> None:
        raise NotImplementedError


class MarksUpdateNotifier:
    """the subject - Admin Panel only ever talks to this"""

    def __init__(self) -> None:
        self._observers: List[MarksUpdateObserver] = []

    def attach(self, observer: MarksUpdateObserver) -> None:
        if observer not in self._observers:
            self._observers.append(observer)

    def detach(self, observer: MarksUpdateObserver) -> None:
        if observer in self._observers:
            self._observers.remove(observer)

    def notify_all(self, student_id: int, new_marks: float) -> None:
        for observer in self._observers:
            observer.update(student_id, new_marks)


class EmailNotifier(MarksUpdateObserver):
    def update(self, student_id: int, new_marks: float) -> None:
        print(f"[EmailNotifier] emailing student {student_id}: your new marks are {new_marks}")


class AuditLogNotifier(MarksUpdateObserver):
    def update(self, student_id: int, new_marks: float) -> None:
        print(f"[AuditLogNotifier] logged: student {student_id} marks changed to {new_marks}")


class AdminPanel:
    """only calls notifier.notify_all(...), never references a specific
    observer class by name"""

    def __init__(self, notifier: MarksUpdateNotifier) -> None:
        self._notifier = notifier

    def update_marks(self, student_id: int, new_marks: float) -> None:
        # would actually persist to the db here (part 1 schema)
        print(f"[AdminPanel] marks for student {student_id} updated to {new_marks}")
        self._notifier.notify_all(student_id, new_marks)


if __name__ == "__main__":
    notifier = MarksUpdateNotifier()

    email_notifier = EmailNotifier()
    audit_notifier = AuditLogNotifier()

    notifier.attach(email_notifier)
    notifier.attach(audit_notifier)

    admin_panel = AdminPanel(notifier)
    admin_panel.update_marks(student_id=101, new_marks=88.5)

    # say the audit log service goes down for maintenance - just detach it
    notifier.detach(audit_notifier)
    print("--- audit log detached ---")
    admin_panel.update_marks(student_id=101, new_marks=91.0)
