# Tsekh: big-picture plan

Maksym · 21 Dec 2026

> Converted to Markdown from the Claude Doc [Tsekh: big-picture plan](https://claude.ai/artifact/LZJvWco8BsXbi1s4Ev3Tvu). The detailed plan for the first version is [v0.1-plan.md](v0.1-plan.md).

## Purpose and goals

Tsekh is a portfolio project: a believable back office for a fictional dumpling and bakery producer, built, deployed and operated by one person. Its job is to convince a reviewer in about 10 minutes that the author can own a real system end to end.

Every decision in this plan is judged by one question: does it make the project more convincing to a reviewer, per hour of work? That means a smaller, deeper product beats a wide, shallow one.

The emphasis is **DevOps first**, then backend, then AI engineering. Infrastructure and operations get the deepest work and arrive early in the roadmap. The product is **Ukrainian first**, built so English can be added later.

**What a reviewer should see**

1. **A live system.** A public URL with a seeded demo company, a read-only demo login, and a 2-minute video. Always up.
2. **A real domain, modelled well.** Stock as a ledger, batches with traceability, an order lifecycle with rules. Not CRUD screens.
3. **AI agents that are safe by design.** Agents propose, people approve, everything is logged and tested by evals. This is the headline feature.
4. **Production-grade operations.** Hardened VPS, Docker, Nginx with TLS, CI/CD, backups with restore tests, monitoring and alerts.
5. **Clear thinking in writing.** A README that sells the project in one screen, an architecture diagram, ADRs and a runbook.

**Non-goals**

- Real customers, real money or real personal data. All data is seeded and fictional.
- Full accounting, tax filing or legal compliance. Finance stays at the level of invoices, payments and simple reports.
- Scale. One VPS is enough; the point is doing one server properly.

## Architecture overview

Tsekh is one Django modular monolith on one VPS, with an AI agent layer that runs in Celery workers beside it. People and agents reach the same service layer, so there is exactly one path that changes business data.

```mermaid
flowchart TB
  BO["Back office (React)"] --> NG
  TG["Telegram bot"] --> NG
  SF["Storefront (v0.6)"] --> NG
  AD["Django admin"] --> NG
  NG["Nginx: TLS, rate limits, static files"] --> API
  subgraph DJ["Django modular monolith"]
    API["API layer (DRF + OpenAPI)"] --> SVC["Service layer: the only writer<br/>crm · catalog · orders · warehouse<br/>production · purchasing · staff · finance"]
  end
  subgraph AL["AI agent layer (Celery)"]
    AG["Agents<br/>Planner, Purchaser, Checker,<br/>Reconciler, Timekeeper, Ops"] --> TL["Tools<br/>read tools call selectors<br/>write tools create proposals"]
  end
  TL -- approved --> SVC
  SVC --> PG["PostgreSQL<br/>business data · stock ledger · audit log · agent runs"]
  AL --> RD["Redis<br/>queues, cache"]
  AL --> LLM["LLM API<br/>via llm module"]
```

*Tsekh architecture · one Django monolith, one service layer*

Agents read through tools that call the same selectors the API uses. When they want to change something, a write tool creates a proposal; only after approval does the service layer act, and the audit log records the agent run as the cause. Everything runs as Docker Compose services: api, worker, scheduler, bot, nginx, postgres, redis.

## Key design decisions

These eight decisions are fixed from v0.1, because every later version depends on them. Each one gets a short ADR in `docs/adr/`.

1. **Modular monolith, not microservices.** One Django project, one database, one deploy. Each business area is a Django app with a clear public interface. Apps talk to each other only through those interfaces, never by reaching into another app’s models. This gives clean boundaries without the cost of distributed systems, and it is the honest choice for a 1-person team.
2. **The service layer is the only place that changes data.** Every write goes through a service function, such as `orders.services.confirm_order()` or `warehouse.services.receive_lot()`. Views, the admin, Celery tasks, the Telegram bot and AI agents all call the same functions. Services own validation, transactions and permission checks. Reads can use simple selectors.
3. **Stock is an immutable ledger.** Stock is never stored as an editable number. Every change is a `StockMovement` row (receipt, consumption, output, shipment, write-off, correction) tied to a lot. Current stock is the sum of movements, cached in a balance table that is updated in the same transaction. Mistakes are fixed with a correcting movement, never an edit. This makes FEFO, traceability and audit fall out naturally.
4. **Audit log for every business change.** Each service call writes an audit entry: who or what acted (user, agent run, system job), what changed, before and after, and why. Agents and people appear in the same log, which is what makes the AI layer trustworthy.
5. **Agents plug in through tools and proposals.** An agent can only call registered tools. Read tools wrap selectors. Write tools never write: they create a `Proposal` with a typed payload. When a proposal is approved, by a person or by an explicit rule, the matching service function runs with the agent run recorded as the cause. Agents therefore cannot bypass validation, permissions or the audit log.
6. **A state machine for each lifecycle.** Orders, production batches, purchase orders and proposals have explicit states and allowed transitions in code, with tests. Status changes are history rows, not overwritten fields.
7. **API first, React back office.** Django REST Framework with an OpenAPI schema, and a typed TypeScript client generated from it. Django admin stays available for internal fixing, not as the product UI.
8. **Seeded demo data is a feature.** One command builds a realistic company (about 25 products, 40 clients, 6 suppliers, 15 workers, 3 months of history). The demo resets every night, so the public demo is always clean.

## Roadmap

Each version ships live on the VPS, with a tagged release, a changelog entry and a short demo clip. This version of the roadmap already includes the changes proposed in the next section.

| Version | Scope | What it demonstrates | Demo moment |
|---|---|---|---|
| v0.1 Foundation | Clients, catalog, orders with lifecycle and stock reservation, stock ledger with lots and FEFO, audit log, roles. React back office in Ukrainian, with i18n set up from the start. Hardened VPS, Docker, Nginx with TLS, CI/CD to production, nightly backups, uptime and error alerts. Seeded demo company. | Clean domain modelling, service layer, DevOps from a bare server to a live URL. | Create an order, confirm it, watch stock get reserved from the earliest-expiring lots, and see it all in the audit log. |
| v0.2 Observability | Prometheus, Grafana, Loki, exporters, technical and business dashboards, alert rules to Telegram, weekly automated restore test, staging environment, release tags with manual approval for production. | Running production like an operator, not just deploying it. | Fill the disk on staging on purpose; the alert fires in Telegram and the dashboard shows why. |
| v0.3 First agent | Recipes (BOM), production plans and batches, traceability from ingredient lot to client. Agent framework: tool registry, proposals, approval inbox, agent run log, cost tracking and budgets, kill switch, dry-run. **Planner agent.** Eval harness with the first scenarios, running in CI. | Safe AI design from day one: agents propose, people approve, behaviour is tested. | The Planner proposes tomorrow’s production and flags a butter shortage; the manager edits one line and approves. |
| v0.4 Purchasing and staff | Suppliers, purchase orders, goods receiving that creates lots. **Purchaser agent** and **Checker agent.** Telegram bot: check-in, notifications, approve on mobile. Staff shifts and timesheets. **Timekeeper agent.** | Agents working in a chain and checking each other; a second user interface (Telegram). | The Planner’s shortage becomes a draft PO; the Checker flags an unusual price; the manager approves from Telegram. |
| v0.5 Finance | Invoices, bank CSV import, payment matching, expenses, margin and debtor reports, accountant export. **Reconciler agent** (rules first, LLM for the leftovers). | Deterministic logic and AI combined sensibly; money handled carefully. | Upload a bank statement; most payments match by rules, the Reconciler proposes the rest, and one unclear payment goes to a person. |
| v0.6 Storefront and Ops agent | Public shop for frozen meal kits on the same catalog and stock, sandbox payments, Nova Poshta test shipments, marketplace XML feed. **Ops agent** reading the v0.2 metrics and logs. | Public-facing web and integrations; AI applied to operations. | Buy a meal kit and watch the order land in the back office. Then break something; the Ops agent explains the cause in Telegram. |
| v1.0 Polish | Server setup in Ansible, Playwright end-to-end tests, full eval suite, English translation, ADRs, runbook, disaster recovery drill with a measured recovery time, README, demo video. | Finished, documented, reproducible work. | Rebuild the whole system on a fresh VPS from the repo and the latest backup, timed. |

## Changes to the original description

The description is strong; these changes make it easier to finish and more convincing. Each is marked **[Change]** for a firm recommendation or **[Guess]** where it depends on your preferences.

**Order and scope**

- **[Change] Evals start with the first agent (v0.3), not v1.0.** Evals are the strongest proof that the AI layer is engineered. Adding them late means rewriting prompts that were never tested.
- **[Change] The Checker moves to v0.4, next to the Purchaser.** The demo story (Planner, then Checker, then Purchaser) needs it early, and it is a cheap agent to build once the framework exists.
- **[Change] Backups and basic alerting move into v0.1.** A live system with no backups looks careless to a DevOps reviewer. v0.1 gets nightly encrypted dumps and uptime and error alerts to Telegram; the full Prometheus, Grafana and Loki stack follows in v0.2, because DevOps is the main focus. Ansible moves from Future into v1.0 for the same reason.
- **[Change] Staging moves to v0.2.** It becomes a second Compose project on the same VPS once there is enough to break. v1.0 is then only polish.
- **[Change] Stock Keeper and Sales Assistant agents move to Future.** They are not in any version and add little the other agents do not already show.
- **[Change] Social media posting moves to Future,** or becomes drafts only. Real Instagram publishing needs app review and adds nothing to the core story.
- **[Change] pgvector memory moves to Future.** Retrieval over a few recipes and supplier terms is not needed; a well-structured prompt with the data is enough. Learning from corrections can start as a simple table of past edits shown to the agent.

**Design**

- **[Change] Agents use calculation tools for the arithmetic.** The Planner should not compute ingredient requirements itself. A deterministic `calculate_requirements` tool does the maths; the agent chooses, explains and flags. The same applies to the Reconciler, where rules match first.
- **[Change] Agent runs execute in Celery, with structured output validated by Pydantic.** Malformed output is retried, then sent to a dead-letter list visible in the inbox.
- **[Guess] Use the Anthropic API directly behind the thin `llm` module,** without LangChain or similar frameworks. A hand-written tool loop is short and shows you understand it.
- **[Decided] Storefront as Django templates with HTMX** instead of a second React app or Next.js. It is fast, good for SEO and much less work. Keep React for the back office, where it earns its place. Both share the same API and service layer. Decided by Maksym on 21 Dec 2026.
- **[Guess] Use Sentry (free tier) or GlitchTip for error tracking from v0.1.** Cheap, and reviewers recognise it.

## Risks

| Risk | Why it matters | Mitigation |
|---|---|---|
| Scope is too wide to finish | A half-built v0.6 impresses less than a polished v0.3. | Every version is shippable on its own. If time runs short, stop after v0.4 and do the v1.0 polish then. |
| Breadth over depth | Nine modules done shallowly read as CRUD. | Go deepest on operations (servers, CI/CD, backups, monitoring), then the stock ledger and the agent framework. Keep the rest thin. |
| Agent demos feel fake | Reviewers have seen many chatbot wrappers. | Show the inbox, the run log, the evals and a rejected proposal, not just a good answer. |
| LLM cost and flakiness on a public demo | A public demo that triggers paid LLM calls can be abused or run up bills. | Agents run on a schedule, not on visitor clicks. Hard daily budget per agent. Demo shows recorded runs plus a rate-limited live run. |
| Public demo gets abused | Open sign-up or editable data invites spam. | Read-only demo role, nightly data reset, rate limits in Nginx. |
| Domain errors | Wrong FEFO or stock maths undermines the whole project. | Property-based tests on the ledger; invariants checked in CI (stock never negative unless allowed). |
| VPS is a single point of failure | It is the whole production. | Tested backups, a documented rebuild, and a DR drill with a measured recovery time in v1.0. |
| Burnout on a long solo project | Portfolio projects die in the middle. | Short versions, each with a visible result and a demo clip you can share right away. |

## Decisions and constraints

Maksym answered the open questions on 21 Dec 2026, and the sections above already reflect the answers.

| Topic | Decision | Effect on the plan |
|---|---|---|
| Focus | DevOps first, then backend and AI engineering | Observability moves to v0.2, staging to v0.2, Ansible into v1.0. Operations get the deepest work. |
| Time | 7 to 8 hours a day or more | Versions can be substantial. [Guess] Each version is about 1 to 3 weeks of work at this pace. |
| Language | Ukrainian first, English later | Django i18n and react-i18next from v0.1, Ukrainian as the default, every string translatable. Seed data in Ukrainian. English translation in v1.0. [Guess] Code, README and ADRs in English, so international reviewers can read them. |
| Budget | Small to medium | One VPS. A hard monthly LLM cap per agent and in total. A small, cheap model for most agents; a stronger one only where it earns it. Agents run on a schedule, never on visitor clicks. CI evals replay recorded LLM responses, so CI costs nothing; live evals run on demand. |

### Hosting and domain options

Start with 4 GB of RAM for v0.1, and plan for 8 GB from v0.2, when Prometheus, Grafana and Loki arrive. Prices are monthly, checked on 20 Dec 2026.

| Option | Spec | Price | Notes |
|---|---|---|---|
| [Hetzner CX23](https://www.hetzner.com/cloud/cost-optimized) | 2 vCPU, 4 GB, 40 GB NVMe | €5.99 + VAT | Chosen: ordered on 22 Dec 2026 at €5.49 (it showed as unavailable on 20 Dec). CX33 (4 vCPU, 8 GB) is €8.99. |
| [OVHcloud VPS-1](https://hackceleration.com/labs/pricing-index/vps-hosting-pricing) | 2 vCores, 40 GB NVMe | from $4.54 | Cheapest listed; daily backup included. |
| [Vultr Cloud Compute](https://hackceleration.com/labs/pricing-index/vps-hosting-pricing) | 2 vCPU, 4 GB, 80 GB | $20 | Hourly billing, easy to tear down. |
| [DigitalOcean Basic Droplet](https://hackceleration.com/labs/pricing-index/vps-hosting-pricing) | 2 vCPU, 4 GB, 80 GiB | $24 | Well known; good docs and managed extras, but pricier. |

Recommendation: Hetzner if a CX plan is in stock when you order, otherwise OVHcloud. Both keep the server under about €10 a month.

Domain: `tsekh.app` was chosen on 21 Dec 2026 (`tsekh.dev` is taken). Subdomains: `office.` (back office, so the live URL is office.tsekh.app), `shop.` (storefront), `api.`, `grafana.`. A `.dev` or `.app` domain also forces HTTPS in browsers, which suits the project.

### Publishing the repository

Recommendation: make the repository public, either from day one or at the v0.1 release. Your history, CI runs and pull requests are the strongest evidence of your skills, and a reviewer can only see them in a public repo. If you make it public later, the full history still shows.

| Public | Private |
|---|---|
| Reviewers see code, commits, CI and ADRs | Reviewers see only the demo and your claims |
| Early mistakes are visible, which shows growth | Nothing is visible, so nothing is judged |
| A leaked secret is public at once | A leaked secret stays contained |
| Anyone can copy it (low risk for a portfolio) | No copying |

What stays out of the repo either way:

- Secrets: `.env` files, API keys, SSH keys, database passwords. Commit only `.env.example` and secrets encrypted with sops.
- Backups, database dumps and Terraform state.
- Any real personal data. The seed data is fictional.

Safeguards: gitleaks in pre-commit and CI, GitHub secret scanning with push protection, and an MIT licence.

Sources: [Hetzner cost-optimized plans](https://www.hetzner.com/cloud/cost-optimized), [VPS hosting pricing index](https://hackceleration.com/labs/pricing-index/vps-hosting-pricing).
