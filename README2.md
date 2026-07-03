# SARS - Architecture, Design Pattern, and Redundancy Notes

Deliverables in here:

- `system_design.md` - written answers for tasks 2.1 and 2.2
- `lld_classes.py` - Student, Enrollment/WaitlistedEnrollment, EnrollmentRepository (2.3a-b)
- `singleton_demo.py` - thread-safe DatabaseConnection singleton (2.3c)
- `observer_demo.py` - MarksUpdateNotifier observer pattern (2.3d)
- `README.md` - this file

## Architecture (2.1)

Went with microservices over a monolith. Main reason is result day - the
Student Portal's load spikes way harder than Admin or Auth, so splitting
things up means we can scale just the portal instead of the whole app.
Also means something less critical breaking, like the Email service
getting swamped, doesn't take marks-viewing or enrollment down with it.
Full comparison and the requirements list are in system_design.md.

## SOLID (2.3a-b)

- **SRP - Student.** No email-sending method on this class. Sending
  emails is a different job with a different reason to change (mail
  provider, template text, etc), and that logic lives in EmailNotifier
  instead. If Student had its own send_email(), changing the email
  wording would mean touching the Student class, which is the kind of
  thing SRP is trying to avoid.

- **OCP - Enrollment / WaitlistedEnrollment.** WaitlistedEnrollment adds
  a whole new enrollment type (its own status string, its own confirm()
  behaviour) just by subclassing. Enrollment itself never had to change
  to make that possible.

- **DIP - EnrollmentRepository.** Business logic depends on the
  EnrollmentRepository interface, not on a specific database class.
  InMemoryEnrollmentRepository is one implementation, but a real SQL one
  could implement the exact same interface. Since business logic only
  ever references the abstraction, swapping implementations (or mocking
  it for tests) doesn't touch that logic at all - that's the inversion.

## Observer pattern (2.3d)

The Admin Panel's job is just to update marks. Emailing the student and
writing an audit entry are separate concerns that belong elsewhere. If the
Admin Panel called both of those directly, adding a new notification
consumer down the line means editing that method again every time.

Instead the Admin Panel only knows about MarksUpdateNotifier - attach(),
detach(), notify_all(). EmailNotifier and AuditLogNotifier both implement
update(student_id, new_marks) and register themselves with the notifier.
The demo even shows detaching AuditLogNotifier (like if that service went
down for maintenance) - the Admin Panel's update_marks() method doesn't
change at all. That's the loose coupling.

## Singleton (2.3c)

Double-checked locking - unlocked fast path once the instance exists, and
a locked re-check for whoever's racing to create it the first time. The
docstring in the file walks through why a plain "if instance is None:
create it" check breaks under concurrency (two threads can both pass the
check before either finishes assigning). Ran the demo with 50 threads
hitting get_connection() at the same time and confirmed only one instance
ever got made.

## Redundancy (2.4)

**Database tier.** Replicate from a primary to one or more replicas so
there's always a second copy of committed data somewhere. Writes go to
the primary, reads can be spread across primary + replicas. If the
primary dies, promote a replica to take over writes - so one server
failure doesn't mean data loss or a full outage, just a short failover.

**Fault isolation (2.4b).** What actually saves the Student Portal here
is fault isolation between services - each microservice is its own
process, so one process crashing can't directly bring down another the
way an unhandled exception in a monolith can take the whole shared
process with it. But that isolation only helps if the Student Portal's
code doesn't block waiting on the Email service's response. It needs to
call it asynchronously (fire an event onto a queue and move on) with a
timeout/circuit breaker around it, and at the call site itself just wrap
the notification call in a try/except that logs and continues instead of
letting a failure there bubble up and kill the marks-display or
enrollment request.

**Synchronous replication (2.4c).** Since the primary waits for the
replica to ack every write before confirming it, each write is slower
than async replication by roughly the round-trip time to the replica. The
upside is that anything the primary has confirmed, the replica already
has too. If the primary crashes anyway: (i) the replica holds everything
up to the last transaction it actually received, which for properly
acknowledged writes should be everything the app was told succeeded, (ii)
a student reading off the newly-promoted replica sees exactly that state
- matches what was ever confirmed to the app, (iii) before calling the
system consistent again, the DBA needs to check the old primary's WAL/
binlog (if it's still reachable) for anything that got applied locally
but never made it to the replica, and replay it. If those logs aren't
recoverable, the DBA has to just accept the small data loss and treat the
replica's last state as the new source of truth.
