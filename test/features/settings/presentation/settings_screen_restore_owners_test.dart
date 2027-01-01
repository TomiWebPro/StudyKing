import 'dart:io';

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/box_owner_registry.dart';
import 'package:studyking/features/settings/services/data_backup_service.dart';

import 'settings_screen_test_helpers.dart';

/// Backup fake that reports a successful restore without touching Hive.
class _SucceedingBackupService extends FakeDataBackupService {
  Map<String, List<Map<String, dynamic>>> restorePayload = {};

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
  }) async =>
      Result.success(
        RestoreOutcome(
          appliedBoxes: data.length,
          appliedRecords:
              data.values.fold(0, (total, records) => total + records.length),
          skippedRecords: 0,
        ),
      );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const pickerChannel = MethodChannel(
    'miguelruivo.flutter.plugins.filepicker',
    StandardMethodCodec(),
  );
  late Directory hiveDir;

  setUp(() async {
    BoxOwnerRegistry.reset();
    hiveDir = await Directory.systemTemp.createTemp('settings_restore_owners_');
    Hive.init(hiveDir.path);
    await Hive.openBox(HiveBoxNames.tasks);
  });

  tearDown(() async {
    BoxOwnerRegistry.reset();
    await Hive.close();
    await hiveDir.delete(recursive: true);
  });

  testWidgets(
      'a restore reloads the registered owner of every restored box (#557)',
      (tester) async {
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

    var tasksReloads = 0;
    var otherReloads = 0;
    final tasksOwner = Object();
    final otherOwner = Object();
    BoxOwnerRegistry.register(HiveBoxNames.tasks, tasksOwner, () async {
      tasksReloads++;
    });
    BoxOwnerRegistry.register('not_restored_box', otherOwner, () async {
      otherReloads++;
    });

    final backupService = _SucceedingBackupService()
      ..restorePayload = {
        HiveBoxNames.tasks: [
          {'id': 'task-1'},
        ],
      };

    // Master now aborts an import whose student-id read fails (#2390);
    //supply a ready identity so the restore reaches the owner reload.
    await pumpWithSettings(
      tester,
      backupService: backupService,
      studentIdService: ReadyStudentIdService(),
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

    // The owner of the restored box was reloaded exactly once; owners of
    // boxes that were not restored were left alone.
    expect(tasksReloads, 1);
    expect(otherReloads, 0);
    // The restore itself still reports success.
    expect(find.text('Data restored successfully'), findsOneWidget);
  });
}
