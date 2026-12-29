## Documentation language

Persistent docs and recorded instructions in this repo (AGENTS.md, GLOSSARY.md, ADRs, docs/agents/*, and similar files) are written in English by default. Hungarian explanatory comments are fine, but the instruction itself must be recorded in English.

## Starting a new task

When I hand over a new task (naming an issue or describing a task), the first step is always triage, not coding:

1. Read the issue (`gh issue view <n> --json number,title,body,labels,comments`) and check its labels and comments (is there an agent brief?).
2. If it does not have the `ready-for-agent` label or has no agent brief: follow the triage workflow in `~/.agents/skills/triage/SKILL.md` (gather context, explore the codebase, recommend category/state, verify, grill if needed). Your first reply must be that summary, recommendation and questions — wait for my decision before changing anything.
3. If it has `ready-for-agent` and an agent brief: briefly summarise the plan and any open questions, and wait for my approval.
4. Only push or trigger CI after my explicit approval.

Exception: when I explicitly ask you to skip triage and start directly.

## Agent skills

### Issue tracker

Issues and specs live as GitHub issues in `viktoreory/delivery-stat-ios-build`, managed with the `gh` CLI. See `docs/agents/issue-tracker.md`.

### Triage labels

Default triage roles (`needs-triage`, `needs-info`, `ready-for-agent`, `ready-for-human`, `wontfix`). See `docs/agents/triage-labels.md`.

### Domain docs

Single-context: one `GLOSSARY.md` and `docs/adr/` at the repo root. See `docs/agents/domain.md`.
