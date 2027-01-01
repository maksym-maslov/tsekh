# 2. Only the service layer changes data

**Status:** accepted, 1 January 2027

## Context

The same action can start in many places: the API, the Django admin, a Celery task, the seed command and, later, a Telegram bot and AI agents. If each of them wrote to the database in its own way, some would skip a validation, a permission check or the audit log.

## Decision

Every write goes through a function in an app's `services.py`, such as `orders.services.confirm_order()`. The service owns the validation, the permission check, the transaction and the audit entry. Views, admin actions and tasks only translate their input into a service call. Reads go through `selectors.py`.

## Alternatives

- **Logic in models** (`save()` or model methods). This is common in Django. But one action often touches several models, and bulk updates skip `save()`.
- **Logic in API serializers and views.** Less code at first. But tasks, the admin and agents do not pass through them, so the rules would be written twice.
- **Django signals.** They react to any save. But the flow becomes hard to follow, and a signal does not know why the change was made.

## Consequences

- Each rule is written and tested once, without HTTP.
- The seed command builds 3 months of history through the same services, so it also works as a large integration test.
- An AI agent cannot skip a check, because it has no other way to write.
- Simple changes need more code than a plain Django view.
- The Django admin saves models directly by default, so its write actions must be connected to services or switched off.
- Python cannot forbid a direct `save()`. Review and tests have to catch it.
