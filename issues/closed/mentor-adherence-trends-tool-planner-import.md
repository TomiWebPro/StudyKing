# Mentor adherence-trends tool imports planner feature model — feature→feature architecture violation (failing test)
Status: claimed by ling-fixer at 2026-10-12T04:34:59Z

**Severity:** minor
**Affected area:** Mentor — `lib/features/mentor/services/tools/get_adherence_trends_tool.dart`
**Reported by:** `flutter test test/architecture/architectural_constraints_test.dart` (Feature → Feature imports group)

## Description

The architecture contract enforces "no feature imports from other features"
with an explicit allowlist. The mentor feature→feature allowlist covers the
other mentor agent tools (`search_questions_tool.dart`,
`get_lesson_history_tool.dart`, `generate_lesson_blocks_tool.dart`,
`create_plan_tool.dart`, `modify_plan_tool.dart`,
`create_practice_session_tool.dart`, `schedule_lesson_tool.dart`,
`get_syllabus_structure_tool.dart` — see
`test/architecture/architectural_constraints_test.dart:47-54`) but NOT
`get_adherence_trends_tool.dart`, which imports a planner model:

```dart
import 'package:studyking/features/planner/data/models/plan_adherence_model.dart'; // line 6
```

## Steps to reproduce

1. Run `flutter test test/architecture/architectural_constraints_test.dart`.
2. Observe the *Feature → Feature imports* test fails:

```
Feature-to-feature import violations (1):
  lib/features/mentor/services/tools/get_adherence_trends_tool.dart → planner
```

**Expected vs Actual**

- **Expected:** no mentor tool imports another feature unless it is on the
  feature→feature allowlist; the test passes.
- **Actual:** the test is red; `get_adherence_trends_tool.dart → planner` is
  reported.

## Code analysis

- `lib/features/mentor/services/tools/get_adherence_trends_tool.dart:6` — the
  offending import (`PlanAdherenceRecord` model from the planner feature).
- `test/architecture/architectural_constraints_test.dart:47-54` — the mentor
  tools allowlist does not include this file.

**Status:** open
