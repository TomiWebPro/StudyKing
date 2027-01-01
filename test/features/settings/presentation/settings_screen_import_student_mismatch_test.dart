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

/// Restore fake that captures the records and the student-id remap the screen
/// hands to `applyRestore`, so the test can assert what the mismatch rewrite
/// did to a multi-student backup (#4024).
class _CapturingBackupService extends FakeDataBackupService {
  _CapturingBackupService(this.boxName, this.records);

  final String boxName;
  final List<Map<String, dynamic>> records;
  Map<String, List<Map<String, dynamic>>>? restoredData;
  ({String previousId, String currentId})? capturedRemap;

  @override
  Future<Result<Map<String, List<Map<String, dynamic>>>>> restoreData(
    String filePath, {
    String? encryptionPassword,
  }) async =>
      Result.success({boxName: records.map(Map<String, dynamic>.of).toList()});

  @override
  Future<Result<RestoreOutcome>> applyRestore(
    Map<String, List<Map<String, dynamic>>> data, {
    required bool merge,
    required Object? Function(String, Map<String, dynamic>) deserialize,
    ({String previousId, String currentId})? studentIdRemap,
  }) async {
    restoredData = data;
    capturedRemap = studentIdRemap;
    return Result.success(
      const RestoreOutcome(
        appliedBoxes: 1,
        appliedRecords: 1,
        skippedRecords: 0,
      ),
    );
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
    tempDir = await Directory.systemTemp.createTemp(
      'settings_import_mismatch_',
    );
    Hive.init(tempDir.path);
    // The import flow only keeps boxes that are already open.
    await Hive.openBox<dynamic>(HiveBoxNames.learningPreferences);
  });

  tearDownAll(() async {
    await Hive.close();
    await Hive.deleteFromDisk();
    await tempDir.delete(recursive: true);
  });

  setUp(() async {
    // #588: identities are persisted before they are exposed, so the box
    // must be open and the write awaited.
    if (!Hive.isBoxOpen(HiveBoxNames.studentId)) {
      await Hive.openBox<dynamic>(HiveBoxNames.studentId);
    }
    final result = await StudentIdService.shared.setStudentId('current-student');
    expect(result.isSuccess, isTrue);
  });

  Future<void> startImport(WidgetTester tester) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      pickerChannel,
      (call) => call.method == 'custom'
          ? Future.value([
              {'name': 'backup.skbak', 'path': '/tmp/backup.skbak', 'size': 1},
            ])
          : null,
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        pickerChannel,
        null,
      ),
    );

    await scrollToWidget(
      tester,
      find.widgetWithText(ListTile, 'Import Backup'),
    );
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
    'a two-student backup keeps the other student records intact when the '
    'backup owner is reconciled to the current id',
    (tester) async {
      final backup = _CapturingBackupService(HiveBoxNames.learningPreferences, [
        {
          '_backupKey': 'student-a',
          'studentId': 'student-a',
          'preferredStartHour': 8,
        },
        {
          '_backupKey': 'student-b',
          'studentId': 'student-b',
          'preferredStartHour': 9,
        },
      ]);
      await pumpWithSettings(tester, backupService: backup);

      await startImport(tester);

      // Student-id mismatch dialog: confirm reconciling the backup owner.
      await tester.tap(find.widgetWithText(FilledButton, 'Import Backup'));
      await tester.pumpAndSettle();

      expect(backup.capturedRemap, (
        previousId: 'student-a',
        currentId: 'current-student',
      ));
      final records = backup.restoredData![HiveBoxNames.learningPreferences]!;
      expect(
        records.firstWhere(
          (record) => record['_backupKey'] == 'student-a',
        )['studentId'],
        'current-student',
        reason: "the backup owner's records follow the current student",
      );
      expect(
        records.firstWhere(
          (record) => record['_backupKey'] == 'student-b',
        )['studentId'],
        'student-b',
        reason: 'records that belong to another student keep their identity',
      );
    },
  );

  testWidgets('a single-student backup is still reconciled to the current id', (
    tester,
  ) async {
    final backup = _CapturingBackupService(HiveBoxNames.learningPreferences, [
      {
        '_backupKey': 'student-a',
        'studentId': 'student-a',
        'preferredStartHour': 8,
      },
    ]);
    await pumpWithSettings(tester, backupService: backup);

    await startImport(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Import Backup'));
    await tester.pumpAndSettle();

    final records = backup.restoredData![HiveBoxNames.learningPreferences]!;
    expect(records.single['studentId'], 'current-student');
  });
}
