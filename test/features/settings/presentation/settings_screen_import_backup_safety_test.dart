import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/student_id_service.dart';
import 'package:studyking/features/settings/services/data_backup_service.dart';
import 'settings_screen_test_helpers.dart';

/// Backup service fake that records what the import flow restores, so a test
/// can assert an aborted flow never reaches [applyRestore].
class _RecordingImportBackupService extends FakeDataBackupService {
  _RecordingImportBackupService(this.data);

  final Map<String, List<Map<String, dynamic>>> data;
  int restoreCalls = 0;
  int applyRestoreCalls = 0;
  Map<String, List<Map<String, dynamic>>>? appliedData;
  ({String previousId, String currentId})? appliedRemap;

  @override
  Future<Result<Map<String, List<Map<String, dynamic>>>>> restoreData(
    String filePath, {
    String? encryptionPassword,
  }) async {
    restoreCalls++;
    return Result.success(data);
  }

  @override
  Future<Result<RestoreOutcome>> applyRestore(
    Map<String, List<Map<String, dynamic>>> data, {
    required bool merge,
    required Object? Function(String, Map<String, dynamic>) deserialize,
    ({String previousId, String currentId})? studentIdRemap,
  }) async {
    applyRestoreCalls++;
    appliedData = data;
    appliedRemap = studentIdRemap;
    return Result.success(
      const RestoreOutcome(
        appliedBoxes: 1,
        appliedRecords: 1,
        skippedRecords: 0,
      ),
    );
  }
}

class _FailingStudentIdService extends StudentIdService {
  @override
  Result<String> getStudentId() => Result.failure('student id unavailable');
}

class _EmptyStudentIdService extends StudentIdService {
  @override
  Result<String> getStudentId() => Result.success('');
}

const _pickerChannel = MethodChannel(
  'miguelruivo.flutter.plugins.filepicker',
  StandardMethodCodec(),
);

void _mockFilePicker(
  WidgetTester tester,
  Future<List<Map>?> Function() onPick,
) {
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    _pickerChannel,
    (call) => call.method == 'custom' ? onPick() : null,
  );
  addTearDown(
    () => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(_pickerChannel, null),
  );
}

Future<List<Map>?> _pickedBackup() async => [
      {'name': 'backup.skbak', 'path': '/tmp/backup.skbak', 'size': 1},
    ];

Directory? _hiveDirectory;

/// Opens real Hive boxes for the import flow (the screen checks
/// `Hive.isBoxOpen` before restoring a box). Boxes stay open for the rest of
/// the file; each call clears them so tests do not leak state.
Future<void> _openHiveBoxes(WidgetTester tester, List<String> names) async {
  await tester.runAsync(() async {
    _hiveDirectory ??=
        await Directory.systemTemp.createTemp('settings_import_safety_');
    Hive.init(_hiveDirectory!.path);
    for (final name in names) {
      final box =
          Hive.isBoxOpen(name) ? Hive.box(name) : await Hive.openBox(name);
      await box.clear();
    }
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
      'legacy identity boxes are deselected and never overwrite the device '
      'student id (#2358)', (tester) async {
    await _openHiveBoxes(
      tester,
      [HiveBoxNames.studentId, HiveBoxNames.sessions],
    );
    final identityBox = Hive.box(HiveBoxNames.studentId);
    await tester.runAsync(() => identityBox.put('id', 'device-student'));

    final backupService = _RecordingImportBackupService({
      HiveBoxNames.studentId: [
        {'_backupKey': 'id', '_backupValue': 'backup-student'},
      ],
      HiveBoxNames.sessions: [
        {'_backupKey': 's1', '_backupValue': 'restored'},
      ],
    });
    _mockFilePicker(tester, _pickedBackup);

    await pumpWithSettings(tester, backupService: backupService);
    await scrollToWidget(
      tester,
      find.widgetWithText(ListTile, 'Import Backup'),
    );
    await tester.tap(find.widgetWithText(ListTile, 'Import Backup'));
    await tester.pumpAndSettle();

    // The legacy box is listed but deselected by default, so the default
    // selection is restorable.
    final identityTile = tester.widget<CheckboxListTile>(
      find.ancestor(
        of: find.text('Student ID'),
        matching: find.byType(CheckboxListTile),
      ),
    );
    expect(identityTile.value, isFalse);

    await tester.tap(find.widgetWithText(FilledButton, 'Import Backup'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Overwrite all'));
    await tester.pumpAndSettle();

    expect(backupService.applyRestoreCalls, 1);
    expect(
      backupService.appliedData!.containsKey(HiveBoxNames.studentId),
      isFalse,
    );
    expect(identityBox.get('id'), 'device-student');
  });

  testWidgets(
      'a failed student-id read aborts the import before any rewrite (#2390)',
      (tester) async {
    await _openHiveBoxes(tester, [HiveBoxNames.sessions]);
    final backupService = _RecordingImportBackupService({
      HiveBoxNames.sessions: [
        {
          '_backupKey': 's1',
          '_backupValue': 'v1',
          'studentId': 'backup-student',
        },
      ],
    });
    _mockFilePicker(tester, _pickedBackup);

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
    await tester.tap(find.widgetWithText(FilledButton, 'Import Backup'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Overwrite all'));
    await tester.pumpAndSettle();

    expect(backupService.restoreCalls, 1);
    expect(backupService.applyRestoreCalls, 0,
        reason: 'no record studentId may be rewritten on a failed read');
    expect(find.text('Import failed: student id unavailable'), findsOneWidget);
  });

  testWidgets(
      'an empty current id skips the remap dialog and never rewrites to '
      '"" (#2390)', (tester) async {
    await _openHiveBoxes(tester, [HiveBoxNames.sessions]);
    final backupService = _RecordingImportBackupService({
      HiveBoxNames.sessions: [
        {
          '_backupKey': 's1',
          '_backupValue': 'v1',
          'studentId': 'backup-student',
        },
      ],
    });
    _mockFilePicker(tester, _pickedBackup);

    await pumpWithSettings(
      tester,
      backupService: backupService,
      studentIdService: _EmptyStudentIdService(),
    );
    await scrollToWidget(
      tester,
      find.widgetWithText(ListTile, 'Import Backup'),
    );
    await tester.tap(find.widgetWithText(ListTile, 'Import Backup'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Import Backup'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Overwrite all'));
    await tester.pumpAndSettle();

    // No mismatch dialog: the flow went straight to applyRestore.
    expect(backupService.applyRestoreCalls, 1);
    expect(backupService.appliedRemap, isNull,
        reason: 'the remap is only passed with a non-empty current id');
    expect(
      backupService.appliedData![HiveBoxNames.sessions]!.single['studentId'],
      'backup-student',
      reason: 'records are never relabelled to an empty id',
    );
  });

  testWidgets('two rapid taps start only one import flow (#2391)',
      (tester) async {
    final pickerCompleter = Completer<List<Map>?>();
    _mockFilePicker(tester, () => pickerCompleter.future);
    final backupService = _RecordingImportBackupService({});

    await pumpWithSettings(tester, backupService: backupService);
    final importTile = find.widgetWithText(ListTile, 'Import Backup');
    await scrollToWidget(tester, importTile);

    // Both taps land before the first one rebuilds the tile as disabled.
    await tester.tap(importTile);
    await tester.tap(importTile);
    await tester.pump();

    expect(tester.widget<ListTile>(importTile).onTap, isNull,
        reason: 'the import tile is disabled while an import runs');

    pickerCompleter.complete([
      {'name': 'backup.skbak', 'path': '/tmp/backup.skbak', 'size': 1},
    ]);
    await tester.pumpAndSettle();

    expect(backupService.restoreCalls, 1);
  });
}
