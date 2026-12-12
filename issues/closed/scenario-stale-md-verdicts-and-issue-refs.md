# Scenario .md files have stale step verdicts and all context-audit gaps reference issues/closed/ instead of issues/open/

Status: claimed by ai-agent at 2026-10-20T16:50:18Z
## Vision ref

`docs/vision_next_term.md` §3.1 (Step expectations table with PASS/PARTIAL/FAIL):
> "plain-language goal → step expectations → PASS/PARTIAL/FAIL trace against code
> (file:line refs) → severity (BLOCKER/MAJOR/MINOR) + fix acceptance."

`docs/vision_next_term.md` §3.2 (Acceptance criteria):
> "Every `FAIL/PARTIAL` maps to one `issues/open/*.md` with `Status: open`, severity,
> affected files, repro, expected-vs-actual, suggested approach."

## Closeness assessment

DRIFTING — The `scenario_validation_test.dart` code already reflects current reality
(e.g. `prompts.dart:89-92` injects a confusion-detection directive at `confusionCount >= 2`),
but the `dry-run-test/scenario_*.md` files still carry stale FAIL/PARTIAL verdicts from
before those fixes. Moreover, every one of the 10 scenario .md files attributes its
context-audit gap to a `issues/closed/` file (e.g.
`scenario_confused_student_fractions.md:36,50` → `issues/closed/e2e-teaching-missing-context-injection.md`),
directly violating §3.2's requirement that FAIL/PARTIAL maps to `issues/open/`.
Several inline comments in `test/integration/agentic_e2e/*.dart` cite `issues/open/` paths
that only exist in `issues/closed/`, creating a false trail for builders.

## Severity

Medium — not a runtime crash, but the scenario-driven review process (§3.2: "quarterly
prompt/tool review driven by scenario scores, not vibes") produces false signals:
builders read stale FAIL verdicts about already-fixed capabilities, or follow
`issues/open/` links that lead to closed issues, cannot distinguish real gaps from
resolved ones.

## Affected area

- `dry-run-test/scenario_confused_student_fractions.md:71` — Step 1 says
  "FAIL — no confusion detection" but `lib/features/teaching/services/prompts/prompts.dart:89-92`
  injects `_buildConfusionDirective` at `confusionCount >= 2`.
- `dry-run-test/scenario_confused_student_fractions.md:16` — Step 2 says
  "LessonBlockType has no visual/analogy variants" but `lib/core/data/enums.dart:48-49`
  added `visual` and `analogy`.
- `dry-run-test/scenario_api_key_missing.md:18` — Step 5 says SystemMonitorService
  doesn't exist, but `lib/core/services/system_monitor_service.dart:20` is implemented.
- `dry-run-test/scenario_confused_student_fractions.md:36,50` — context-audit gap
  → `issues/closed/e2e-teaching-missing-context-injection.md` (should be `issues/open/`
  or removed if resolved).
- All 10 `dry-run-test/scenario_*.md` files — context-audit `→ File \`issues/closed/...\``
  references violate §3.2.
- `test/integration/agentic_e2e/retry_backoff_e2e_test.dart:3` — cites
  `issues/open/e2e-llm-grant-no-retry-backoff.md` (in `closed/`).
- `test/integration/agentic_e2e/tool_trace_coverage_test.dart:2,1681,1927,2190` —
  cite `issues/open/` paths that are in `closed/`.
- `test/integration/agentic_e2e/scenario_validation_test.dart:11,142` — cite
  `issues/open/` paths that are in `closed/`.
- `test/integration/agentic_e2e/runstream_e2e_test.dart:11` — cites
  `issues/open/e2e-agent-loop-runstream-not-tested.md` (in `closed/`).

## Description

The `dry-run-test/scenario_*.md` files contain a "Validation Results" section with step
verdicts (PASS/PARTIAL/FAIL) and a "Tool/context audit" section with
`→ File \`issues/...\`` references for each gap. Because no lint verifies:

1. That step verdicts match current code (e.g. confusion detection IS implemented),
2. That `issues/open/` references actually resolve to `issues/open/` (not `closed/`),

builders cannot trust the scenario scores. The test code in
`scenario_validation_test.dart` has been updated to reflect reality (e.g. the dynamic
test at lines 146–155 asserts confusion detection IS injected), but the .md verdicts
and the "Verdict trace" print statements still output stale FAIL/PARTIAL values.

## Steps to reproduce

1. Run `flutter test test/integration/agentic_e2e/scenario_validation_test.dart`.
2. Observe that the "Verdict trace" test for confused-student prints
   `Step 1: PASS` (correct) while `dry-run-test/scenario_confused_student_fractions.md:71`
   still says `FAIL`.
3. Grep `issues/closed/` references in `dry-run-test/`: all 10 files attribute gaps to
   closed issues, violating §3.2.
4. Grep `issues/open/` references in test comments: 8 references point to closed issues.

## Expected per vision vs Actual

- **Expected (§3.2):** Each FAIL/PARTIAL step verdict in a scenario .md maps to an
  `issues/open/*.md` with `Status: open`. The verdict lint verifies this.
- **Actual:** 10 of 10 scenario .md files reference `issues/closed/` (or non-existent
  `issues/open/`) for their FAIL/PARTIAL context-audit gaps. Step verdicts in .md files
  are stale (e.g. confusion detection marked FAIL when implemented at `prompts.dart:89-92`).

## Code analysis (file:line)

- `dry-run-test/scenario_confused_student_fractions.md:71` — Step 1 verdict says FAIL;
  `lib/features/teaching/services/prompts/prompts.dart:89-92` implements confusion
  detection → verdict should be PARTIAL (directive exists but teaching bypasses
  AgentLoop).
- `dry-run-test/scenario_confused_student_fractions.md:16` — Step 2 says no visual/
  analogy block type; `lib/core/data/enums.dart:48-49` has both → verdict should be
  PASS (variation tool + block types exist).
- `dry-run-test/scenario_api_key_missing.md:18` — Step 5 says SystemMonitorService
  doesn't exist; `lib/core/services/system_monitor_service.dart:20` implements it →
  verdict should be PASS.
- `dry-run-test/scenario_*.md:36-50` (all 10 files) — `→ File \`issues/closed/...\``
  references must be re-pointed to `issues/open/` or removed (if gap resolved).
- `test/integration/agentic_e2e/*.dart` (8 inline comment references) — cited
  `issues/open/` paths only exist in `issues/closed/`.

## Solidification criteria

1. Update stale step verdicts in all 10 `dry-run-test/scenario_*.md` files to match
   current code reality (verified by the dynamic tests already in
   `scenario_validation_test.dart`).
2. Re-point or remove all `issues/closed/` references in scenario .md context-audit
   gaps: if the gap is resolved, remove the reference and mark the step PASS/PARTIAL;
   if the gap persists, file a new `issues/open/*.md` and reference it.
3. Fix stale `issues/open/` references in inline test comments (update to `closed/`
   with "was open" note, or re-file if still relevant).
4. Add lint tests to `scenario_validation_test.dart` that enforce §3.2 going forward:
   (a) step verdicts in .md match the dynamic test assertions, (b) every FAIL/PARTIAL
   context-audit reference resolves to `issues/open/`, (c) every `issues/open/`
   reference in test comments resolves to a file in `issues/open/`.
