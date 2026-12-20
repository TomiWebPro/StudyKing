import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/settings/services/data_backup_service.dart';

import 'settings_screen_test_helpers.dart';

/// The post-reset restore entry (#3403) routes to Settings with an
/// argument; the screen must then offer the app's own backup generations
/// (#3772) and reuse the EXISTING import flow for anything else, not grow a
/// second importer.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const pickerChannel = MethodChannel(
    'miguelruivo.flutter.plugins.filepicker',
    StandardMethodCodec(),
  );

  Future<List<String>> pumpWithRecordingPicker(
    WidgetTester tester, {
    required bool openBackupImport,
    FakeDataBackupService? backupService,
  }) async {
    // A list (not a counter) so calls made after the helper returns, e.g.
    // from a dialog action tapped later in the test, are still recorded.
    final pickerCalls = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      pickerChannel,
      (call) async {
        pickerCalls.add(call.method);
        // Same as a user dismissing the picker: the import stops early.
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        pickerChannel,
        null,
      ),
    );
    await pumpWithSettings(
      tester,
      openBackupImport: openBackupImport,
      backupService: backupService,
    );
    await tester.pumpAndSettle();
    return pickerCalls;
  }

  LocalBackupFile localBackup(String name, DateTime modified) =>
      LocalBackupFile(path: '/docs/$name', name: name, modified: modified);

  testWidgets('lists the local generations without opening the picker', (
    tester,
  ) async {
    final backupService = FakeDataBackupService()
      ..localBackups = [
        localBackup('studyking_backup.skbak', DateTime(2026, 12, 20, 10)),
        localBackup('studyking_backup.1.skbak', DateTime(2026, 12, 19, 10)),
      ];
    final pickerCalls = await pumpWithRecordingPicker(
      tester,
      openBackupImport: true,
      backupService: backupService,
    );

    expect(pickerCalls, isEmpty);
    expect(find.text('studyking_backup.skbak · Latest'), findsOneWidget);
    expect(find.text('studyking_backup.1.skbak'), findsOneWidget);

    await tester.tap(find.text('studyking_backup.1.skbak'));
    await tester.pumpAndSettle();

    expect(backupService.restoredPaths, ['/docs/studyking_backup.1.skbak']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('empty state is explicit and Browse files opens the picker', (
    tester,
  ) async {
    final backupService = FakeDataBackupService();
    final pickerCalls = await pumpWithRecordingPicker(
      tester,
      openBackupImport: true,
      backupService: backupService,
    );

    expect(pickerCalls, isEmpty);
    expect(
      find.text('No automatic backups were found on this device.'),
      findsOneWidget,
    );

    await tester.tap(find.text('Browse files'));
    await tester.pumpAndSettle();

    expect(pickerCalls, hasLength(1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('without the route argument nothing opens', (tester) async {
    final pickerCalls = await pumpWithRecordingPicker(
      tester,
      openBackupImport: false,
    );

    expect(pickerCalls, isEmpty);
    expect(tester.takeException(), isNull);
  });
}
