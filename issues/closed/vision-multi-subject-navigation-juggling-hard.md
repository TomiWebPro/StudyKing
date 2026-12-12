# Juggling 12 subjects is structurally possible but UX-hostile — planner hidden, labels truncated, lists unvirtualized
Status: claimed by sk-vision-solidifier at 2026-10-17T08:21:45Z
## Vision ref

`agent_must_read.md` §100 (learn and track multiple syllabi simultaneously; lessons for one syllabus; relative remaining-lesson count; nudge without overwork).

## Closeness: DRIFTING

Storage supports 12 subjects (no caps, collision-safe IDs); organizing them does not scale. Planner isn't a tab, the plan switcher truncates 12 titles, dashboard/planner lists refetch full mastery per card sequentially, and cross-subject prerequisites are uncreatable.

## Severity

Major — multi-syllabus daily-use UX.

## Affected area

- Multi-subject navigation + dashboard/planner lists

## Description

- Planner is not a tab (`main.dart:350-390` tabs = Dashboard/Subjects/Practice/Mentor/Focus/Settings); reached via dashboard-card push. Juggling = Subjects list → detail → back → separate Planner push, no subject picker in Planner AppBar. Per-tab stacks preserved (good) but no fast subject pivot.
- Plan switcher truncates: `planner_screen.dart:440-491` `ConstrainedBox(maxWidth:140)` + `goals.map(title).join(', ')` ellipsis — 12 titles unreadable.
- Dashboard switcher = 13 chips horizontal scroll, no search (`syllabus_switcher.dart:21-50`); breakdown = unvirtualized `Column` (`syllabus_breakdown_card.dart:24-41`); planner twin same (`subject_progress_tabs.dart:33-76`).
- Per-card full fetches: `syllabus_progress_card.dart:45-66` new `TopicRepository+init+getBySubject` + full `getAllMasteryStates` per card ×12 (comment admits prior 260% bug); provider sequential per-goal loop (`dashboard_data_providers.dart:428-499`: one mastery dump + one session dump, then `await getBySubject` per goal, `O(G·(M+S))` filters); due-counts loop same (`:255-258`). Subject list per-card `FutureBuilder(SessionRepository().getBySubject)` ×12 (`subject_list_screen.dart:95-102,167-170`).
- Cross-subject prereqs: dialog restricts to current subject (`topic_dependency_dialog.dart:38-39`, caller `subject_topics_tab.dart:161-165`); resolver drops external edges (`syllabus_resolver.dart:189,216,240-241` treats off-syllabus prereq as satisfied); any cycle fails whole syllabus (`:110-115`, no partial order). Only 9 seed curricula for 12 subjects (`curriculum_seed_data.dart:30-620`).
- Related correctness gaps tracked separately: `practice-at-risk-not-scoped-to-subject.md`, `teaching-syllabus-context-not-injected.md` (in-lesson switch).

## Student impact

A 12-subject student can store everything but cannot efficiently navigate, compare, or sequence it: truncated labels, chip-scroll hunting, repeated full-load waits, per-tick slider saves, and no cross-subject chains.

## Steps to reproduce

1. Create 12 subjects with topics; build a multi plan.
2. Open dashboard → 13-chip scroll, no search; open planner → 12 unvirtualized cards each refetching mastery.
3. Try Planner tab — doesn't exist; use dashboard card push. Try cross-subject prereq — dialog offers current-subject topics only.

## Expected per vision vs Actual

- **Expected:** searchable/virtualized syllabus lists, shared cached breakdown, subject picker in Planner, readable multi-plan label, cross-subject prereqs or explicit single-syllabus stance.
- **Actual:** eager unshared fetches, truncated labels, hidden planner entry, same-subject-only deps.

## Code analysis (file:line)

- `lib/main.dart:350-390,591,722-755,808-852` tabs/navigators.
- `lib/features/planner/presentation/planner_screen.dart:440-491`.
- `lib/features/dashboard/presentation/widgets/syllabus_switcher.dart:21-50`.
- `lib/features/dashboard/presentation/widgets/syllabus_breakdown_card.dart:24-41,89-112`.
- `lib/features/dashboard/providers/dashboard_data_providers.dart:255-258,423,428-499`.
- `lib/features/planner/presentation/widgets/syllabus_progress_card.dart:45-66`.
- `lib/features/subjects/presentation/subject_list_screen.dart:95-102,167-170`.
- `lib/features/planner/services/syllabus_resolver.dart:44-58,110-115,189,216,240-241,340-368`.

## Solidification criteria

12-syllabus dashboard/planner loads with one shared cached fetch, searchable virtualized lists, readable plan label, Planner reachable in ≤2 taps with subject scope, and cross-subject prereq either supported end-to-end or explicitly rejected with guidance. Test with 12 subjects asserts bounded fetch count + navigability.
