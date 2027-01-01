# 1. A modular monolith, not microservices

**Status:** accepted, 1 January 2027

## Context

Tsekh covers several business areas: clients, catalog, warehouse, orders, and later production and purchasing. They depend on each other. Confirming an order, for example, reserves stock and writes an audit entry, and either all of it happens or none of it. One person builds and runs the system on one 4 GB server.

## Decision

One Django project, one PostgreSQL database, one release. Each business area is a Django app. An app may call another app only through its `services.py` (writes) and `selectors.py` (reads), and never imports its models.

## Alternatives

- **Microservices.** Each area could be deployed and scaled alone. But one order would then need a transaction across several databases, and every service adds a deploy, a log and a way to fail. Nothing here needs separate scaling.
- **A monolith without boundaries.** The fastest start. But any code could change any table, so the stock and audit rules could not be guaranteed in one place.

## Consequences

- A business action runs in one database transaction.
- There is one backend image, one deploy and one rollback. The API, the Celery worker and the scheduler run the same code.
- A bad release affects every area at once. The deploy checks and the automatic rollback limit the damage.
- Django does not enforce the boundaries. For now they depend on review; an import check in CI could enforce them later.
- An app with a clean interface can still become a separate service, if there is ever a reason.
