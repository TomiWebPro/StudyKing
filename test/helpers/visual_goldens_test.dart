import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'visual_goldens.dart';

void main() {
  testWidgets('a missing baseline fails in the widget test zone', (
    tester,
  ) async {
    await expectLater(
      expectVisualGolden(
        Uint8List(0),
        'test/goldens/visual_goldens_missing_baseline.png',
      ),
      throwsA(
        isA<TestFailure>().having(
          (failure) => failure.message,
          'message',
          contains('non-existent file'),
        ),
      ),
    );
  }, skip: autoUpdateGoldenFiles);
}
