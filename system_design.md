# SARS - System Design (Architecture and Scalability)

## Task 2.1 - Requirements and Architecture Choice

### a. Requirements

**Functional**

1. A student can log in and view their published marks for each course they're enrolled in.
2. A student can browse available courses and enroll (or drop) via the Student Portal.
3. An admin can create/update/delete student, course, and faculty records via the Admin Panel.

**Non-functional**

| # | Requirement | Principle |
|---|---|---|
| 1 | Handle 50,000 concurrent users during result publication without response times falling apart | Scalability |
| 2 | Stay up and responsive through the publication window even if a server goes down | Availability |
| 3 | Marks and personal data need to be protected - TLS in transit, encrypted at rest, role-based access | Security |

### b. Monolith vs microservices

| Dimension | Monolith | Microservices |
|---|---|---|
| Independent deployment | one deployable blob - a tiny Admin Panel change still means redeploying everything including the Student Portal | each service ships on its own schedule, fixing Admin Panel doesn't touch anything else |
| Fault isolation | everything's in one process, so a bug in one module (memory leak in Admin Panel, say) can drag the whole thing down | a crash in one service, like Email Notifications, stays contained there as long as nothing else is blocking on it |
| Management complexity | simpler to run - one codebase, one pipeline, no network calls between modules | more moving parts - service discovery, network calls between services, distributed logging, scaling policies per service |

**Going with microservices** for SARS at this scale. The main reason is
that traffic on result day is nowhere close to uniform across the system -
the Student Portal gets hammered while Admin/Auth stay roughly normal. If
it's one monolith you'd have to scale the whole thing just to handle the
Student Portal's spike. Splitting it up means only the portal needs extra
capacity, and it also means something like the Email service getting
overwhelmed can't take marks-viewing or enrollment down with it. Yes it's
more to operate, but given how lopsided the load gets on result day, it's
worth it.

## Task 2.2 - High-Level Design

### a. Main components

| Component | Responsibility | Interface |
|---|---|---|
| API Gateway / Load Balancer | routes incoming requests to the right service, spreads load | HTTPS reverse proxy |
| Authentication Service | checks credentials, issues/validates tokens | REST API |
| Student Portal Service | marks viewing + enrollment | REST API |
| Admin Panel Service | manage students/courses/faculty | REST API (admin only) |
| Email Notification Service | sends emails | consumes off a message queue |
| Audit Log Service | records who changed what | consumes off a queue / internal REST |
| Database tier | stores everything from Part 1's schema | SQL |

### b. Layered architecture - Student Portal

1. **Presentation layer.** Takes the raw HTTP request, checks the basic
   shape of it (required fields present, right types), turns it into a
   plain command/query object, hands that to the business layer. No
   business rules live here. Once the business layer responds, this
   layer serializes it back out as JSON.
2. **Business layer.** Gets the command/query object, applies the actual
   rules (can't double-enroll, can't view marks before the publish date,
   etc), coordinates anything multi-step, and calls down to the data
   access layer. Hands back plain domain objects, not raw rows.
3. **Data access layer.** Takes domain objects/ids from the business
   layer, turns them into actual SQL against students/courses/enrollments,
   and maps whatever comes back into domain objects. The business layer
   never touches SQL directly.

### c. Scaling for 50,000 concurrent users

Horizontal scaling, not vertical. Vertical scaling just means a bigger box
eventually, and there's a ceiling on that plus it's a single point of
failure - lose that one box and everything's down. Horizontal scaling
(more instances behind a load balancer) scales close to linearly and you
get redundancy basically for free, since losing one of ten servers only
costs you 10%.

For the algorithm I'd go with **Least Connections** rather than plain
round-robin. The requests aren't all the same weight - viewing marks is
cheap, enrolling involves a capacity check plus a write. Round-robin would
happily keep sending new requests to a server that's still busy with a
few slow enrollment requests. Least Connections routes to whichever
server currently has the fewest active connections, so it naturally
avoids piling onto a server that's already backed up.

### d. Elasticity

Elasticity just means the number of running instances isn't fixed - an
auto-scaler watches something like CPU or request rate and adjusts the
fleet automatically. During semester break, when almost nobody's checking
marks, it can shrink down to a couple instances just for basic
availability. Then on result day it scales back up to handle the spike,
and back down again once things quiet down. Point is you're not paying
for peak capacity 365 days a year, just when you're actually using it.

### e. Session problem with round-robin + in-memory sessions

**Name: broken session persistence** (no session affinity / sticky
sessions). Since each server keeps sessions in its own memory, a session
created on Server A during login just doesn't exist on Server B. If
round-robin routes the next request there, Server B has no idea who this
person is and treats them as logged out, even though they never actually
logged out.

**Fix 1 (routing side) - sticky sessions.** Configure the load balancer to
keep sending the same client (by cookie or IP) back to whichever server
handled their first request. Trade-off: it messes with even load
distribution - a server can end up with more sticky clients than it can
comfortably handle while others sit idle - and if that server crashes,
every session pinned to it is gone, so it actually hurts fault tolerance.

**Fix 2 (storage side) - shared session store.** Move sessions out of
each server's local memory into something like Redis that every server
can read/write to. Now it doesn't matter which server handles a given
request. Trade-off: adds a network hop (and latency) to basically every
request that touches session data, and now that shared store is its own
dependency that needs to stay up - if it goes down or gets slow, every
web server is affected at once instead of just users on one server.
