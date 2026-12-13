# Backups and exports ship PII/keys unencrypted with no warning

Status: open

## Severity
Major — one tap exports a de-anonymized learning dossier (or full backup with keys) to any app the OS offers.

## Audit source
Read-only security audit (Dec 2026).

## Affected area
- `lib/core/data/hive_box_names.dart:54-86` (`allBackupBoxes` includes `profile`, `settings`, …); `lib/features/settings/services/data_backup_service.dart:276-304` (`password null → plaintext`; `effectivePassword = encryptionPassword.isEmpty ? null : encryptionPassword`); `lib/features/settings/presentation/settings_screen.dart:1107-1147,1240-1247`.
- `lib/core/services/progress_export_service.dart:251-254,406-431` (`pw.Text(l10n.pdfStudentId(studentId))` in PDF; CSV with IDs); `lib/features/sessions/services/session_export_service.dart:41-71,257-335` (`Session ID,Student ID,Subject,…` CSV header + direct `SharePlus` share); `lib/core/utils/question_export_utils.dart:53-88`.
- Temp files: `session_export_service.dart:194-255`, `question_export_utils.dart:53-88`, `settings_screen.dart:96-115,1244-1269` — export to temp/persistent dirs, share, no delete-after-share, no file-mode hardening.

## Description
A user accepting the default/plaintext backup exports API keys + full learning history as readable JSON/`.skbsk` and can share it externally. Progress/session/question exports embed `studentId`/timestamps/accuracy/badges with no password option (unlike backups) and no anonymize toggle. Exported temp files linger on disk after sharing — re-readable on rooted/shared devices. (Positive controls already present: plaintext-key warning + sensitive-data exclusion dialog at `settings_screen.dart:1062-1083,1109-1132`; auto-backup already excludes `settings` at `settings_screen.dart:108-110`, `main.dart:91` — extend these patterns, don't reinvent.)

## How to resolve
1. Default to encrypted backups (require a password or generate one); if plaintext export stays, strip `settings`/`profile` keys by default with explicit opt-in + the existing warning.
2. Add the same export-warning dialog + an "anonymize IDs" toggle to progress/session/question shares; reuse the backup password-encryption path for these exports.
3. Delete temp export files after the share completes/cancels (best-effort); use app-private dirs; cap retained auto-backups.
4. Tests: default backup is encrypted; plaintext path excludes keys unless opted in; export with anonymize drops IDs.

## Acceptance criteria
- [ ] No default path writes keys/PII in cleartext; warnings + opt-in where plaintext remains.
- [ ] Temp files cleaned up; new tests pass; full `flutter test` passes.

## Related findings
`hive-unencrypted-and-keys-in-plaintext`, `api-key-distribution-and-http-endpoints`.
