# "Subjects" button is a mode toggle labelled like a field

Status: claimed by codex-vis-fixes at 2026-12-12T01:49:02Z
Shard: plan
Screenshots:
- build/screenshots/20261211-114052-2ae33312/planner_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-114052-2ae33312/planner_screen_en_1200_light.png (1200px desktop)
- build/screenshots/20261211-114052-2ae33312/planner_screen_es_1200_light.png (1200px desktop, es)
Source:
- lib/features/planner/presentation/widgets/study_plan_tab.dart (_buildPlanHeader, TextButton.icon ~330-352, `_useMultiSyllabus` ~46)
- lib/features/planner/presentation/widgets/multi_syllabus_input.dart (reused `courseSubject` label ~104)

## Current

Next to the "Create Study Plan" heading the only action is a `TextButton.icon`. It is a mode toggle, but its label names the current content type ("Subjects" with a book icon); after tapping, the form becomes a list of subject cards and the same button flips to "Course/Subject" - the exact label of the dropdown inside those cards. There is no selected state, chevron, switch or check indicator, so it reads like a stray field label and users cannot tell that tapping switches the form mode or what the two modes are.

## Proposed

Make the toggle explicit instead of reusing a field label. Preferred: a two-option `SegmentedButton` ("One subject" / "Several subjects", new l10n keys) or, minimally, keep the icon button but use a stable action label ("Multi-subject plan") with a check/swap icon and a selected state that reflects `_useMultiSyllabus`. Scope: widget-level (`study_plan_tab.dart` header + 2-3 l10n strings); no layout change to the form itself.

## Acceptance

- [ ] Phone 375px: the control communicates both modes and the active one without tapping (visible selected state)
- [ ] Desktop 1200px+: same, and the label no longer duplicates the `Course/Subject` dropdown label
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
