# dry-run-test/scenario_*.md files contain stale PASS/FAIL/PARTIAL traces that contradict current code — scenario scores cannot drive the §3.2 quarterly review
Status: claimed by e2e-scenario-builder at 2026-10-20T13:46:54Z
## Vision ref

`docs/vision_next_term.md` §3.1 (Validator loop):
> "Each scenario: plain-language goal → step expectations → PASS/PARTIAL/FAIL trace
> against code (file:line refs) → severity (BLOCKER/MAJOR/MINOR) + fix acceptance."
>
> "Validator loop: a scheduled agent re-traces scenarios against current code, marks
> COMPLETED/PARTIAL/NOT_COMPLETED, deletes done scenarios (>80% complete), files
> issues/open/dry_run_*.md for the rest."

`docs/vision_next_term.md` §3.2 (Acceptance criteria):
> "Every FAIL/PARTIAL maps to one issues/open/*.md with Status: open, severity,
> affected files, repro, expected-vs-actual, suggested approach."
>
> "Quarterly prompt/tool review driven by scenario scores, not vibes."

## Closeness: FRAGILE

The `dry-run-test/scenario_*.md` library (11 files covering all required personas:
new user, long-term user, API-key missing/offline, confused student, overworked student,
multisubject juggling, ingestion, practice review, adaptive practice, teacher feedback
loop) exists and structurally satisfies the count requirement (≥10 scenarios).

However, the PASS/FAIL/PARTIAL assessments embedded in these .md files are **stale** —
they assert FAIL/PARTIAL/PARTIAL for capabilities that the code now implements. This
directly violates §3.2 ("scenario scores, not vibes"): a builder reading the stale .md
files sees false FAIL traces and may implement capabilities that already exist (duplicate
work) or see real gaps as already-closed (missed work). The §3.1 validator loop calls
for re-tracing scenarios against current code, but no process updates the .md
documentation — only the test code (`scenario_validation_test.dart`) was fixed to read
the real `llmAgentToolsProvider` dynamically (closed: `scenario-validation-tests-stale-traces.md`).
The .md documentation itself drifts with every code change.

This is distinct from the closed `scenario-validation-tests-stale-traces.md`, which
addressed **test code** hardcoded snapshots in `scenario_validation_test.dart`,
`tool_trace_coverage_test.dart`, and `prompt_regression_test.dart`. The .md files in
`dry-run-test/` are the **source documentation** those tests audit against — and they
are not covered by any existing issue.

## Severity

Medium — not a runtime crash, but silently misleads the §3.2 quarterly review and
causes builders to work on already-implemented capabilities or overlook real gaps.
The scenario validation system that is supposed to drive prioritization produces
stale scores ("not vibes" is violated).

## Affected area

- `dry-run-test/scenario_api_key_missing.md` — Step 4 `FAIL`: "SystemMonitorService not
  yet implemented" (line 18). `SystemMonitorService` exists at `lib/core/services/system_monitor_service.dart:20`
  with `canRunHeavyPrepNow`, tested in `test/core/services/system_monitor_service_test.dart`.
- `dry-run-test/scenario_new_user_learn_chemistry.md` — Step 4 `FAIL`: "lesson-block
  generation is not exercised end-to-end in any test" (line 18). `GenerateLessonBlocksTool`
  is traced in `test/integration/agentic_e2e/tool_trace_coverage_test.dart` (line ~426,
  `hasLength(27)` dynamic count).
- `dry-run-test/scenario_longterm_user_accelerates.md` — Step 2 `PARTIAL`: "No tool wraps
  this for the agent" for `addSubjectToPlan` (line 16). Closed issue `e2e-mentor-add-subject-to-plan-tool-missing.md`
  confirms the tool was added and registered.
- `dry-run-test/scenario_confused_student_fractions.md` — Step 2 table says `FAIL`: "no
  `visual` or `analogy` block type" (line 16). Validation results (line 72-73) contradict:
  "LessonBlockType now has visual/analogy and explain_differently tool is registered." The
  file contradicts itself.
- `dry-run-test/scenario_offline_low_end_device_stress.md` — Step 4 `PARTIAL`: references
  `scenario_provider-config-not-injected.md` as "already open" (line 43). That issue is
  actually **closed** — no longer in `issues/open/`.
- `dry-run-test/scenario_practice_review_adaptive.md` — Tool audit says `review_mistakes`
  is `MISSING` (line 33). `scenario_practice_mistake_review.md` Step 2 says the same tool
  is `YES` — "registered in `llmAgentToolsProvider`." The two .md files contradict each
  other; `review_mistakes_tool.dart` exists in `lib/features/mentor/services/tools/`.

## Description

Each `dry-run-test/scenario_*.md` file contains a "Validation Results" section with
per-step PASS/PARTIAL/FAIL verdicts and `file:line` references against the codebase at
the time of writing. As the codebase evolved (SystemMonitorService built, 4 prep tools
registered, 27 agent tools traced in `tool_trace_coverage_test.dart`, `ScheduleRestDayTool`
added, `explain_differently`/`suggest_practice` registered, `review_mistakes` tool added,
`IdleExecutor`/`BulkIngestionService` persistence added), these .md files were never
updated. The stale assessments now misrepresent the current state of the code.

The closed issue `scenario-validation-tests-stale-traces.md` fixed the **test code**
to dynamically read `registeredToolNames` from `fakes.dart` (which mirrors
`llmAgentToolsProvider`) instead of hardcoding an 11-tool snapshot. But that fix only
ensures the **tests** produce current verdicts — the **.md documentation** that builders
read (and that §3.1 calls the "scenario" itself) still carries the old PASS/FAIL traces.
There is no automated or scheduled re-tracing of the .md files; they are hand-maintained
at authoring time and never revisited.

## Student impact

Builders and reviewers rely on scenario scores (§3.2: "driven by scenario scores, not
vibes") to prioritize the next sprint. With 6 of 11 .md files containing false FAIL
verdicts, the quarterly review is fed stale data. This means:

- Engineering effort may be spent re-implementing capabilities that already exist
  (e.g. SystemMonitorService, lesson-block E2E traces, review_mistakes tool).
- Real gaps in other scenarios may be masked by .md files that already claim "no issues."
- The §3.1 promise that "a scheduled agent re-traces scenarios against current code"
  is not fulfilled for the .md documentation layer — only the test assertion layer.

## Steps to reproduce (real student journey mapped to builder workflow)

1. A builder picks up the quarterly scenario review (§3.2) and reads
   `dry-run-test/scenario_api_key_missing.md` Step 5.
2. The .md says `FAIL` — "SystemMonitorService not yet implemented."
3. The builder opens the codebase and finds `lib/core/services/system_monitor_service.dart:20`
   — the service is fully implemented and tested.
4. The builder has wasted review time on a ghost gap. Meanwhile, `scenario_practice_review_adaptive.md`
   says `review_mistakes` is `MISSING`, which contradicts `scenario_practice_mistake_review.md`
   which says it exists — the builder cannot trust either .md file.

## Expected per vision vs Actual in code

- **Expected (§3.1):** The .md scenario files are re-traced against current code. Each
  PASS/FAIL/PARTIAL verdict reflects the actual state of the code at trace time, with
  accurate `file:line` references. Stale verdicts that flip from FAIL → PASS are updated
  automatically (or flagged for manual review) by the validator loop.
- **Actual:** The .md files are static documents written once at authoring time. No
  process updates them when the codebase evolves. 6 of 11 files now contain at least
  one assessment that contradicts current code. The validator test (`scenario_validation_test.dart`)
  reads the real tool set dynamically but does not update the .md documentation.

## Code analysis (file:line)

- `dry-run-test/scenario_api_key_missing.md:18` — Step 5 `FAIL`: "SystemMonitorService not
  yet implemented" → contradicts `lib/core/services/system_monitor_service.dart:20`
  (class exists, `canRunHeavyPrepNow` getter, `NoopSystemMonitorService`,
  `PlatformSystemMonitorService` all implemented).
- `dry-run-test/scenario_new_user_learn_chemistry.md:18` — Step 4 `FAIL`: "lesson-block
  generation is not exercised end-to-end in any test" → contradicts
  `test/integration/agentic_e2e/tool_trace_coverage_test.dart:2171-2176`
  (asserts `registeredToolNames hasLength(27)` dynamically from the real provider).
- `dry-run-test/scenario_longterm_user_accelerates.md:16` — Step 2 `PARTIAL`: "No tool
  wraps this for the agent" for subject addition → contradicts
  `lib/core/providers/llm_agent_providers.dart` (tools registered;
  closed issue `e2e-mentor-add-subject-to-plan-tool-missing.md` resolved).
- `dry-run-test/scenario_confused_student_fractions.md:16,72-73` — Step 2 table says
  no `visual`/`analogy` block type → contradicts its own Validation Results (line 72)
  and `lib/core/data/enums.dart` (`LessonBlockType` now includes `visual`, `analogy`).
- `dry-run-test/scenario_offline_low_end_device_stress.md:43` — references
  `scenario_provider-config-not-injected.md` as "already open" → that issue is now
  **closed** (not in `issues/open/`).
- `dry-run-test/scenario_practice_review_adaptive.md:33` — says `review_mistakes` is
  `MISSING` → contradicts `dry-run-test/scenario_practice_mistake_review.md:33`
  (says `review_mistakes_tool.dart` is `YES`) and
  `lib/features/mentor/services/tools/review_mistakes_tool.dart` (exists and registered).
- `lib/features/mentor/services/tools/review_mistakes_tool.dart` — tool exists (not missing).
- `lib/features/mentor/services/tools/explain_differently_tool.dart` — registered.
- `lib/features/mentor/services/tools/suggest_practice_tool.dart` — registered.

## Solidification criteria

A builder reviewing any scenario .md file can trust its PASS/FAIL/PARTIAL verdicts to
match current code. Concretely:

1. Re-trace all 11 `dry-run-test/scenario_*.md` files against current code and update
   every stale PASS/FAIL/PARTIAL verdict + `file:line` reference. Specifically:
   - Mark Step 5 of `scenario_api_key_missing.md` as `PASS` (SystemMonitorService exists).
   - Mark Step 4 of `scenario_new_user_learn_chemistry.md` as `PASS` (lesson-block
     generation is traced in `tool_trace_coverage_test.dart`).
   - Mark Step 2 of `scenario_longterm_user_accelerates.md` as `PASS` (add-subject tool
     is registered; closed issue was resolved).
   - Fix the internal contradiction in `scenario_confused_student_fractions.md` — the
     Step 2 table should say `visual`/`analogy` block types exist (matching its own
     Validation Results section).
   - Update the issue-reference status in `scenario_offline_low_end_device_stress.md` —
     `scenario_provider-config-not-injected.md` is CLOSED, not open.
   - Mark `review_mistakes` as `YES` in `scenario_practice_review_adaptive.md` (matching
     `scenario_practice_mistake_review.md`).
2. Add a CI lint or scheduled validator step that checks each scenario .md's verdict
   against the real provider set (`registeredToolNames` from `fakes.dart`) and service
   inventory, flagging any .md that asserts a tool is `MISSING` when it is registered
   (or asserts `PASS` for a service that does not exist). This enforces §3.1's
   "re-trace against current code" for the documentation layer, not just the test layer.
3. Each scenario .md's "Validation Results" section includes a "Last re-traced: <date>"
   timestamp and the git commit hash against which it was validated, so drift is visible
   at a glance.
