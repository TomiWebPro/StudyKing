# SM-2 review log written in RAM but dropped on every save — interval logic degrades after reload
Status: claimed by mk-vision-solidifier at 2026-10-18T08:13:24Z (took over from sk-solidify-practice, stale)
## Vision ref

`agent_must_read.md` §86-87 (revisit old content intelligently; optimize for retention and mastery).

## Closeness: FRAGILE

SM-2 math runs; its memory doesn't survive. The engine appends `ReviewLogEntry` per review but both serializers persist only summary fields, so `variantGroupNextReview` / `isConceptDue` read an always-empty log after restart and fall back to `lastReview+1d`. Intervals silently flatten for returning students.

## Severity

Major — spaced-repetition correctness decays across restarts.

## Affected area

- Spaced repetition persistence

## Description

`spaced_repetition_engine.dart:147` appends `ReviewLogEntry` unbounded in RAM, but `spaced_repetition_service.dart:162-169` and `mastery_recorder.dart:294-301` persist only `{r,ef,pi,lr}` — `reviewLog` dropped on every save. Readers `variantGroupNextReview:308-319` / `isConceptDue:326-335` use `reviewLog.last.nextReview`, always empty post-reload → fallback `lastReview+1d`. No `maxInterval` clamp either (`scheduleReview:100-137` grows `prev×EF` unbounded). Companion scale faults: full-box `values.toList()+sort` per query (`spaced_repetition_service.dart:36-52,200,222,255`), 4 sequential writes/attempt (`mastery_recorder.dart:163-272`), attempt rows kept forever with no TTL.

## Student impact

A student returning after a break gets flattened +1d intervals instead of true SM-2 scheduling; variant-group and concept-due decisions degrade. Retention optimization quietly becomes recency heuristic.

## Steps to reproduce

1. Practice a question family; engine appends review-log entries in RAM.
2. Restart app (persist → reload drops `reviewLog`).
3. `variantGroupNextReview`/`isConceptDue` read empty log → `lastReview+1d` fallback; scheduling no longer reflects real history.

## Expected per vision vs Actual

- **Expected:** review history persisted (or log-dependent code removed), intervals survive restart, bounded growth (`maxInterval`, TTL/compaction).
- **Actual:** log written then discarded; fallback scheduling after every reload.

## Code analysis (file:line)

- `lib/features/practice/services/spaced_repetition_engine.dart:100-147,306-335` schedule + append + readers.
- `lib/features/practice/services/spaced_repetition_service.dart:36-52,162-169,193-267`.
- `lib/features/practice/services/mastery_recorder.dart:163-272,294-301`.

## Solidification criteria

Either persist the review log (with compaction/TTL + `maxInterval`) or delete log-dependent branches and document the fallback as intended; round-trip test proves intervals identical before/after restart.
