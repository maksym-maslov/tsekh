# Day plans

A "day" here is a **development day**: a planned block of about 7 to 8 hours of work, not a calendar date. This is a portfolio project, so one day can take several calendar days, with gaps between them.

One file per development day, `day-NN.md`, written before the work starts. It splits the day's row in the [v0.1 plan](../v0.1-plan.md) into small tasks and shows how far the day got. Each task is one branch, one commit and one pull request; the rules are in [CLAUDE.md](../../CLAUDE.md#workflow).

Plans start with day 4. For days 1 to 3, see the Git history.

## Template

```markdown
# Day N: <topic>

**Goal:** <one or two sentences>

**Done when:** <copied from the v0.1 plan>

## Tasks

- [ ] **1. <Task>** · `dayN/<short-name>` · Maksym or Claude
  Done when: <a check that can be run>
- [ ] **2. <Task>** · `dayN/<short-name>` · Maksym or Claude
  Needs: task 1 merged
  Done when: <a check that can be run>

## Notes

<Decisions made during the day, and anything that moved to another day.>
```
