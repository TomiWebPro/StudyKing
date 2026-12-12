# Scenario simulation library below vision §3.2 acceptance — only 5 of ≥10 required scenarios; validation covers 3
Status: claimed by sk-e2e-agent at 2026-10-17T10:52:46Z (took over from sk-scenario-builder, stale)
## Vision ref

`docs/vision_next_term.md` §3.1 (What to build):
> "`dry-run-test/scenario_<topic>.md` library … actually create the folder + first
> 5–10 scenarios":
>   - New user / first launch ("learn IB Chemistry in 90 days, no materials").
>   - Long-term user accelerates pace; switches subject; reschedules class.
>   - API-key missing / provider switch; offline / low-end device.
>   - Confused student ("I don't get fractions, explain differently" ×3).
>   - Overworked student (late-night, streak break, wellbeing nudge).

`docs/vision_next_term.md` §3.2 (Acceptance criteria):
> "≥10 scenarios covering the personas above; no duplicates."

## Closeness: DRIFTING

The scenario library and its validator harness were recently created (commit
`8dbefab "test: add agentic e2e tests … + ailab dry-run scenarios"`). They hit the
lower bound of the §3.1 "5–10" range but do **not** meet the §3.2 acceptance bar of
**≥10 scenarios**. The `dry-run-test/` folder contains exactly **5** scenario files:

1. `dry-run-test/scenario_new_user_learn_chemistry.md`
2. `dry-run-test/scenario_api_key_missing.md`
3. `dry-run-test/scenario_longterm_user_accelerates.md`
4. `dry-run-test/scenario_confused_student_fractions.md`
5. `dry-run-test/scenario_overworked_student.md`

The validator (`test/integration/agentic_e2e/scenario_validation_test.dart`) traces
only **3 of the 5** scenarios — confused-student (`ScenarioValidationTest:29`),
overworked-student (`ScenarioValidationTest:225`), and provider-switch/longterm-user
(`ScenarioValidationTest:260`). The two newest-user scenarios
(`scenario_new_user_learn_chemistry.md`, `scenario_api_key_missing.md`) have **no
executable validation** that re-traces them against current code.

We are getting closer (the library + validator harness now exist), but the count
gap is real and verifiable: 5 < 10, and validation coverage is 3/5.

## Severity

Major — the scenario library is the engine that "drives the tool backlog" (§3.2:
"Quarterly prompt/tool review driven by scenario scores, not vibes"). At 5 of 10
scenarios and 3 of 5 validated, half the persona journeys are untested, so the
context/tool audits that feed the agent backlog are incomplete.

## Affected area

`dry-run-test/` — 5 scenario files; vision §3.2 requires ≥10.
`test/integration/agentic_e2e/scenario_validation_test.dart:29,225,260` — validates
only confused-student, overworked-student, and provider-switch scenarios.
`dry-run-test/scenario_new_user_learn_chemistry.md` and
`dry-run-test/scenario_api_key_missing.md` — have no validation test.

## Student impact

A student on a low-end device with no API key opens the mentor and says "I want to
learn IB Physics — I'm offline." Because `scenario_new_user_learn_chemistry.md` and
`scenario_api_key_missing.md` are defined but never re-validated against current code,
there is no executable guarantee that the first-launch + offline + provider-switch
journeys still behave as designed. Regressions in onboarding, offline context
injection, or low-end-device deferral accumulate without a scenario trace catching them.

## Steps to reproduce

1. `ls dry-run-test/*.md | wc -l` → 5.
2. `grep -n "group(" test/integration/agentic_e2e/scenario_validation_test.dart` → 3
   scenario groups (confused-student, overworked-student, provider-switch).
3. Compare to §3.2 acceptance: "≥10 scenarios …; no duplicates."
4. Observe: 5 scenarios (5 short of acceptance); 2 of 5 have no validator test.

## Expected per vision vs Actual

- **Expected:** `dry-run-test/` contains ≥10 scenario files covering all the §3.1
  personas (new user, long-term user accelerate/reschedule/switch, API-key/provider/
  offline/low-end, confused student, overworked student) with no duplicates, and every
  scenario has an entry in `scenario_validation_test.dart` that re-traces it against
  current code producing a PASS / PARTIAL / FAIL verdict + tool/context audit.
- **Actual:** 5 scenario files (below the ≥10 bar); validation traces only 3 of 5;
  `scenario_new_user_learn_chemistry.md` and `scenario_api_key_missing.md` are
  unvalidated.

## Code analysis

- `dry-run-test/scenario_new_user_learn_chemistry.md:1` — scenario exists, no validator.
- `dry-run-test/scenario_api_key_missing.md:1` — scenario exists, no validator.
- `dry-run-test/scenario_longterm_user_accelerates.md:1` — validated only for the
  provider-switch sub-audit (`scenario_validation_test.dart:260`).
- `dry-run-test/scenario_confused_student_fractions.md:1` — validated
  (`scenario_validation_test.dart:29`).
- `dry-run-test/scenario_overworked_student.md:1` — validated
  (`scenario_validation_test.dart:225`).
- `test/integration/agentic_e2e/scenario_validation_test.dart:24-289` — 3 scenario
  groups only; no group for `scenario_new_user_learn_chemistry` or
  `scenario_api_key_missing`.
- `docs/vision_next_term.md:116-137` — §3.1 describes `scenario_<topic>.md` and the
  validator loop that "deletes done scenarios (>80% complete), files
  `issues/open/dry_run_*.md` for the rest."

## Solidification criteria

Add ≥5 more scenario files to `dry-run-test/` (reaching ≥10 total) covering the
remaining §3.1 personas with no duplicates, and add a `scenario_validation_test.dart`
group for every scenario so each is re-traced against current code producing a
PASS/PARTIAL/FAIL verdict + tool/context audit. A student journey (e.g. "first launch
learning IB Chemistry offline") is executable as a fake-mode e2e trace that asserts the
verdict and files `issues/open/scenario-*.md` gaps for any FAIL/PARTIAL step.
