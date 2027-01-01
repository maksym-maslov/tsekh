# 4. An audit entry for every business change

**Status:** accepted, 1 January 2027

## Context

Several roles change the same orders and stock. From v0.3, AI agents will propose changes too. When something looks wrong, the owner has to see who or what did it, when and why, and the record must be one that nobody can quietly change.

## Decision

Each service call writes one `AuditEntry` in the same transaction as the change. It stores the actor (a user, an agent run or the system), the action, such as `orders.confirm`, the object, its state before and after as JSON, the reason and the request ID. A PostgreSQL trigger rejects every UPDATE and DELETE on the table.

`agent_run` exists as an actor type from the start, so the table does not have to change when the agents arrive.

## Alternatives

- **Application logs.** They need no table. But they are rotated, are hard to search by object and can be lost even though the change was saved.
- **A history package, such as django-simple-history.** It is ready to use. But it records row versions, not business actions: one confirmed order becomes many unrelated rows with no reason.
- **Database triggers that record every change.** They miss nothing. But the database does not know the user, the agent or the reason.

## Consequences

- A change and its audit entry are saved together or not at all.
- People and agents appear in one log, which makes the agents' work easy to check.
- The entry depends on the service layer ([ADR 2](0002-service-layer.md)): a write that skips the services also skips the log. A test must show that each service writes exactly one entry.
- The table grows with every change, and the JSON repeats data. No clean-up is planned for v0.1.
- The trigger stops the application and honest mistakes, not a database administrator, who can remove it.
- The log may hold personal data, and it cannot be deleted row by row. All data here is fictional; a real company would need a retention rule.
- The nightly demo reset needs its own way to empty the table, because a normal DELETE is rejected. That is decided on day 17.
