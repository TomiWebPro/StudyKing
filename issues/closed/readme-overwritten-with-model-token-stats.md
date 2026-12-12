# README.md overwritten with model token-usage scratch output (project README destroyed)
Status: claimed by opencode-agent at 2026-10-12T12:43:10Z

**Severity:** minor
**Affected area:** Repository docs — `README.md`
**Reported by:** codebase audit

## Description

`README.md` no longer contains project documentation. Its entire content is a model's self-reported token-usage scratch output:

```
Deepseek-v4-flash, Total tokens thus far:

Input (incl cached): ~14.51 billion

Output: ~88.2 million
```

This is clearly not intended project documentation — it is a raw model/agent token-usage dump that was accidentally written over the README. The project's real product description lives in `agent_must_read.md` and `AGENTS.md`, while `README.md` (the repository's front door, what GitHub renders on the repo home page) is left with meaningless scratch text.

## Steps to reproduce

1. Open `README.md` at the repository root.
2. Observe it contains "Deepseek-v4-flash, Total tokens thus far: …" instead of a project description, setup, and run instructions.

**Expected vs Actual**

- **Expected:** `README.md` contains the StudyKing project overview, setup/build instructions, and run steps.
- **Actual:** `README.md` contains a model's token-usage scratch line; the project has no usable README.

## Code analysis

- `README.md:1-5` — entire file is the token-usage scratch output; no project description, install, or usage section.

## Suggested approach

Restore `README.md` to a proper project README (overview, prerequisites, `flutter pub get`, `flutter run`, project structure, link to `AGENTS.md`/`agent_must_read.md` for the product vision). Do not commit token-usage scratch output to versioned docs.
