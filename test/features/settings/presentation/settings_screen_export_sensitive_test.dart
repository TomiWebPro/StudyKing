import 'dart:io';

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/share_outcome.dart';
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'package:studyking/features/settings/services/data_backup_service.dart';
import 'settings_screen_test_helpers.dart';

/// Backup fake that serves a profile PII record plus settings credentials and
/// study data, applies the exclusion the real service applies, and records
/// exactly what the screen asked for and what was exported.
class _RecordingBackupService extends FakeDataBackupService {
  bool? lastExcludeSensitive;
  Map<String, List<Map<String, dynamic>>>? exportedBoxData;

  @override
  Result<BackupSnapshot> collectAllBoxData({bool excludeSensitive = false}) {
    lastExcludeSensitive = excludeSensitive;
    final boxData = <String, List<Map<String, dynamic>>>{
      HiveBoxNames.settings: [
        {'_backupKey': 'fontSize', '_backupValue': 16.0},
        {'_backupKey': 'apiKey', '_backupValue': 'sk-secret'},
      ],
      HiveBoxNames.profile: [
        {'_backupKey': 'current_profile', '_backupValue': 'p1'},
      ],
      HiveBoxNames.sessions: [
        {'_backupKey': 1, '_backupValue': '{"id":"session-1"}'},
      ],
    };
    if (excludeSensitive) {
      DataBackupService.stripSensitiveSettings(boxData);
      boxData.remove(HiveBoxNames.profile);
    }
    return Result.success(
      BackupSnapshot(boxData: boxData, skippedBoxes: const []),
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
    exportedBoxData = boxData;
    final file = File('${Directory.systemTemp.path}/w2_2913_export_test.skbak')
      ..writeAsBytesSync(const [0]);
    addTearDown(() {
      if (file.existsSync()) file.deleteSync();
    });
    return Result.success(file.path);
  }

  @override
  Future<Result<ShareOutcome>> shareBackupFileAndCleanup({
    required String filePath,
    required Future<Result<ShareOutcome>> Function() share,
  }) async {
    return Result.success(ShareOutcome.shared);
  }
}

void main() {
  setUp(() {
    fakeRepo.settings = SettingsBox(themeMode: 0, fontSize: 16.0);
  });

  group('SettingsScreen - exclude sensitive data export (#2262)', () {
    testWidgets(
      'excluded export drops the profile PII box and settings credentials, '
      'keeps preferences and study data',
      (tester) async {
        final backup = _RecordingBackupService();
        await pumpWithSettings(tester, backupService: backup);

        await scrollToWidget(
          tester,
          find.widgetWithText(ListTile, 'Export Backup'),
        );
        await tester.tap(find.widgetWithText(ListTile, 'Export Backup'));
        await tester.pumpAndSettle();

        // Choose the safe export action (primary since #3434) of the first
        // dialog.
        await tester.tap(find.widgetWithText(FilledButton, 'Export Backup'));
        await tester.pumpAndSettle();

        // Summary + encryption dialog: export without a password.
        await tester.tap(find.widgetWithText(FilledButton, 'Export Backup'));
        await tester.pumpAndSettle();

        expect(
          backup.lastExcludeSensitive,
          isTrue,
          reason: 'the screen must ask the service to exclude sensitive data',
        );
        final exported = backup.exportedBoxData!;
        expect(
          exported.containsKey(HiveBoxNames.profile),
          isFalse,
          reason:
              'profile PII (name, student id, learning goal) must not be '
              'exported',
        );
        final settings = exported[HiveBoxNames.settings]!;
        expect(
          settings.any((record) => record['_backupKey'] == 'apiKey'),
          isFalse,
        );
        expect(
          settings.any((record) => record['_backupKey'] == 'fontSize'),
          isTrue,
          reason: 'restorable preferences must survive (#2077)',
        );
        expect(exported[HiveBoxNames.sessions], hasLength(1));
      },
    );
  });
}
