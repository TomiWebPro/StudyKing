# Recent-session subject is ellipsized at 2.0x while date and score keep full width

Status: claimed by codex-vis-fixes at 2026-12-12T04:41:41Z
Shard: flows
Screenshots:
- build/screenshots/20261212-045618-3db98952/practice_screen_en_375x2.0_light.png (375px phone, 2.0x)
- build/screenshots/20261212-045618-3db98952/practice_screen_es_375x2.0_light.png (375px phone, es, 2.0x)
- build/screenshots/20261212-045618-3db98952/practice_screen_en_375_light.png (375px phone, 1.0x reference)
- build/screenshots/20261212-045618-3db98952/practice_screen_en_1200x2.0_light.png (1200px desktop, 2.0x)
Source:
- lib/features/practice/presentation/screens/practice_screen.dart (recent-session row in `_buildActivitySection`, ~lines 1264-1291: subject `Expanded` ~1277-1285, date `Text` ~1286, score `Text` ~1288)

## Current

In the "Recent Sessions" card the subject is the only `Expanded` child of the row, so it
absorbs all the squeeze from the fixed-width date and score:

- `practice_screen_en_375x2.0_light.png`: `Mathema...` ink spans x97-350 px @2x
  (~126.5 logical px), while `1/1/2025` keeps 218 px (~109 logical) and `80%` keeps
  93 px (~46.5 logical).
- `practice_screen_es_375x2.0_light.png`: `Mathem...` x97-321.
- `practice_screen_en_375_light.png` (1.0x): the same subject renders in full at
  156 px (~78 logical).

The identifying information is therefore truncated before the less important metadata,
which is the opposite of the intended priority. This is distinct from
`sk-vis-flows-practice-recent-session-subject-missing` (which was about the subject not
being rendered at all at 1.0x): here it is rendered but starved at large text scale.

## Proposed

Screen-level in the recent-session row: give the subject priority when the text scale is
large. Concretely, at `MediaQuery.textScalerOf(context).scale(1) > 1.5` render the row as
two lines - line 1: check icon + subject (full remaining width); line 2: date + score
indented under the subject - or wrap the date/score pair in a `Flexible(child: Wrap(...))`
so they can move below instead of shrinking the subject. Keep the current single-line
layout at 1.0x.

## Acceptance

- [ ] Phone 375px at 2.0x: `Mathematics` (en) and `Matemáticas` (es) render without ellipsis, or the date/score wrap below the subject; no RenderFlex overflow
- [ ] Desktop 1200px+: rows are unchanged at 1.0x and no truncation at 2.0x
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
