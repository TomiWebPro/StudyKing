import 'dart:io';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';

import 'visual_goldens.dart';

void main() {
  group('screenGoldenApp route shape', () {
    final screen = Scaffold(appBar: AppBar(title: const Text('Screen')));

    testWidgets('root mount has no back affordance', (tester) async {
      await tester.pumpWidget(
        screenGoldenApp(
          screen,
          locale: const Locale('en'),
          theme: ThemeMode.light,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(BackButton), findsNothing);
      expect(find.byType(CloseButton), findsNothing);
    });

    testWidgets('pushed mount captures the back affordance', (tester) async {
      await tester.pumpWidget(
        screenGoldenApp(
          screen,
          locale: const Locale('en'),
          theme: ThemeMode.light,
          pushed: true,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(BackButton), findsOneWidget);
      expect(find.byType(CloseButton), findsNothing);
    });

    testWidgets('pushed fullscreen dialog captures the close affordance', (
      tester,
    ) async {
      await tester.pumpWidget(
        screenGoldenApp(
          screen,
          locale: const Locale('en'),
          theme: ThemeMode.light,
          pushed: true,
          fullscreenDialog: true,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(CloseButton), findsOneWidget);
      expect(find.byType(BackButton), findsNothing);
    });
  });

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

  group('visualMatrix text-scale sweep', () {
    Widget probe(Locale locale, ThemeMode mode, double scale) => Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: 20 * scale,
        height: 20,
        child: const ColoredBox(color: Color(0xFF336699)),
      ),
    );

    testWidgets('asserts 1.0x but exports no _x1.0_ duplicate', (tester) async {
      final exported = <String>[];
      final renderedScales = <double>[];
      await runVisualMatrixCell(
        'probe',
        (locale, mode, scale) {
          renderedScales.add(scale);
          return probe(locale, mode, scale);
        },
        locale: const Locale('en'),
        size: phone,
        swept: true,
        scales: const [1, 1.5, 2],
        exportGolden: (png, path) async => exported.add(path),
      );

      // One baseline plus every non-1.0 scale, per theme mode.
      expect(exported, const [
        'test/goldens/screens/probe_en_390_light.png',
        'test/goldens/screens/probe_en_390x1.5_light.png',
        'test/goldens/screens/probe_en_390x2.0_light.png',
        'test/goldens/screens/probe_en_390_dark.png',
        'test/goldens/screens/probe_en_390x1.5_dark.png',
        'test/goldens/screens/probe_en_390x2.0_dark.png',
      ]);
      expect(exported.where((path) => path.contains('x1.0')), isEmpty);
      expect(exported.toSet(), hasLength(exported.length));
      // The 1.0x render still happens (baseline + equality re-render per mode),
      // so its orderedEquals assertion runs.
      expect(renderedScales.where((scale) => scale == 1), hasLength(4));
    });

    testWidgets('widget cells export under test/goldens/widgets', (
      tester,
    ) async {
      final exported = <String>[];
      await runVisualMatrixCell(
        'probe',
        probe,
        kind: GoldenKind.widget,
        locale: const Locale('en'),
        size: phone,
        swept: true,
        scales: const [1, 2],
        exportGolden: (png, path) async => exported.add(path),
      );

      expect(exported, const [
        'test/goldens/widgets/probe_en_390_light.png',
        'test/goldens/widgets/probe_en_390x2.0_light.png',
        'test/goldens/widgets/probe_en_390_dark.png',
        'test/goldens/widgets/probe_en_390x2.0_dark.png',
      ]);
    });

    testWidgets('non-swept sizes export only the baseline', (tester) async {
      final exported = <String>[];
      await runVisualMatrixCell(
        'probe',
        probe,
        locale: const Locale('en'),
        size: phone,
        swept: false,
        scales: const [1, 2],
        exportGolden: (png, path) async => exported.add(path),
      );

      expect(exported, const [
        'test/goldens/screens/probe_en_390_light.png',
        'test/goldens/screens/probe_en_390_dark.png',
      ]);
    });
  });
}
