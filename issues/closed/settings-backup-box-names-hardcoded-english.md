# Backup box display names hardcoded English for 5 of 36 box types
Status: claimed by opencode-ling at 2026-10-12T08:16:46Z

## Severity
Medium — Spanish-locale users see 5 English names mixed with localized ones in the backup/restore UI

## Affected area
`lib/features/settings/presentation/settings_screen.dart` (`_boxDisplayName`); surfaces in the export-backup summary dialog and the import-backup file-selection list

## Description
`_boxDisplayName` maps Hive box names to user-visible display names. 31 of its 36 cases use `l10n.backupBox*` keys, but the final five return hardcoded English:

```dart
case HiveBoxNames.agentMemory: return 'Agent Memory';
case HiveBoxNames.examResults: return 'Exam Results';
case HiveBoxNames.studentId: return 'Student ID';
case HiveBoxNames.dashboardLayoutPrefs: return 'Dashboard Layout';
case HiveBoxNames.dbVersion: return 'DB Version';
```

No `backupBox*` keys exist for these five boxes (the only similar keys, `studentIdMismatch*` and `examResultsSrsImpact`, are unrelated strings). The output is user-facing in two places:
- Export-backup summary dialog: `'${_boxDisplayName(e.key)}: ${l10n.recordCount(...)}'` entries listed in the AlertDialog content.
- Import-backup selection: `CheckboxListTile(title: Text(_boxDisplayName(key)))`.

An `es`-locale user sees e.g. "Materias: 42" next to "Agent Memory: 3" — English strings embedded in a Spanish UI.

## Steps to reproduce
1. Set the app language to Spanish (Profile → language).
2. Open Settings → Backup and start an export (or import an existing backup file).
3. Observe the box-name list.

**Expected vs Actual**

- **Expected:** all box names localized, e.g. "Memoria del agente", "Resultados de examen", "ID del estudiante", "Diseño del panel", "Versión de la BD".
- **Actual:** those five render in English while the other 31 boxes render in Spanish.

## Code analysis
- `lib/features/settings/presentation/settings_screen.dart:1239-1280` — `_boxDisplayName` switch; lines 1274-1278 are the five hardcoded returns; lines 1243-1273 show the 31 sibling cases all using `l10n.backupBox*`.
- `lib/features/settings/presentation/settings_screen.dart:1087-1089` — export summary builds `'<name>: <count>'` strings via `_boxDisplayName`, rendered in the dialog at lines 1137-1148.
- `lib/features/settings/presentation/settings_screen.dart:1483` — import-backup `CheckboxListTile(title: Text(_boxDisplayName(key)))`.
- `lib/l10n/generated/app_localizations.dart:7183-7369` — the 31 existing `backupBox*` getters (e.g. `backupBoxSubjects`; es `'Materias'` at `app_localizations_es.dart:4364`); none exist for `agentMemory`, `examResults`, `studentId`, `dashboardLayoutPrefs`, `dbVersion`.
- Closed `issues/closed/scanner-hardcoded-strings.md` — project precedent that hardcoded user-facing strings are filed as bugs.

## Suggested approach
Add five ARB keys — `backupBoxAgentMemory`, `backupBoxExamResults`, `backupBoxStudentId`, `backupBoxDashboardLayout`, `backupBoxDbVersion` — with Spanish translations (e.g. "Memoria del agente", "Resultados de examen", "ID del estudiante", "Diseño del panel", "Versión de la BD"), regenerate l10n, and replace the five hardcoded returns with the new keys so the switch is fully localized.
