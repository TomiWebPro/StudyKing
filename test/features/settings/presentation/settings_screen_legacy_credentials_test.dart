import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/features/settings/services/data_backup_service.dart';
import 'settings_screen_test_helpers.dart';

/// Restore fake that captures what the screen deserializes instead of writing
/// to Hive, so the test focuses on the legacy-credential handling (#1371).
class _CapturingBackupService extends FakeDataBackupService {
  _CapturingBackupService(
    this.legacyRecord, {
    this.preservesLocalCredentials = false,
  });

  final Map<String, dynamic> legacyRecord;
  final bool preservesLocalCredentials;
  Map<String, dynamic>? deserializedSettings;
  bool applyRestoreCalled = false;

  @override
  bool preservesLocalCredentialSettings() => preservesLocalCredentials;

  @override
  Future<Result<Map<String, List<Map<String, dynamic>>>>> restoreData(
    String filePath, {
    String? encryptionPassword,
  }) async =>
      Result.success({
        HiveBoxNames.settings: [legacyRecord],
      });

  @override
  Future<Result<RestoreOutcome>> applyRestore(
    Map<String, List<Map<String, dynamic>>> data, {
    required bool merge,
    required Object? Function(String, Map<String, dynamic>) deserialize,
    ({String previousId, String currentId})? studentIdRemap,
  }) async {
    applyRestoreCalled = true;
    for (final entry in data.entries) {
      for (final record in entry.value) {
        final value = deserialize(entry.key, record);
        if (entry.key == HiveBoxNames.settings) {
          deserializedSettings = value as Map<String, dynamic>;
        }
      }
    }
    return Result.success(const RestoreOutcome(
      appliedBoxes: 1,
      appliedRecords: 1,
      skippedRecords: 0,
    ));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const pickerChannel = MethodChannel(
    'miguelruivo.flutter.plugins.filepicker',
    StandardMethodCodec(),
  );
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('settings_legacy_restore_');
    Hive.init(tempDir.path);
    // The import flow only keeps boxes that are already open.
    await Hive.openBox<dynamic>(HiveBoxNames.settings);
  });

  tearDownAll(() async {
    await Hive.close();
    await Hive.deleteFromDisk();
    await tempDir.delete(recursive: true);
  });

  Map<String, dynamic> legacySettingsRecord() => {
        'apiKey': 'sk-legacy-primary',
        'backupApiKey': 'sk-legacy-backup',
        'apiBaseUrl': 'https://openrouter.ai/api/v1',
        'selectedModel': 'gpt-4o-mini',
        'themeMode': 0,
        'fontSize': 16.0,
        '_backupKey': 'settings',
      };

  Future<void> startImport(WidgetTester tester) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      pickerChannel,
      (call) => call.method == 'custom'
          ? Future.value([
              {'name': 'backup.skbak', 'path': '/tmp/backup.skbak', 'size': 1},
            ])
          : null,
    );
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(pickerChannel, null));

    await scrollToWidget(tester, find.widgetWithText(ListTile, 'Import Backup'));
    await tester.tap(find.widgetWithText(ListTile, 'Import Backup'));
    await tester.pumpAndSettle();

    // Selective restore dialog: keep every box selected.
    await tester.tap(find.widgetWithText(FilledButton, 'Import Backup'));
    await tester.pumpAndSettle();

    // Restore strategy dialog.
    await tester.tap(find.text('Overwrite all'));
    await tester.pumpAndSettle();
  }

  testWidgets(
      'restoring a legacy settings record keeps its API keys in secure storage',
      (tester) async {
    final secure = FakeSecureApiKeyService();
    final backup = _CapturingBackupService(legacySettingsRecord());
    await pumpWithSettings(
      tester,
      backupService: backup,
      secureApiKeyService: secure,
    );

    await startImport(tester);

    // The keys were moved into secure storage before the record was rewritten...
    expect(secure.savedApiKey, equals('sk-legacy-primary'));
    expect(secure.savedBackupApiKey, equals('sk-legacy-backup'));
    // ...and the restored settings record carries no plaintext key.
    final restored = backup.deserializedSettings;
    expect(restored, isNotNull);
    expect(restored!.containsKey('apiKey'), isFalse);
    expect(restored.containsKey('backupApiKey'), isFalse);
    expect(restored['selectedModel'], equals('gpt-4o-mini'));
  });

  testWidgets(
      'a legacy API key is not imported over the preserved local endpoint',
      (tester) async {
    final secure = FakeSecureApiKeyService();
    final backup = _CapturingBackupService(
      legacySettingsRecord(),
      preservesLocalCredentials: true,
    );
    await pumpWithSettings(
      tester,
      backupService: backup,
      secureApiKeyService: secure,
    );

    await startImport(tester);

    // The restore keeps the local endpoint, so the backup's key must not
    // replace the key that endpoint belongs to (#828).
    expect(secure.savedApiKey, isNull);
    expect(secure.savedBackupApiKey, isNull);
    expect(backup.applyRestoreCalled, isTrue);
  });

  testWidgets(
      'a secure-storage failure aborts the restore with an explicit error',
      (tester) async {
    final secure = FakeSecureApiKeyService()..failSaves = true;
    final backup = _CapturingBackupService(legacySettingsRecord());
    await pumpWithSettings(
      tester,
      backupService: backup,
      secureApiKeyService: secure,
    );

    await startImport(tester);

    expect(backup.applyRestoreCalled, isFalse,
        reason: 'the restore must not proceed when the keys cannot be kept');
    expect(find.textContaining('Import failed'), findsOneWidget);
  });
}
