import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/share_outcome.dart';
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'package:studyking/features/settings/services/data_backup_service.dart';
import 'settings_screen_test_helpers.dart';

/// Backup fake that records the box data handed to the exporter and never
/// touches the platform share channel.
class _RecordingBackupService extends FakeDataBackupService {
  Map<String, List<Map<String, dynamic>>>? lastBoxData;
  final List<bool> excludeSensitiveRequests = [];

  @override
  Result<BackupSnapshot> collectAllBoxData({bool excludeSensitive = false}) {
    excludeSensitiveRequests.add(excludeSensitive);
    final settings = <Map<String, dynamic>>[
      {'_backupKey': 'apiKey', 'value': 'sk-secret'},
      {'_backupKey': 'themeMode', 'value': 1},
    ];
    // Mirror DataBackupService: the safe export strips credential material
    // itself (#2077, #2262) - the screen only requests it.
    if (excludeSensitive) {
      settings.removeWhere((r) => r['_backupKey'] == 'apiKey');
    }
    return Result.success(
      BackupSnapshot(
        boxData: {
          HiveBoxNames.settings: settings,
          HiveBoxNames.subjects: [
            {'_backupKey': 'subject-1', 'name': 'Algebra'},
          ],
        },
        skippedBoxes: const [],
      ),
    );
  }

  @override
  Future<Result<String>> exportAllData({
    required Map<String, List<Map<String, dynamic>>> boxData,
    String? filename,
    BackupDirectory outputDir = BackupDirectory.temporary,
    bool compress = true,
    String? encryptionPassword,
  }) async {
    exportAllDataCalled = true;
    lastBoxData = boxData;
    return Result.success('/tmp/test_backup.skbak');
  }

  @override
  Future<Result<ShareOutcome>> shareBackupFileAndCleanup({
    required String filePath,
    required Future<Result<ShareOutcome>> Function() share,
  }) async {
    return Result.success(ShareOutcome.shared);
  }
}

Future<void> _openExportDialog(WidgetTester tester) async {
  await scrollToWidget(tester, find.widgetWithText(ListTile, 'Export Backup'));
  await tester.tap(find.widgetWithText(ListTile, 'Export Backup'));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {
    fakeRepo.settings = SettingsBox(themeMode: 0, fontSize: 16.0);
  });

  group('SettingsScreen - backup export sensitivity (#3434)', () {
    testWidgets('primary export action strips credentials from the payload', (
      tester,
    ) async {
      final backup = _RecordingBackupService();
      await pumpWithSettings(tester, backupService: backup);

      await _openExportDialog(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'Export Backup'));
      await tester.pumpAndSettle();

      // No second "contains sensitive data" confirmation on the safe path.
      expect(find.textContaining('contains sensitive data'), findsNothing);
      expect(
        find.textContaining('Sensitive data will be excluded'),
        findsOneWidget,
        reason: 'the password dialog must explain what was excluded',
      );

      await tester.tap(find.widgetWithText(FilledButton, 'Export Backup'));
      await tester.pumpAndSettle();

      expect(backup.exportAllDataCalled, isTrue);
      expect(
        backup.excludeSensitiveRequests,
        [true],
        reason: 'the primary action must request the service-side exclusion',
      );
      final settingsRecords = backup.lastBoxData![HiveBoxNames.settings]!;
      expect(
        settingsRecords.where((r) => r['_backupKey'] == 'apiKey'),
        isEmpty,
        reason: 'credential records must not reach the archive',
      );
      expect(
        settingsRecords.where((r) => r['_backupKey'] == 'themeMode'),
        hasLength(1),
        reason: 'non-sensitive preferences must survive the strip',
      );
      expect(backup.lastBoxData![HiveBoxNames.subjects], hasLength(1));
    });

    testWidgets(
      'include-sensitive path needs the explicit action and keeps the warning',
      (tester) async {
        final backup = _RecordingBackupService();
        await pumpWithSettings(tester, backupService: backup);

        await _openExportDialog(tester);
        expect(
          find.widgetWithText(TextButton, 'Include sensitive data'),
          findsOneWidget,
          reason: 'the risky path must be explicitly labelled',
        );

        await tester.tap(
          find.widgetWithText(TextButton, 'Include sensitive data'),
        );
        await tester.pumpAndSettle();

        // Second warning is kept for the opt-in path.
        expect(find.textContaining('contains sensitive data'), findsOneWidget);

        await tester.tap(find.widgetWithText(FilledButton, 'Export Backup'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Export Backup'));
        await tester.pumpAndSettle();

        expect(backup.exportAllDataCalled, isTrue);
        expect(
          backup.excludeSensitiveRequests,
          everyElement(isFalse),
          reason: 'the explicit opt-in must not request the safe export',
        );
        final settingsRecords = backup.lastBoxData![HiveBoxNames.settings]!;
        expect(
          settingsRecords.where((r) => r['_backupKey'] == 'apiKey'),
          hasLength(1),
          reason: 'the explicit opt-in keeps sensitive records',
        );
      },
    );
  });
}
