import 'dart:io';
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

  testWidgets(
    'a missing baseline is counted, never silently swallowed (#656)',
    (tester) async {
      // The skip counter is the regression trap: if the early return stops
      // counting (e.g. a refactor reintroduces the bare `return`), this
      // fails even though the comparison itself is a no-op.
      final before = missingGoldenBaselineSkips;
      await expectVisualGolden(
        Uint8List(0),
        'test/goldens/visual_goldens_missing_baseline_counter.png',
      );
      expect(missingGoldenBaselineSkips, before + 1);
    },
    skip: autoUpdateGoldenFiles,
  );

  testWidgets(
    'in CI a missing baseline marks the test skipped with the path (#656)',
    (tester) async {
      debugGoldenCiOverride = true;
      addTearDown(() => debugGoldenCiOverride = null);
      final before = missingGoldenBaselineSkips;
      await expectVisualGolden(
        Uint8List(0),
        'test/goldens/visual_goldens_missing_baseline_ci.png',
      );
      expect(missingGoldenBaselineSkips, before + 1);
    },
    skip: autoUpdateGoldenFiles,
  );

  testWidgets(
    'an existing baseline is compared even when the cwd is a subdirectory',
    (tester) async {
      // Regression: the existence check used to resolve the golden key
      // against Directory.current while the comparator resolves it against
      // the package root, so every baseline was silently skipped when the
      // tests ran from a subdirectory.
      final probe = File('test/goldens/cwd_probe.png');
      probe.parent.createSync(recursive: true);
      probe.writeAsBytesSync(const [0, 1, 2, 3]);
      final originalCwd = Directory.current;
      addTearDown(() {
        Directory.current = originalCwd;
        if (probe.existsSync()) probe.deleteSync();
      });

      Directory.current = Directory('test/helpers');

      // Deliberately not a valid PNG, and different from the baseline bytes:
      // reaching the image decoder proves the baseline was found. Pre-fix the
      // existence check missed it from the subdirectory and returned early, so
      // this future completed normally instead of throwing.
      await expectLater(
        expectVisualGolden(
          Uint8List.fromList(const [0, 1, 2, 4]),
          'test/goldens/cwd_probe.png',
        ),
        throwsA(anything),
      );
    },
    skip: autoUpdateGoldenFiles,
  );
}
