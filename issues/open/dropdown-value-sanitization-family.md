# Dropdown value-sanitization family: plan switcher, subject tabs, syllabus entries, language, quiet hours, session tracker, focus picker

Status: open

## Severity
Major — seven more instances of the "value ∉ items" `DropdownButton` assertion; each needs a one-line sanitize.

## Audit source
Read-only code audit, UI robustness (Dec 2026). Same root pattern as `upload-screen-subject-dropdown-assert` — consider extracting one shared `safeValue` helper and applying it everywhere.

## Affected area
1. `lib/features/planner/presentation/planner_screen.dart:401-428` — `DropdownButton<String>(value: currentId, …)` where `currentId = activeId ?? plans.first.planId`; `activeId` comes from a separate provider and can outlive the plan list (deleted plan, reload) → zero-match assert. Fix: `final ids = plans.map((p) => p.planId).toSet(); final currentId = (activeId != null && ids.contains(activeId)) ? activeId : plans.first.planId;`
2. `lib/features/planner/presentation/widgets/study_plan_tab.dart:451-467` — `initialValue: _selectedSubjectId` with items from `_allSubjects` only (no `''` sentinel, unlike siblings). Deleted subject or stale multi-syllabus id → assert; duplicate ids → "2 or more" branch. Fix: add `DropdownMenuItem(value: '', …)`, dedupe, `initialValue: ids.contains(_selectedSubjectId) ? _selectedSubjectId : null`.
3. `lib/features/planner/presentation/widgets/multi_syllabus_input.dart:101-116` — `initialValue: e.selectedSubjectId` with no `''` item at all: an entry with `selectedSubjectId == ''` (the sentinel other screens list) is itself absent → immediate assert. Fix: add the `'' → None` item, dedupe, sanitize per entry.
4. `lib/features/settings/presentation/profile_screen.dart:446-453` — `DropdownButton<String>(value: _language, …)` from persisted user state; any legacy/unsupported code (e.g. after trimming the locale list) ∉ items → profile screen crashes on open. Adjacent `subtitle:` already uses the safe `.firstOrNull ?? _language` pattern — `value:` did not. Fix: `value: AppLocale.values.any((l) => l.locale.languageCode == _language) ? _language : AppLocale.values.first.locale.languageCode` (and persist the repair).
5. `lib/features/settings/presentation/settings_screen.dart:2333-2357` — `DropdownButton<int>(value: budget.quietHoursStart/quietHoursEnd, …)` rendered when `hasQuietHours`; persisted hour outside `_hourItems` (schema migration, corrupt backup import, 24 vs 0–23) → assert; non-nullable `value:` means a null repair path also asserts. Fix: clamp/validate before build + validate on backup import.
6. `lib/features/sessions/presentation/session_tracker_screen.dart:395-413` (loader L65-91) — loader auto-picks `_selectedSubjectId = _subjects.first.id`; dropdown uses `initialValue: _selectedSubjectId.isNotEmpty ? _selectedSubjectId : null` with current-subjects-only items (no `''` sentinel). Deleted subject after auto-select → assert. Fix: sanitize each build, re-pick `first.id` when the stored id vanishes.
7. `lib/features/focus_mode/presentation/focus_timer_screen.dart:1521-1539` — mixes `null` and `''` (`initialValue: _selectedSubjectId.isEmpty ? null : _selectedSubjectId` but items contain an explicit `value: ''` row). Mapping oscillates and a deleted subject id asserts. Fix: pick one representation (`''` everywhere, drop the `? null` mapping) and sanitize against current ids.

## How to resolve (all seven)
Apply the per-site fix above; prefer one shared helper (e.g. `dropdownSafeValue<T>(current, validIds, {allowEmpty})`) used by every screen including the already-fixed UploadScreen/topic dropdowns. Add one regression widget test per site (stale id → fallback, no assert).

## Acceptance criteria
- [ ] Seven regression tests pass; manual stale/deleted-value walkthrough on each screen shows no red screen.
- [ ] `grep DropdownButton` review shows every `value:`/`initialValue:` guarded.
- [ ] Full `flutter test` passes.

## Related findings
`upload-screen-subject-dropdown-assert`, `dependent-topic-dropdowns-stale-value-assert`, `error-widgets-l10n-bang-crash-loop` (profile/settings screens overlap).
