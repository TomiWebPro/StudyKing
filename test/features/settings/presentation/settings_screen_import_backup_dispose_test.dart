import 'dart:async';

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/errors/result.dart';
import 'settings_screen_test_helpers.dart';

/// Records restore attempts so the test can assert a disposed screen never
/// starts a restore after the picker completes.
class _RecordingBackupService extends FakeDataBackupService {
  int restoreCalls = 0;

  @override
  Future<Result<Map<String, List<Map<String, dynamic>>>>> restoreData(
    String filePath, {
    String? encryptionPassword,
  }) async {
    restoreCalls++;
    return Result.success({});
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const pickerChannel = MethodChannel(
    'miguelruivo.flutter.plugins.filepicker',
    StandardMethodCodec(),
  );

  testWidgets(
      'picker completing after the screen is disposed does not throw and '
      'does not start a restore (#2494)', (tester) async {
    final pickerCompleter = Completer<List<Map>?>();
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      pickerChannel,
      (call) => call.method == 'custom' ? pickerCompleter.future : null,
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(pickerChannel, null),
    );

    final backupService = _RecordingBackupService();
    await pumpWithSettings(tester, backupService: backupService);

    await scrollToWidget(
      tester,
      find.widgetWithText(ListTile, 'Import Backup'),
    );
    await tester.tap(find.widgetWithText(ListTile, 'Import Backup'));
    await tester.pump();

    // The user pops the settings screen while the picker dialog is open.
    await tester.pumpWidget(const SizedBox());
    expect(find.byType(ListTile), findsNothing);

    pickerCompleter.complete([
      {'name': 'backup.skbak', 'path': '/tmp/backup.skbak', 'size': 1},
    ]);
    await tester.pump();
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(backupService.restoreCalls, 0);
  });
}
