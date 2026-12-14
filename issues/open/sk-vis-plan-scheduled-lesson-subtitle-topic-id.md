# Scheduled lessons: subtitle shows the raw topic id under the already-resolved lesson title

Status: open
Shard: plan
Screenshots:
- build/screenshots/20261214-031246-2da906a7/planner_populated_schedule_en_375_light.png (375px phone)
- build/screenshots/20261214-031246-2da906a7/planner_populated_schedule_es_375_light.png (375px phone, es)
- build/screenshots/20261214-031246-2da906a7/planner_populated_schedule_en_1200_light.png (1200px desktop)
Source:
- lib/features/planner/presentation/widgets/scheduled_lessons_section.dart (ListTile title ~lines 49-54, subtitle ~lines 55-62)
- lib/l10n/app_en.arb (lessonTimeStatus template "{topicId}, {time}{completedSuffix}", ~line 5960)

## Current
The tile title resolves a human-readable name (`lesson.tutorMetadata?.topicTitle ?? lesson.topicId`), but the subtitle passes `lesson.topicId` straight into `l10n.lessonTimeStatus`, whose template is "{topicId}, {time}{completedSuffix}". The result is a machine identifier rendered under the readable title - "t1, 9:00 AM" in the golden fixture, a UUID-like id with real data - instead of useful context (subject, duration, status). It is the only place in the tile that leaks an internal id to the user, and the same id is already shown in the title when no title exists.

## Proposed
Widget-level change in `scheduled_lessons_section.dart`: keep the id for lookup but pass a human-readable label to the subtitle. Resolve the title once (`final title = ...`) and pass it - or the subject title when available - to the existing `lessonTimeStatus` template, e.g. `l10n.lessonTimeStatus(title, time, suffix)`. If a subject label is preferred over the topic title, add a dedicated key (`lessonTimeOnly(time, completedSuffix)`) and keep `lessonTimeStatus` for the topic case; update both `app_en.arb` and `app_es.arb` together. Do not rename placeholders in only one locale.

## Acceptance
- [ ] Phone 375px: no id-like token in the scheduled lesson subtitle, en and es; the longest es subtitle still wraps/fits inside the ListTile without clipping
- [ ] Desktop 1200px+: same, subtitle consistent with the resolved title
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
