import 'dart:io';

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/errors/result.dart';

import 'settings_screen_test_helpers.dart';

/// Backup fake whose restore payload is set per test; never writes.
class _PayloadBackupService extends FakeDataBackupService {
  Map<String, List<Map<String, dynamic>>> restorePayload = {};

  @override
  Future<Result<Map<String, List<Map<String, dynamic>>>>> restoreData(
    String filePath, {
    String? encryptionPassword,
  }) async =>
      Result.success(restorePayload);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const pickerChannel = MethodChannel(
    'miguelruivo.flutter.plugins.filepicker',
    StandardMethodCodec(),
  );
  late Directory hiveDir;

  setUp(() async {
    hiveDir = await Directory.systemTemp.createTemp('settings_restore_');
    Hive.init(hiveDir.path);
    // The tasks box is open, the answers box is not.
    await Hive.openBox(HiveBoxNames.tasks);
  });

  tearDown(() async {
    await Hive.close();
    await hiveDir.delete(recursive: true);
  });

  Future<void> startImport(
    WidgetTester tester,
    _PayloadBackupService backupService,
  ) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      pickerChannel,
      (call) async => call.method == 'custom'
          ? [
              {'name': 'backup.skbak', 'path': '/tmp/backup.skbak', 'size': 1},
            ]
          : null,
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(pickerChannel, null),
    );

    await pumpWithSettings(tester, backupService: backupService);
    await scrollToWidget(
      tester,
      find.widgetWithText(ListTile, 'Import Backup'),
    );
    await tester.tap(find.widgetWithText(ListTile, 'Import Backup'));
    await tester.pumpAndSettle();
  }

  testWidgets(
      'sections that cannot be restored are listed as disabled rows (#593)',
      (tester) async {
    final backupService = _PayloadBackupService()
      ..restorePayload = {
        HiveBoxNames.tasks: [
          {'id': 'task-1'},
        ],
        HiveBoxNames.answers: [
          {'id': 'answer-1'},
        ],
      };

    await startImport(tester, backupService);

    expect(find.text('Select sections to restore'), findsOneWidget);

    final supported =
        tester.widget<CheckboxListTile>(find.widgetWithText(CheckboxListTile, 'Tasks'));
    expect(supported.onChanged, isNotNull);

    // The answers box is a backup box but is not open on this device: the
    // section stays visible but is reported as unavailable instead of being
    // silently dropped. (Legacy identity boxes are the exception: they are
    // never offered at all, #2358.)
    final unavailable = tester.widget<CheckboxListTile>(
      find.widgetWithText(CheckboxListTile, 'Answers'),
    );
    expect(unavailable.onChanged, isNull);
    expect(
      find.text('Unsupported or not available on this device'),
      findsOneWidget,
    );

    await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
    await tester.pumpAndSettle();
  });

  testWidgets(
      'an all-unavailable backup reports the sections instead of a generic '
      'invalid-file error (#593)', (tester) async {
    final backupService = _PayloadBackupService()
      ..restorePayload = {
        HiveBoxNames.answers: [
          {'id': 'answer-1'},
        ],
        'legacy_unknown_box': [
          {'id': 'legacy-1'},
        ],
      };

    await startImport(tester, backupService);

    expect(find.textContaining('Nothing can be restored'), findsOneWidget);
    expect(find.textContaining('Answers'), findsOneWidget);
    expect(find.textContaining('legacy_unknown_box'), findsOneWidget);
    expect(find.textContaining('Invalid backup file'), findsNothing);
    expect(find.text('Select sections to restore'), findsNothing);
  });
}
