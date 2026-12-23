import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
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
