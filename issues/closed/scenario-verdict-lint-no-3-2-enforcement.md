# Scenario verdict lint does not enforce §3.2 "Every FAIL/PARTIAL maps to one issues/open/*.md"

Status: claimed by builder-agent at 2026-10-20T16:43:08Z
## Vision ref

`docs/vision_next_term.md` §3.2 (Acceptance criteria):
> "Every `FAIL/PARTIAL` maps to one `issues/open/*.md` with `Status: open`, severity,
> affected files, repro, expected-vs-actual, suggested approach."

`docs/vision_next_term.md` §3.1 (Validator loop):
> "Validator loop: a scheduled agent re-traces scenarios against current code, marks
> `COMPLETED/PARTIAL/NOT_COMPLETED`, deletes done scenarios (>80% complete), files
> `issues/open/dry_run_*.md` for the rest."

## Closeness assessment

DRIFTING — The `scenario_validation_test.dart` has a "Scenario .md verdict lint" group (lines
1734–1856) that parses tool-audit table rows from each `dry-run-test/scenario_*.md` file and
checks them against `registeredToolNames`. This lint catches stale tool audit entries (e.g. a
tool marked MISSING when it is actually registered). However, the lint does **not** enforce
§3.2's core requirement that every FAIL/PARTIAL step verdict map to an `issues/open/*.md`
file. It also does not verify that the `issues/open/` references cited in the .md files and in
test-code comments actually resolve to files in `issues/open/` (as opposed to `issues/closed/`
or non-existent paths).

As a result, all 10 scenario .md files currently satisfy the lint while silently violating
§3.2: every FAIL/PARTIAL context-audit gap is attributed to a `issues/closed/*.md` file, and
several test comments cite `issues/open/` paths that live in `closed/` only.

## Severity

Medium — not a runtime crash, but the §3.1/§3.2 scenario-driven review process that is
supposed to drive quarterly tool/prompt prioritisation ("driven by scenario scores, not
vibes") is structurally unable to detect its own staleness. A builder acting on a stale
scenario verdict may re-implement an already-fixed capability or overlook a real gap because
a tracking issue was closed while the .md still says FAIL/PARTIAL.

## Affected area

- `test/integration/agentic_e2e/scenario_validation_test.dart:1734-1856` — the verdict lint
  group; checks tool audit rows and structural properties (Last re-traced timestamp, RESULT
  line) but does NOT parse step PASS/FAIL/PARTIAL verdicts or verify `issues/open/`
  references.
- `dry-run-test/scenario_*.md` (all 10 files) — each context-audit gap line points to
  `issues/closed/`, never `issues/open/`.
- `test/integration/agentic_e2e/scenario_validation_test.dart:11` — comment cites
  `issues/open/e2e-teaching-missing-context-injection.md` (actually in `closed/`).
- `test/integration/agentic_e2e/scenario_validation_test.dart:142` — comment cites
  `issues/open/scenario-validation-hardcoded-prompts-false-verdicts.md` (actually in
  `closed/`).
- `test/integration/agentic_e2e/tool_trace_coverage_test.dart:4` — comment cites
  `issues/open/e2e-missing-tool-trace-coverage.md` (actually in `closed/`).
- `test/integration/agentic_e2e/retry_backoff_e2e_test.dart:4` — comment cites
  `issues/open/e2e-llm-grant-no-retry-backoff.md` (actually in `closed/`).

## Description

The `scenario_validation_test.dart` "Scenario .md verdict lint against current code" group
was introduced (per closed `scenario-validation-tests-stale-traces.md`) to parse tool-audit
table rows from each `dry-run-test/scenario_*.md` file and verify them against
`registeredToolNames`:

1. `test('no scenario .md marks a registered tool as MISSING', ...)` — line 1770
2. `test('no scenario .md marks an unregistered tool as YES', ...)` — line 1799
3. `test('every scenario .md has a Last re-traced timestamp', ...)` — line 1826
4. `test('every scenario .md tool audit has a Result line', ...)` — line 1840

This lint passes for all 10 scenarios. However, it does not verify the two remaining
§3.2 acceptance sub-requirements:

**a) Step verdict freshness** — §3.1 requires each scenario to carry a
"PASS/PARTIAL/FAIL trace against code (`file:line` refs)." The lint never checks whether
the step verdicts in the .md Validation Results section match the current code. Concrete
example: `scenario_confused_student_fractions.md` Step 1 Validation Result says
"FAIL — no confusion detection in teaching prompt" (line 71), but
`lib/features/teaching/services/prompts/prompts.dart:89-92` injects a
`_buildConfusionDirective` when `confusionCount >= 2`. The dynamic test at
`scenario_validation_test.dart:146-155` asserts the directive IS injected (PASS), yet the
.md file still says FAIL and the lint catches nothing.

**b) §3.2 issue-reference compliance** — §3.2 requires "Every FAIL/PARTIAL maps to one
`issues/open/*.md`." The grep below shows ALL 10 scenario .md files attribute their
context-audit gap to a `issues/closed/*.md` file:

| Scenario file | Issue referenced | Actual location |
|---|---|---|
| `scenario_new_user_learn_chemistry.md:50` | `scenario-new-user-missing-materials-nudge.md` | `issues/closed/` |
| `scenario_api_key_missing.md:45` | `scenario-offline-context-not-injected.md` | `issues/closed/` |
| `scenario_confused_student_fractions.md:36,50` | `e2e-teaching-missing-context-injection.md` | `issues/closed/` |
| `scenario_ingestion_pdf_to_knowledge_base.md:47` | `scenario-ingestion-search-context-not-injected.md` | `issues/closed/` |
| `scenario_overworked_student.md:49` | `scenario-wellbeing-context-not-injected.md` | `issues/closed/` |
| `scenario_longterm_user_accelerates.md:49` | `scenario-provider-config-not-injected.md` | `issues/closed/` |
| `scenario_practice_mistake_review.md:46` | `scenario-practice-review-context-not-injected.md` | `issues/closed/` |
| `scenario_practice_review_adaptive.md:47` | `scenario-practice-context-not-injected.md` | `issues/closed/` |
| `scenario_teacher_feedback_loop.md:49` | `e2e-teaching-missing-context-injection.md` | `issues/closed/` |
| `scenario_offline_low_end_device_stress.md:43` | `scenario-provider-config-not-injected.md` | `issues/closed/` |
| `scenario_multisubject_juggling.md:53` | `scenario-multisubject-context-not-injected.md` | `issues/closed/` |

Additionally, `scenario_offline_low_end_device_stress.md:43` calls
`scenario_provider-config-not-injected.md` "already open" — it is in fact closed. And
`scenario_multisubject_juggling.md:21` calls `vision-multi-subject-navigation-juggling-hard.md`
an "open issue" — it is also in `issues/closed/`.

## Student impact

The §3.2 scenario review is supposed to drive quarterly prioritisation "not vibes." With the
lint unable to detect §3.2 violations, the review produces false confidence: scenarios
report FAIL/PARTIAL gaps whose tracking issues are already closed, so builders cannot tell
which gaps are real and which are resolved. A real student-facing gap (e.g. teaching mode
bypassing AgentLoop so `explain_differently` cannot be invoked during lessons) may be masked
by a scenario that says PASS (because the tool exists) while a closed issue says the
context-injection gap is resolved — leaving the student with no escalation path after "I don't
get it" ×3.

## Steps to reproduce (builder workflow mapped to student impact)

1. A builder runs the quarterly scenario review per §3.2: `flutter test
   test/integration/agentic_e2e/scenario_validation_test.dart`.
2. The "Scenario .md verdict lint" group passes for all 10 scenarios — no violations.
3. The builder reads `dry-run-test/scenario_confused_student_fractions.md` Step 1:
   "FAIL — no confusion detection in teaching prompt."
4. The builder opens `lib/features/teaching/services/prompts/prompts.dart:89-92` and finds
   confusion detection IS implemented — the .md verdict is stale, but the lint said nothing.
5. The builder reads the context-audit gap: "→ File `issues/closed/e2e-teaching-missing-context-injection.md`"
   — but §3.2 requires it to be `issues/open/`. The lint never flagged this.
6. The builder cannot trust the scenario scores and must manually cross-check every verdict
   against code — exactly the "vibes" process §3.2 seeks to eliminate.

## Expected per vision vs Actual in code

- **Expected (§3.2):** The verdict lint parses each scenario .md's step PASS/FAIL/PARTIAL
  verdicts and context-audit gap table, verifies every FAIL/PARTIAL entry has a
  corresponding `issues/open/*.md` reference (not `issues/closed/`), and fails the build if
  any FAIL/PARTIAL maps to a closed or non-existent issue.
- **Actual:** The lint (lines 1770–1855) only checks tool-name↔registration consistency,
  "Last re-traced" timestamp presence, and RESULT-line presence. It does not parse step
  verdicts or verify issue-reference compliance with §3.2.

## Code analysis (file:line)

- `test/integration/agentic_e2e/scenario_validation_test.dart:1770` — first verdict-lint
  test; checks tool audit only.
- `test/integration/agentic_e2e/scenario_validation_test.dart:1826` — checks timestamp
  only.
- `test/integration/agentic_e2e/scenario_validation_test.dart:1840` — checks RESULT line
  only.
- No test in this file parses the "Validation Results" section's step verdicts or the
  context-audit gap table's `issues/open/` references.
- `dry-run-test/scenario_confused_student_fractions.md:71` — Step 1 says FAIL but code at
  `lib/features/teaching/services/prompts/prompts.dart:89-92` implements confusion detection.
- `dry-run-test/scenario_confused_student_fractions.md:16` — Step 2 table says no
  visual/analogy block type, but `lib/core/data/enums.dart:48-49` has both.
- `dry-run-test/scenario_confused_student_fractions.md:36,50` — gap attributed to
  `issues/closed/e2e-teaching-missing-context-injection.md`.
- All other scenario .md files similarly reference `issues/closed/` (see table above).

## Solidification criteria

The verdict lint enforces §3.2 so that stale assessments and misreferenced issues are caught
automatically:

1. Add a lint test that parses the "Validation Results" section of each `dry-run-test/
   scenario_*.md` file and extracts step verdicts (PASS/PARTIAL/FAIL) with their `file:line`
   references, then cross-checks each FAIL/PARTIAL verdict against the actual code at the
   cited location (e.g. if the .md says "no confusion detection" but the source line shows a
   confusion-detection directive, flag it as stale).
2. Add a lint test that parses the context-audit gap table and "→ File `issues/...`"
   references in each scenario .md, and asserts every such reference resolves to a file in
   `issues/open/` (not `issues/closed/` and not missing). This directly enforces §3.2's
   "Every FAIL/PARTIAL maps to one `issues/open/*.md` with `Status: open`."
3. Add a lint test that scans `test/integration/agentic_e2e/*.dart` for inline comments
   referencing `issues/open/` and verifies each path exists in `issues/open/` (flagging
   `scenario_validation_test.dart:11`, `scenario_validation_test.dart:142`,
   `tool_trace_coverage_test.dart:4`, `retry_backoff_e2e_test.dart:4` as stale references
   to closed issues).
4. All lint tests pass: `flutter test test/integration/agentic_e2e/scenario_validation_test.dart`.
