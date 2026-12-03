# Domain Docs

How the engineering skills should consume this repo's domain documentation when exploring the codebase.

## Before exploring, read these

- **`GLOSSARY.md`** at the repo root, or
- **`GLOSSARY-MAP.md`** at the repo root if it exists: it points at one `GLOSSARY.md` per context. Read each one relevant to the topic.
- **`docs/ADRs/`**: read ADRs that touch the area you're about to work in. In multi-context repos, also check `src/<context>/docs/adr/` for context-scoped decisions.

If any of these files don't exist, **proceed silently**. Don't flag their absence; don't suggest creating them upfront. The `/domain-modeling` skill (reached via `/grill-with-docs` and `/improve-codebase-architecture`) creates them lazily when terms or decisions actually get resolved.

## File structure

This is a **single-context** repo. Two local deviations from the upstream template:

- ADRs live in **`docs/ADRs/`** (capitalised), not `docs/adr/`.
- Docs are grouped by purpose under `docs/`: `plans/`, `research/`, `grilling/`, `specs_and_tickets/`, `ADRs/`, `agents/`, `created_by_human/`, `archived/`.

```
/
├── GLOSSARY.md
├── docs/
│   ├── ADRs/
│   │   └── 0001-engine-choice.md
│   ├── agents/            ← consumed by the engineering skills
│   ├── plans/
│   ├── research/
│   ├── grilling/
│   └── specs_and_tickets/
└── (Godot project: project.godot, scenes/, scripts/ …)
```

ADR files are named `NNNN-slug.md`, numbered in order, with `0001` already taken.

## Language

Project documents and commit messages are written in **简体中文**; code identifiers, engine APIs and file paths stay in English. Glossary terms should be recorded with both the Chinese term and the English original, e.g. **土狼时间 (coyote time)**.

## Use the glossary's vocabulary

When your output names a domain concept (in an issue title, a refactor proposal, a hypothesis, a test name), use the term as defined in `GLOSSARY.md`. Don't drift to synonyms the glossary explicitly avoids.

If the concept you need isn't in the glossary yet, that's a signal: either you're inventing language the project doesn't use (reconsider) or there's a real gap (note it for `/domain-modeling`).

## Flag ADR conflicts

If your output contradicts an existing ADR, surface it explicitly rather than silently overriding:

> _Contradicts ADR-0001 (Godot 4 引擎选型), but worth reopening because…_
