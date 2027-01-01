import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/share_outcome.dart';
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'package:studyking/features/settings/services/data_backup_service.dart';
import 'settings_screen_test_helpers.dart';

/// Backup service fake whose export succeeds unless [exportFails], and
/// whose share step succeeds unless [shareFails]. Records what ran.
class _RecordingBackupService extends FakeDataBackupService {
  _RecordingBackupService({this.exportFails = false, this.shareFails = false});

  final bool exportFails;
  final bool shareFails;
  bool clearCalled = false;
  String? sharedPath;

  @override
  Future<Result<String>> exportAllData({
    required Map<String, List<Map<String, dynamic>>> boxData,
    String? filename,
    BackupDirectory outputDir = BackupDirectory.temporary,
    bool compress = true,
    String? encryptionPassword,
  }) async {
    exportAllDataCalled = true;
    if (exportFails) return Result.failure('Backup destination unavailable');
    return Result.success('/tmp/test_backup.skbak');
  }

  @override
  Future<Result<ShareOutcome>> shareBackupFileAndCleanup({
    required String filePath,
    required Future<Result<ShareOutcome>> Function() share,
  }) async {
    sharedPath = filePath;
    if (shareFails) return Result.failure('Could not share backup: simulated');
    return Result.success(ShareOutcome.shared);
  }

  @override
  Future<Result<void>> clearStudyData() async {
    clearCalled = true;
    return Result.success(null);
  }
}

Future<void> _signOutWithBackup(WidgetTester tester) async {
  await scrollToWidget(tester, find.text('Sign Out'));
  await tester.tap(find.text('Sign Out').last);
  await tester.pumpAndSettle();
  await tester.tap(find.text('Clear all study data'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Back up before signing out'));
  await tester.pumpAndSettle();
  await tester.tap(find.widgetWithText(FilledButton, 'Sign Out'));
  await tester.pumpAndSettle();
}

Future<void> _exportBackupExcludingSensitiveData(WidgetTester tester) async {
  await scrollToWidget(tester, find.widgetWithText(ListTile, 'Export Backup'));
  await tester.tap(find.widgetWithText(ListTile, 'Export Backup'));
  await tester.pumpAndSettle();
  // Walk the export dialogs: mode (safe default), any skipped/unreadable
  // warning, then the encryption-password sheet. Each primary action is
  // labelled Export Backup; stop once the export has started (no dialog).
  for (var i = 0; i < 4; i++) {
    final action = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.widgetWithText(FilledButton, 'Export Backup'),
    );
    if (action.evaluate().isEmpty) break;
    await tester.tap(action.last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Pumps the fake clock together with the real event loop until [done]
/// holds: the backup file-size read is real file I/O, which only
/// completes while the real event loop runs.
Future<void> _pumpRealIo(WidgetTester tester, bool Function() done) async {
  for (var i = 0; i < 100 && !done(); i++) {
    await tester.pump(const Duration(milliseconds: 10));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
  }
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {
    fakeRepo.settings = SettingsBox(themeMode: 0, fontSize: 16.0);
    fakeRepo.failUpdateSettings = false;
  });

  group('SettingsScreen - auto backup truthfulness (#1881)', () {
    testWidgets(
        'a metadata write failure after a successful export still reports '
        'success and does not abort sign-out', (tester) async {
      // Recording the backup metadata fails, but the file was already
      // written: the backup must still report success and must not abort
      // sign-out.
      fakeRepo.failAuxiliaryWrite = true;
      addTearDown(() => fakeRepo.failAuxiliaryWrite = false);
      final backup = _RecordingBackupService();
      final secureStorage = FakeSecureApiKeyService();
      await pumpWithSettings(
        tester,
        apiKey: 'sk-test',
        secureApiKeyService: secureStorage,
        backupService: backup,
      );

      await _signOutWithBackup(tester);

      expect(backup.exportAllDataCalled, isTrue);
      expect(find.text('Backup completed automatically'), findsOneWidget);
      expect(find.textContaining('Failed to export backup'), findsNothing);
      // The sign-out continued instead of being aborted by the false result.
      expect(backup.clearCalled, isTrue);
      expect(secureStorage.clearAllCalled, isTrue);
    });

    testWidgets('a real export failure surfaces its error message',
        (tester) async {
      final backup = _RecordingBackupService(exportFails: true);
      final secureStorage = FakeSecureApiKeyService();
      await pumpWithSettings(
        tester,
        apiKey: 'sk-test',
        secureApiKeyService: secureStorage,
        backupService: backup,
      );

      await _signOutWithBackup(tester);

      expect(backup.exportAllDataCalled, isTrue);
      expect(
        find.text('Failed to export backup: Backup destination unavailable'),
        findsOneWidget,
      );
      // A failed backup still aborts the clear-data sign-out.
      expect(backup.clearCalled, isFalse);
      expect(secureStorage.clearAllCalled, isFalse);
    });
  });

  group('SettingsScreen - export/share reporting (#2199)', () {
    testWidgets(
        'a share failure after a successful export is not reported as an '
        'export failure and surfaces the file path', (tester) async {
      final backup = _RecordingBackupService(shareFails: true);
      await pumpWithSettings(tester, backupService: backup);

      await _exportBackupExcludingSensitiveData(tester);
      await _pumpRealIo(tester, () => backup.sharedPath != null);

      expect(backup.exportAllDataCalled, isTrue);
      expect(backup.sharedPath, '/tmp/test_backup.skbak');
      expect(find.textContaining('Failed to export backup'), findsNothing);
      expect(
        find.text(
          'Backup saved, but it could not be shared. '
          'File: /tmp/test_backup.skbak',
        ),
        findsOneWidget,
      );
    });

    testWidgets('a real export failure still reports the export error',
        (tester) async {
      final backup = _RecordingBackupService(exportFails: true);
      await pumpWithSettings(tester, backupService: backup);

      await _exportBackupExcludingSensitiveData(tester);

      expect(backup.sharedPath, isNull);
      expect(
        find.text('Failed to export backup: Backup destination unavailable'),
        findsOneWidget,
      );
    });
  });
}
