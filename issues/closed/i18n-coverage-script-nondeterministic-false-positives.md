# `scripts/check_i18n_coverage.sh` reports random valid keys as MISSING (nondeterministic false positives)
Status: claimed by ling-3.1-flash at 2026-10-12T09:34:03Z

## Severity
Minor — tooling/CI gate; the i18n parity check fails non-deterministically on keys that exist

## Affected area
Tooling — `scripts/check_i18n_coverage.sh` (referenced by `l10n.yaml` and closed issues as the 100% key-parity gate)

## Description
Running `scripts/check_i18n_coverage.sh` on an unchanged, fully-parity ARB pair reports a
**random subset of valid keys as "MISSING" from `app_es.arb`** on every run, even though the
keys exist in both files (verified with `python3` JSON parsing: 1694 keys in each, zero
diff) and with direct `grep` of the file. The reported set differs between runs:

```
run 1: MISSING: titleRequired, contentUploadedSuccessfully            (2 keys)
run 2: MISSING: scheduleALesson, nudgeInactive48h, absenceDetectedBody (3 keys)
run 3: MISSING: colorPink, startYourFirstSession, noBadgesYet,
             notifChannelRevision                                     (4 keys)
run 4: MISSING: yourStudySchedule, colorDeepOrange, errorSavingProfile,
             minutesValue, modelLabel, answerTooShort,
             allStepsIdentified, sessionTypeFocus                     (8 keys)
```

Each of those keys is present in `lib/l10n/app_es.arb` (e.g. `"sessionTypeFocus": "Enfoque"`
at `app_es.arb:5662`, `"yourStudySchedule": "Su Horario de Estudio"` at `app_es.arb:55`).
Both files always report the same counts (`has 1537, expected 1537`).

Root cause: the script runs under `set -euo pipefail` (line 6) and the per-key check is a
pipeline:

```bash
if ! echo "$LOCALE_KEYS" | grep -qxF "$key"; then
```

`grep -q` exits as soon as it finds the match, while `echo` may still be writing the
~1500-line `$LOCALE_KEYS` string into the pipe. When `grep` wins the race, `echo` receives
SIGPIPE and exits 141; with `pipefail` the pipeline status becomes 141 (non-zero) even
though the match succeeded. The `if !` then treats a *successful* match as a failure and
prints a spurious `MISSING:` line. Whether the race happens is scheduling-dependent, hence
the random keys/count per run.

Impact: the parity gate (which `l10n.yaml` documentation and the fixer verification flow
rely on — "Run: scripts/check_i18n_coverage.sh (validates 100% key parity)") fails
randomly, producing false alarms and potentially blocking verification of unrelated fixes.

## Steps to reproduce
1. From the repo root, run `bash scripts/check_i18n_coverage.sh` several times.
2. Observe different `MISSING:` keys on different runs, always ending in
   `FAIL: app_es.arb is missing N key(s) (has 1537, expected 1537)`.
3. Confirm the reported keys exist: `grep -n '"sessionTypeFocus"' lib/l10n/app_es.arb`
   (present), or parse both ARB files with a JSON parser — key sets are identical.
4. Control: run the same loop without `set -o pipefail` (or with
   `grep -qxF "$key" <<< "$LOCALE_KEYS"`) — reports `missing total: 0` every time.

## Expected vs Actual
- **Expected:** deterministic result — `OK: app_es.arb has all 1537 keys (parity: 1537/1537)`
  and exit code 0, because both ARB files have identical key sets.
- **Actual:** a random number of random (but valid) keys reported `MISSING` and exit code 1
  on most runs.

## Code analysis
- `scripts/check_i18n_coverage.sh:6` — `set -euo pipefail` makes the pipeline status
  reflect the SIGPIPE'd `echo`.
- `scripts/check_i18n_coverage.sh:29` — `LOCALE_KEYS=$(grep ... || true)` builds a
  ~1500-line string variable.
- `scripts/check_i18n_coverage.sh:34` — `if ! echo "$LOCALE_KEYS" | grep -qxF "$key"; then`
  — `grep -q` early-exits on match; `echo` can still be writing → SIGPIPE → pipeline
  non-zero under `pipefail` → false `MISSING` at line 35.
- `scripts/check_i18n_coverage.sh:43-46` — the false positives propagate into the
  `FAIL:` summary and `exit 1`.

## Suggested approach
Replace the piped `echo | grep -q` membership test with a race-free one, e.g.:
- here-string (no pipe): `if ! grep -qxF "$key" <<< "$LOCALE_KEYS"; then ...`
- or load the locale keys into an associative array once (`declare -A have; while read -r k;
  do have[$k]=1; done <<< "$LOCALE_KEYS"`) and test `[[ -n "${have[$key]:-}" ]]`.
Either removes the `echo`-vs-`grep -q` race entirely while keeping `pipefail` enabled.
Then re-run the script multiple times to confirm it deterministically reports 100% parity.
