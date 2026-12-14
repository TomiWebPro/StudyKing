# Checklist step numbers only render after a step is completed

Status: open
Shard: dashboard
Screenshots:
- build/screenshots/20261214-051858-b5e77bc1/dashboard_screen_en_375_light.png (375px phone)
- build/screenshots/20261214-051858-b5e77bc1/dashboard_screen_en_1200_light.png (1200px desktop)
- build/screenshots/20261214-051858-b5e77bc1/dashboard_screen_es_375x2.0_light.png (375px phone, es, 2.0x)
- build/screenshots/20261214-051858-b5e77bc1/dashboard_screen_en_1920_light.png (1920px desktop)
Source:
- lib/features/dashboard/presentation/widgets/empty_dashboard_checklist.dart (EmptyDashboardChecklist, `showStepNumber` ~line 193, number chip ~lines 252-283)

## Current

Across every dashboard_screen golden in this run (375/768/800/1200/1440/1920, en and es, 1.0x-2.0x), none of the four "Getting Started" steps shows a step number: OCR of the checklist rows yields only the titles, subtitles and the single "Next Step" chip. The cause is `final showStepNumber = item.completed;` (~line 193), so the numbered chip is rendered only once a step is done - at which point the leading icon has already become a check circle, the title is struck through and the subtitle reads "Completed". Pending steps 2-4 therefore have no ordering cue at all (only the first incomplete step gets the "Next Step" chip), and when a step completes the chip appears and shifts its title row by the chip width plus its 6dp end padding.

## Proposed

Widget-level change in `empty_dashboard_checklist.dart`: show the number for pending steps rather than completed ones (`showStepNumber = !item.completed`), or show it on every row and reserve its width so completing a step does not reflow the title. The chip already uses `labelSmall` on `surfaceContainerHighest`, so no new styling is needed. Add widget-test coverage for a partially completed progress object - the completed-state rendering is currently untested.

## Acceptance

- [ ] Phone 375px: each pending step shows its number (1-4); the "Next Step" chip still marks the first incomplete step and no title wraps or ellipsizes.
- [ ] Desktop 1200px+ (two columns): numbers align in the title row of both columns; a completed step keeps the check icon, strike-through and "Completed" subtitle.
- [ ] Widget test covers pending and completed states.
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass.
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules).
