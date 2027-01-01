import 'dart:io';

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/student_id_service.dart';
import 'package:studyking/features/settings/services/data_backup_service.dart';

import 'settings_screen_test_helpers.dart';

/// Student id owner whose read fails, as it does when its Hive box cannot be
/// opened.
class _FailingStudentIdService extends StudentIdService {
  @override
  Result<String> getStudentId() =>
      Result.failure('student id box unavailable');
}

/// Backup fake that records whether the restore was actually applied.
class _RecordingBackupService extends FakeDataBackupService {
  Map<String, List<Map<String, dynamic>>> restorePayload = {};
  int applyRestoreCalls = 0;

  @override
  Future<Result<Map<String, List<Map<String, dynamic>>>>> restoreData(
    String filePath, {
    String? encryptionPassword,
  }) async =>
      Result.success(restorePayload);

  @override
  Future<Result<RestoreOutcome>> applyRestore(
    Map<String, List<Map<String, dynamic>>> data, {
    required bool merge,
    required Object? Function(String, Map<String, dynamic>) deserialize,
    ({String previousId, String currentId})? studentIdRemap,
  }) async {
    applyRestoreCalls++;
    return Result.success(
      const RestoreOutcome(
          appliedBoxes: 0, appliedRecords: 0, skippedRecords: 0),
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const pickerChannel = MethodChannel(
    'miguelruivo.flutter.plugins.filepicker',
    StandardMethodCodec(),
  );
  late Directory hiveDir;
  // Opened outside the widget-test fake-async zone: real Hive file I/O never
  // completes inside testWidgets' body without tester.runAsync.
  late Box tasksBox;

  setUp(() async {
    hiveDir = await Directory.systemTemp.createTemp('settings_restore_id_');
    Hive.init(hiveDir.path);
    tasksBox = await Hive.openBox(HiveBoxNames.tasks);
  });

  tearDown(() async {
    await Hive.close();
    await hiveDir.delete(recursive: true);
  });

  testWidgets(
      'a failed student id read aborts the restore instead of rewriting '
      'records to an empty id (#330)', (tester) async {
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

    final backupService = _RecordingBackupService()
      ..restorePayload = {
        HiveBoxNames.tasks: [
          {'id': 'task-1', 'studentId': 'previous-student'},
        ],
      };

    await pumpWithSettings(
      tester,
      backupService: backupService,
      studentIdService: _FailingStudentIdService(),
    );

    await scrollToWidget(
      tester,
      find.widgetWithText(ListTile, 'Import Backup'),
    );
    await tester.tap(find.widgetWithText(ListTile, 'Import Backup'));
    await tester.pumpAndSettle();

    // Selective restore dialog: the tasks section is offered.
    expect(find.text('Select sections to restore'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Import Backup'));
    await tester.pumpAndSettle();

    // Merge/overwrite confirmation.
    await tester.tap(find.widgetWithText(FilledButton, 'Overwrite all'));
    await tester.pumpAndSettle();

    // The id read fails: the import stops with the error, before any write.
    expect(find.textContaining('Import failed'), findsOneWidget);
    expect(find.textContaining('student id box unavailable'), findsOneWidget);
    expect(backupService.applyRestoreCalls, 0);
    expect(tasksBox.isEmpty, isTrue);
  });
}
