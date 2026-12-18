import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:share_plus_platform_interface/share_plus_platform_interface.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/share_outcome.dart';
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'settings_screen_test_helpers.dart';

/// Backup fake whose share step never touches the platform share channel.
class _RecordingBackupService extends FakeDataBackupService {
  @override
  Future<Result<ShareOutcome>> shareBackupFileAndCleanup({
    required String filePath,
    required Future<ShareResult> Function() share,
  }) async {
    await share();
    return Result.success(ShareOutcome.shared);
  }
}

/// Opens the export flow for a full backup: tile, sensitive-data warning,
/// then the sensitive-data confirmation. Leaves the partial-backup warning
/// (or the encryption dialog when the snapshot is complete) on screen.
Future<void> _startFullExport(WidgetTester tester) async {
  await scrollToWidget(tester, find.widgetWithText(ListTile, 'Export Backup'));
  await tester.tap(find.widgetWithText(ListTile, 'Export Backup'));
  await tester.pumpAndSettle();
  await tester.tap(find.widgetWithText(FilledButton, 'Export Backup'));
  await tester.pumpAndSettle();
  await tester.tap(find.widgetWithText(FilledButton, 'Export Backup'));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {
    fakeRepo.settings = SettingsBox(themeMode: 0, fontSize: 16.0);
  });

  group('SettingsScreen - partial backup warning (#2210)', () {
    testWidgets('warns instead of silently exporting an incomplete snapshot',
        (tester) async {
      final backup = _RecordingBackupService()
        ..skippedBoxes = [HiveBoxNames.sessions];
      await pumpWithSettings(tester, backupService: backup);

      await _startFullExport(tester);

      expect(find.textContaining('could not be opened'), findsOneWidget);

      await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
      await tester.pumpAndSettle();

      expect(backup.exportAllDataCalled, isFalse,
          reason: 'cancelling the warning must not share a partial backup');
    });

    testWidgets('continues the export when the warning is accepted',
        (tester) async {
      final backup = _RecordingBackupService()
        ..skippedBoxes = [HiveBoxNames.sessions];
      await pumpWithSettings(tester, backupService: backup);

      await _startFullExport(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'Export Backup'));
      await tester.pumpAndSettle();

      // Encryption password dialog: empty password = no encryption.
      await tester.tap(find.widgetWithText(FilledButton, 'Export Backup'));
      await tester.pumpAndSettle();

      expect(backup.exportAllDataCalled, isTrue);
    });
  });
}
