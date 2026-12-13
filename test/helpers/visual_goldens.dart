import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import 'package:flutter/material.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_to_image/flutter_to_image.dart';

final _exportDirectory = Platform.environment['STUDYKING_SCREENSHOT_OUTPUT'];

bool get exportingScreenshots => _exportDirectory != null;

const phone = Size(375, 800);
const landscape = Size(800, 375);
const desktop = Size(1200, 800);
const visualLocales = [Locale('en'), Locale('es')];

Widget visualApp(Widget child, Locale locale, ThemeMode mode, double scale) {
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    locale: locale,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    theme: AppTheme.lightTheme(),
    darkTheme: AppTheme.darkTheme(),
    themeMode: mode,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(textScaler: TextScaler.linear(scale)),
      child: child!,
    ),
    home: Scaffold(body: child),
  );
}

void visualMatrix(
  String name,
  Widget Function(Locale, ThemeMode, double) build, {
  List<Size> sizes = const [
    phone,
    Size(768, 1024),
    desktop,
    Size(1440, 900),
    Size(1920, 1080),
  ],
  List<Size> sweep = const [phone, desktop],
  List<double> scales = const [1, 1.5, 2],
}) {
  if (const {
    'dashboard_screen',
    'practice_screen',
    'mentor_screen',
    'lesson_list',
    'planner_screen',
    'tutor_screen',
  }.contains(name)) {
    for (final locale in visualLocales) {
      for (final size in [phone, desktop]) {
        testWidgets(
          'accessibility $name ${locale.languageCode} ${size.width}',
          (tester) async {
            tester.view.devicePixelRatio = 1;
            tester.view.physicalSize = size;
            addTearDown(tester.view.reset);
            // testWidgets enables semantics for the duration of this test.
            await tester.pumpWidget(build(locale, ThemeMode.light, 1));
            await tester.pumpAndSettle();
            await expectLater(
              tester,
              meetsGuideline(androidTapTargetGuideline),
            );
            await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
            await expectLater(
              tester,
              meetsGuideline(labeledTapTargetGuideline),
            );
            await expectLater(tester, meetsGuideline(textContrastGuideline));
          },
        );
      }
    }
  }
  for (final locale in visualLocales) {
    for (final size in sizes) {
      testWidgets('$name ${locale.languageCode} ${size.width}', (tester) async {
        for (final mode in [ThemeMode.light, ThemeMode.dark]) {
          final png = await renderWidgetToPng(
            build(locale, mode, 1),
            size: size,
            pixelRatio: 2,
          );

          await expectVisualGolden(
            png,
            buildGoldenPath(name, locale, size, mode),
          );
          if (!sweep.contains(size)) continue;
          for (final scale in scales) {
            final scaled = await renderWidgetToPng(
              build(locale, mode, scale),
              size: size,
              pixelRatio: 2,
            );

            if (scale == 1) expect(scaled, orderedEquals(png));
            await expectVisualGolden(
              scaled,
              buildGoldenPathWithTextScale(name, locale, size, scale, mode),
            );
          }
        }
      });
    }
  }
}

/// Capture a real screen after interactions, using the same output paths
/// and pixel ratio as visualMatrix.
void interactiveGoldens(
  String name,
  Widget Function(Locale) build,
  Future<void> Function(WidgetTester, Locale) interact,
) {
  for (final locale in visualLocales) {
    for (final size in [phone, desktop]) {
      testWidgets('$name ${locale.languageCode} ${size.width}', (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = size;
        addTearDown(tester.view.reset);
        final key = GlobalKey();
        await tester.pumpWidget(
          RepaintBoundary(key: key, child: build(locale)),
        );
        await tester.pumpAndSettle();
        await interact(tester, locale);
        await tester.pumpAndSettle();

        final boundary = tester.renderObject<RenderRepaintBoundary>(
          find.byKey(key),
        );
        final png = await tester.runAsync(() async {
          final image = await boundary.toImage(pixelRatio: 2);
          try {
            final data = await image.toByteData(format: ui.ImageByteFormat.png);
            return data!.buffer.asUint8List();
          } finally {
            image.dispose();
          }
        });
        await expectVisualGolden(
          png!,
          buildGoldenPath(name, locale, size, ThemeMode.light),
        );
      });
    }
  }
}

/// Load the fonts supplied by the Flutter SDK used to launch this test.
Future<void> loadScreenshotFonts() async {
  final tester = File(Platform.resolvedExecutable);
  final fonts = tester.parent.parent.parent.uri.resolve('material_fonts/');
  await Future.wait([
    _loadFont('Roboto', fonts, [
      'roboto-regular.ttf',
      'roboto-medium.ttf',
      'roboto-bold.ttf',
      'roboto-italic.ttf',
    ]),
    _loadFont('MaterialIcons', fonts, ['materialicons-regular.otf']),
  ]);
}

Future<void> _loadFont(String family, Uri directory, List<String> names) async {
  final loader = FontLoader(family);
  for (final name in names) {
    final font = File.fromUri(directory.resolve(name));
    if (!font.existsSync()) {
      throw StateError(
        'Flutter screenshot font missing: ${font.path}. Run flutter precache.',
      );
    }
    loader.addFont(font.readAsBytes().then(ByteData.sublistView));
  }
  await loader.load();
}

final _comparator = _createComparator();

LocalFileComparator _createComparator() {
  var directory = Directory.current;
  while (true) {
    if (File.fromUri(directory.uri.resolve('pubspec.yaml')).existsSync()) {
      return LocalFileComparator(
        directory.uri.resolve('.goldens_root_placeholder'),
      );
    }
    if (directory.path == directory.parent.path) {
      throw StateError('Run the golden tests from the StudyKing project.');
    }
    directory = directory.parent;
  }
}

Future<void> expectVisualGolden(Uint8List png, String relativePath) async {
  final path = Uri.parse(relativePath);
  final output = _exportDirectory;
  if (output != null) {
    final file = File.fromUri(
      Directory(output).absolute.uri.resolve(path.pathSegments.last),
    );
    savePng(png, file.path);
    return;
  }

  final uri = _comparator.getTestUri(path, null);
  // Decode PNGs on the real engine loop, then report failures in the test
  // zone. Some screen fixtures install a FlutterError handler for layout logs.
  AsyncError? failure;
  final matches = await TestWidgetsFlutterBinding.instance.runAsync<bool>(
    () async {
      try {
        if (autoUpdateGoldenFiles) {
          await _comparator.update(uri, png);
          return true;
        }
        return await _comparator.compare(png, uri);
      } catch (error, stackTrace) {
        failure = AsyncError(error, stackTrace);
        return false;
      }
    },
  );
  final error = failure;
  if (error != null) {
    Error.throwWithStackTrace(error.error, error.stackTrace);
  }
  expect(matches, isTrue, reason: relativePath);
}
