import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/share_outcome.dart';
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'settings_screen_test_helpers.dart';

/// Backup fake whose share step never touches the platform share channel.
class _RecordingBackupService extends FakeDataBackupService {
  @override
  Future<Result<ShareOutcome>> shareBackupFileAndCleanup({
    required String filePath,
    required Future<Result<ShareOutcome>> Function() share,
  }) async {
    return Result.success(ShareOutcome.shared);
  }
}

/// Walks the export flow up to the encryption-password dialog.
///
/// The primary export action is the safe one (sensitive data excluded), so it
/// leads straight to the password dialog with no second confirmation.
Future<void> _openEncryptionDialog(WidgetTester tester) async {
  await scrollToWidget(tester, find.widgetWithText(ListTile, 'Export Backup'));
  await tester.tap(find.widgetWithText(ListTile, 'Export Backup'));
  await tester.pumpAndSettle();
  await tester.tap(find.widgetWithText(FilledButton, 'Export Backup'));
  await tester.pumpAndSettle();
}

Finder _dialogField(int index) => find
    .descendant(of: find.byType(AlertDialog), matching: find.byType(TextField))
    .at(index);

void main() {
  setUp(() {
    fakeRepo.settings = SettingsBox(themeMode: 0, fontSize: 16.0);
  });

  group('SettingsScreen - backup password validation (#1503)', () {
    testWidgets('rejects a too-short password with a hint', (tester) async {
      final backup = _RecordingBackupService();
      await pumpWithSettings(tester, backupService: backup);

      await _openEncryptionDialog(tester);

      await tester.enterText(_dialogField(0), 'short');
      await tester.tap(find.widgetWithText(FilledButton, 'Export Backup'));
      await tester.pumpAndSettle();

      expect(find.text('Use at least 8 characters'), findsOneWidget);
      expect(find.byType(AlertDialog), findsOneWidget,
          reason: 'the dialog must stay open on invalid input');
      expect(backup.exportAllDataCalled, isFalse);
    });

    testWidgets('blocks export when the confirmation does not match',
        (tester) async {
      final backup = _RecordingBackupService();
      await pumpWithSettings(tester, backupService: backup);

      await _openEncryptionDialog(tester);

      await tester.enterText(_dialogField(0), 'longenough');
      await tester.enterText(_dialogField(1), 'different');
      await tester.tap(find.widgetWithText(FilledButton, 'Export Backup'));
      await tester.pumpAndSettle();

      expect(find.text('Passwords do not match'), findsOneWidget);
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(backup.exportAllDataCalled, isFalse);
    });

    testWidgets('exports when password and confirmation match',
        (tester) async {
      final backup = _RecordingBackupService();
      await pumpWithSettings(tester, backupService: backup);

      await _openEncryptionDialog(tester);

      await tester.enterText(_dialogField(0), 'longenough');
      await tester.enterText(_dialogField(1), 'longenough');
      await tester.tap(find.widgetWithText(FilledButton, 'Export Backup'));
      await tester.pumpAndSettle();

      expect(backup.exportAllDataCalled, isTrue);
    });

    testWidgets('reveal toggle unmasks both password fields', (tester) async {
      await pumpWithSettings(tester, backupService: _RecordingBackupService());

      await _openEncryptionDialog(tester);

      TextField fieldAt(int index) => tester.widget<TextField>(_dialogField(index));
      expect(fieldAt(0).obscureText, isTrue);
      expect(fieldAt(1).obscureText, isTrue);

      await tester.tap(find.byTooltip('Show password'));
      await tester.pumpAndSettle();

      expect(fieldAt(0).obscureText, isFalse);
      expect(fieldAt(1).obscureText, isFalse);
    });

    testWidgets('empty password still exports without encryption',
        (tester) async {
      final backup = _RecordingBackupService();
      await pumpWithSettings(tester, backupService: backup);

      await _openEncryptionDialog(tester);

      await tester.tap(find.widgetWithText(FilledButton, 'Export Backup'));
      await tester.pumpAndSettle();

      expect(backup.exportAllDataCalled, isTrue);
    });
  });
}
