import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'visual_goldens.dart';

void main() {
  testWidgets('a missing baseline is skipped (untracked golden fixtures)', (
    tester,
  ) async {
    // Golden PNGs are not tracked in git (test/goldens/.gitignore);
    // clean checkouts have none, so comparison is skipped instead of
    // failing. Once generated locally via --update-goldens, mismatches
    // fail again.
    await expectVisualGolden(
      Uint8List(0),
      'test/goldens/visual_goldens_missing_baseline.png',
    );
  }, skip: autoUpdateGoldenFiles);
}
