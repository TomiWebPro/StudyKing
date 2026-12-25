import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'settings_screen_test_helpers.dart';

/// The post-reset restore entry (#3403) routes to Settings with an
/// argument; the screen must then start its EXISTING import flow once,
/// not grow a second importer.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const pickerChannel = MethodChannel(
    'miguelruivo.flutter.plugins.filepicker',
    StandardMethodCodec(),
  );

  Future<int> pumpWithRecordingPicker(
    WidgetTester tester, {
    required bool openBackupImport,
  }) async {
    var pickerCalls = 0;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      pickerChannel,
      (call) async {
        if (call.method == 'custom') pickerCalls++;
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
    await pumpWithSettings(tester, openBackupImport: openBackupImport);
    await tester.pump();
    return pickerCalls;
  }

  testWidgets('the route argument opens the import picker once', (
    tester,
  ) async {
    final pickerCalls = await pumpWithRecordingPicker(
      tester,
      openBackupImport: true,
    );

    expect(pickerCalls, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('without the route argument nothing opens', (tester) async {
    final pickerCalls = await pumpWithRecordingPicker(
      tester,
      openBackupImport: false,
    );

    expect(pickerCalls, 0);
    expect(tester.takeException(), isNull);
  });
}
