// ignore_for_file: discarded_futures, unawaited_futures
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart' show listEquals, visibleForTesting;
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_to_image/flutter_to_image.dart';

final _exportDirectory = Platform.environment['STUDYKING_SCREENSHOT_OUTPUT'];

bool get exportingScreenshots => _exportDirectory != null;

/// Golden comparisons skipped because the baseline PNG was absent (#656).
///
/// Golden fixtures are untracked (test/goldens/.gitignore), so a clean
/// checkout has nothing to compare against. The skip is never silent: in CI
/// the running test is marked skipped with the missing path, locally a
/// notice is printed. `visual_goldens_test.dart` asserts this counter so the
/// early return cannot regress into a silent pass.
int missingGoldenBaselineSkips = 0;

/// Test override for CI detection - `Platform.environment` is immutable, so
/// a unit test cannot set `CI=true` itself.
@visibleForTesting
bool? debugGoldenCiOverride;

bool get _isCi => debugGoldenCiOverride ?? Platform.environment['CI'] == 'true';

/// Current mainstream phone (iPhone 14/15 class), rendered at 3x.
const phone = Size(390, 844);

/// Narrow overflow floor: not a current phone, kept as a robustness stress cell.
const narrow = Size(320, 640);

/// Phone in landscape, rendered at 3x.
const landscape = Size(844, 390);

/// Tablet (iPad Pro 12.9 class), rendered at 2x.
const tablet = Size(1024, 1366);

/// Desktop / laptop, rendered at 2x.
const desktop = Size(1440, 900);
const visualLocales = [Locale('en'), Locale('es')];

/// Pinned wall time for golden fixtures so screens with clocks, dates, sun
/// position or "today" calculations render identically on every machine and
/// at every hour.
final DateTime goldenFixedNow = DateTime.utc(2027, 1, 1, 10, 30);
DateTime goldenClock() => goldenFixedNow;

/// Golden roots separating isolated widget fixtures from full user-facing
/// screens. Screens keep their theme/language/settings/flow subfolders.
const goldenWidgetsRoot = 'test/goldens/widgets';
const goldenScreensRoot = 'test/goldens/screens';
const goldenFlowsRoot = '$goldenScreensRoot/flows';

/// Whether a golden capture shows an isolated widget or a whole user-facing
/// screen/flow.
enum GoldenKind { widget, screen }

String goldenRootFor(GoldenKind kind) => switch (kind) {
  GoldenKind.widget => goldenWidgetsRoot,
  GoldenKind.screen => goldenScreensRoot,
};

String goldenPath(
  String name,
  Locale locale,
  Size size,
  ThemeMode theme, {
  required GoldenKind kind,
  TextDirection? textDirection,
}) => buildGoldenPath(
  name,
  locale,
  size,
  theme,
  textDirection: textDirection,
  directory: goldenRootFor(kind),
);

String goldenPathWithTextScale(
  String name,
  Locale locale,
  Size size,
  double textScale,
  ThemeMode theme, {
  required GoldenKind kind,
  TextDirection? textDirection,
}) => buildGoldenPathWithTextScale(
  name,
  locale,
  size,
  textScale,
  theme,
  textDirection: textDirection,
  directory: goldenRootFor(kind),
);

/// Pixel ratio used for golden captures at [size].
///
/// Phone-class viewports (short side <= 500dp, including landscape phones)
/// capture at 3x so a 390dp phone yields a 1170px-wide PNG. Tablets and
/// desktops capture at 2x (e.g. 2048x2732 and 2880x1800).
double goldenPixelRatioFor(Size size) =>
    (size.width < size.height ? size.width : size.height) <= 500 ? 3 : 2;

typedef GoldenTheme =
    ThemeData Function(ThemeMode mode, {bool largeTouchTargets});

ThemeData regularGoldenTheme(
  ThemeMode mode, {
  bool largeTouchTargets = false,
}) => mode == ThemeMode.dark
    ? AppTheme.darkTheme(largeTouchTargets: largeTouchTargets)
    : AppTheme.lightTheme(largeTouchTargets: largeTouchTargets);

/// The theme every golden builder uses. A test of another interface style may
/// replace it for its own run and must put it back.
GoldenTheme goldenTheme = regularGoldenTheme;

Widget visualApp(Widget child, Locale locale, ThemeMode mode, double scale) {
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    locale: locale,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    theme: goldenTheme(ThemeMode.light),
    darkTheme: goldenTheme(ThemeMode.dark),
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

/// The app-like [MaterialApp] used by screen golden builders.
///
/// [pushed] mounts [screen] as a pushed route, the shape production uses for
/// non-tab screens, so chrome derived from [ModalRoute.impliesAppBarDismissal]
/// (the `ScreenAppBar` leading back/close control, its hit target and the
/// title gutter) is part of the golden. The default mounts [screen] as the
/// root route, matching tab roots.
///
/// [themeData] overrides the theme derived from [theme] for variants such as
/// high contrast or large touch targets; [boldText] mirrors the accessibility
/// media query. [routes] and [initialRoute] allow a shallow extra route (for
/// example a settings page pushed over the screen).
Widget screenGoldenApp(
  Widget screen, {
  required Locale locale,
  required ThemeMode theme,
  double textScale = 1,
  bool pushed = false,
  bool fullscreenDialog = false,
  ThemeData? themeData,
  bool boldText = false,
  Map<String, WidgetBuilder> routes = const <String, WidgetBuilder>{},
  String? initialRoute,
}) {
  final resolvedTheme = themeData ?? goldenTheme(theme);
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    locale: locale,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    theme: resolvedTheme,
    darkTheme: resolvedTheme,
    themeMode: theme,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(textScaler: TextScaler.linear(textScale), boldText: boldText),
      child: child!,
    ),
    initialRoute: initialRoute ?? (pushed ? '/screen' : null),
    onGenerateRoute: pushed
        ? (settings) => MaterialPageRoute<void>(
            settings: settings,
            fullscreenDialog: fullscreenDialog && settings.name == '/screen',
            builder: (_) =>
                settings.name == '/screen' ? screen : const SizedBox.shrink(),
          )
        : null,
    routes: routes,
    home: pushed ? null : screen,
  );
}

/// Renders [sizes] x both theme modes, and additionally sweeps [scales] on
/// the sizes listed in [sweep] (the explicit opt-in list; every sweep entry
/// must be part of [sizes]). For `scale != 1` the render must differ from the
/// 1x render unless [assertTextScaleDiffers] is disabled for a textless widget.
void visualMatrix(
  String name,
  Widget Function(Locale, ThemeMode, double) build, {
  required GoldenKind kind,
  List<Size> sizes = const [
    phone,
    landscape,
    tablet,
    desktop,
    Size(1920, 1080),
  ],
  List<Size> sweep = const [phone, tablet, desktop],
  List<double> scales = const [1, 1.5, 2],
  bool assertTextScaleDiffers = true,
  bool checkPhoneAccessibility = false,
  AccessibilityGuideline contrastGuideline = textContrastGuideline,
}) {
  // A sweep entry that is not part of sizes would be silently dropped:
  // fail loudly instead of rendering nothing for it.
  assert(
    sweep.every(sizes.contains),
    'sweep $sweep must be a subset of sizes $sizes',
  );
  if (const {
    'app_shell',
    'dashboard_screen',
    'practice_screen',
    'mentor_screen',
    'lesson_list',
    'planner_screen',
    'tutor_screen',
  }.contains(name)) {
    _accessibilityMatrix(
      name,
      build,
      phone,
      scales: const [1, 2],
      contrastGuideline: contrastGuideline,
    );
    _accessibilityMatrix(
      name,
      build,
      desktop,
      modes: const [ThemeMode.light],
      contrastGuideline: contrastGuideline,
    );
    if (name == 'app_shell') {
      _accessibilityMatrix(
        name,
        build,
        desktop,
        scales: const [2],
        checkContrast: false,
      );
    }
  } else if (checkPhoneAccessibility) {
    _accessibilityMatrix(
      name,
      build,
      phone,
      contrastGuideline: contrastGuideline,
    );
  }
  for (final locale in visualLocales) {
    for (final size in sizes) {
      testWidgets('$name ${locale.languageCode} ${size.width}', (tester) async {
        await runVisualMatrixCell(
          name,
          build,
          kind: kind,
          locale: locale,
          size: size,
          swept: sweep.contains(size),
          scales: scales,
          assertTextScaleDiffers: assertTextScaleDiffers,
        );
      });
    }
  }
}

/// Renders and exports one [visualMatrix] cell.
///
/// The 1.0x text scale is the baseline: it is exported once through
/// [goldenPath] and only re-rendered to assert it stays byte-identical
/// ([orderedEquals]) - exporting it again under the `_x1.0_` sweep name would
/// write a duplicate PNG with zero extra coverage (see issue #271). Every
/// other scale is exported through [goldenPathWithTextScale].
///
/// [exportGolden] is injectable so the sweep's export set can be asserted
/// without writing golden files.
@visibleForTesting
Future<void> runVisualMatrixCell(
  String name,
  Widget Function(Locale, ThemeMode, double) build, {
  GoldenKind kind = GoldenKind.screen,
  required Locale locale,
  required Size size,
  required bool swept,
  required List<double> scales,
  bool assertTextScaleDiffers = true,
  Future<void> Function(Uint8List png, String path) exportGolden =
      expectVisualGolden,
}) async {
  for (final mode in [ThemeMode.light, ThemeMode.dark]) {
    final png = await renderWidgetToPng(
      build(locale, mode, 1),
      size: size,
      pixelRatio: goldenPixelRatioFor(size),
    );

    await exportGolden(png, goldenPath(name, locale, size, mode, kind: kind));
    if (!swept) continue;
    for (final scale in scales) {
      final scaled = await renderWidgetToPng(
        build(locale, mode, scale),
        size: size,
        pixelRatio: goldenPixelRatioFor(size),
      );

      if (scale == 1) {
        expect(scaled, orderedEquals(png));
        continue;
      }
      if (assertTextScaleDiffers) {
        // A build callback that ignores its scale argument produces
        // byte-identical "scaled" renders that still match their own
        // goldens - the sweep would pass while text scaling is broken.
        // Textless widgets may opt out explicitly.
        expect(
          listEquals(scaled, png),
          isFalse,
          reason:
              '$name ${locale.languageCode} ${size.width} '
              '${mode.name} ${scale}x must differ from the 1x render',
        );
      }
      await exportGolden(
        scaled,
        goldenPathWithTextScale(name, locale, size, scale, mode, kind: kind),
      );
    }
  }
}

/// Checks the texts in [labels] by the color they are painted with.
///
/// Flutter samples a node's whole box and takes its two commonest colors. In a
/// wide card with one short line these are the card and the page behind its
/// round corners, and in a box that is scrolled half out of view the text is
/// missing. For these labels the text color is compared with the nearest opaque
/// [Material] instead; every other node keeps the sampled check.
class PaintedTextContrastGuideline extends MinimumTextContrastGuideline {
  PaintedTextContrastGuideline(this.labels);

  final Set<String> labels;

  @override
  bool shouldSkipNode(SemanticsData data) =>
      super.shouldSkipNode(data) || labels.contains(data.label);

  @override
  Future<Evaluation> evaluate(WidgetTester tester) async {
    var result = await super.evaluate(tester);
    for (final label in labels) {
      for (final element in find.text(label).evaluate()) {
        final text = tester.widget<RichText>(
          find.descendant(
            of: find.byElementPredicate((e) => e == element),
            matching: find.byType(RichText),
            matchRoot: true,
          ),
        );
        Color? background;
        element.visitAncestorElements((ancestor) {
          final widget = ancestor.widget;
          if (widget is Material && widget.color?.a == 1) {
            background = widget.color;
          }
          return background == null;
        });
        final luminances = [
          text.text.style!.color!.computeLuminance(),
          background!.computeLuminance(),
        ]..sort();
        final ratio = (luminances.last + .05) / (luminances.first + .05);
        if (ratio < 4.5) {
          result += Evaluation.fail('$label has a contrast ratio of $ratio.');
        }
      }
    }
    return result;
  }
}

/// Runs the accessibility guidelines against the tree currently mounted in
/// [tester].
///
/// Shared by [visualMatrix] and the screen golden registry
/// (`runScreenGoldenRegistry`) so both enforce exactly the same guideline set
/// with the same semantics setup. Requires a pumped widget tree; `testWidgets`
/// enables semantics by default, so tap-target and label checks can run
/// without an explicit [WidgetTester.ensureSemantics] handle.
Future<void> expectAccessible(
  WidgetTester tester, {
  bool checkContrast = true,
  AccessibilityGuideline contrastGuideline = textContrastGuideline,
}) async {
  for (final guideline in <AccessibilityGuideline>[
    androidTapTargetGuideline,
    iOSTapTargetGuideline,
    labeledTapTargetGuideline,
    if (checkContrast) contrastGuideline,
  ]) {
    await expectLater(tester, meetsGuideline(guideline));
  }
}

/// The contrast guideline takes the most common dark and light pixels around a
/// text as its two colours. Headless rasterisers leave so many partly covered
/// pixels on small text that an edge blend can outnumber the real text colour,
/// failing text that passes comfortably. Painting larger makes the solid
/// colour dominate again. This applies to both Windows and the Linux CI
/// software rasteriser, so supersample on every platform.
const double contrastSupersampling = 3;

/// Lays [app] out at [size] but paints it [factor] times
/// larger. Font sizes, and so the guideline's thresholds, stay the same.
Future<void> pumpForContrast(
  WidgetTester tester,
  Widget app,
  Size size, {
  required double factor,
}) async {
  tester.view.physicalSize = size * factor;
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpWidget(
    FittedBox(
      alignment: Alignment.topLeft,
      child: SizedBox.fromSize(
        size: size,
        child: MediaQuery(
          data: MediaQueryData.fromView(tester.view).copyWith(size: size),
          child: app,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void _accessibilityMatrix(
  String name,
  Widget Function(Locale, ThemeMode, double) build,
  Size size, {
  List<ThemeMode> modes = const [ThemeMode.light, ThemeMode.dark],
  List<double> scales = const [1],
  bool checkContrast = true,
  AccessibilityGuideline contrastGuideline = textContrastGuideline,
}) {
  for (final locale in visualLocales) {
    for (final mode in modes) {
      for (final scale in scales) {
        testWidgets('accessibility $name ${locale.languageCode} ${size.width} '
            '${mode.name} ${scale}x', (tester) async {
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = size;
          addTearDown(tester.view.reset);
          await tester.pumpWidget(build(locale, mode, scale));
          await tester.pumpAndSettle();
          // Tap targets and labels are measured on the unscaled tree.
          await expectAccessible(tester, checkContrast: false);
          if (!checkContrast) return;
          if (contrastSupersampling > 1) {
            // Only for contrast: tap targets must be measured unscaled.
            await pumpForContrast(
              tester,
              build(locale, mode, scale),
              size,
              factor: contrastSupersampling,
            );
          }
          await expectLater(tester, meetsGuideline(contrastGuideline));
        });
      }
    }
  }
}

/// Capture a real screen after interactions, using the same output paths
/// and pixel ratio as visualMatrix.
///
/// Every [ThemeMode] x scale variant is rendered at both phone and desktop
/// width: [modes] and [scales] are honoured at every size instead of being
/// silently dropped at desktop. [desktopModes], when given, replaces
/// [modes] at desktop width. Every variant must differ from the 1x light
/// baseline, so a build callback that ignores its scale argument fails.
void interactiveGoldens(
  String name,
  Widget Function(Locale, ThemeMode, double) build,
  Future<void> Function(WidgetTester, Locale) interact, {
  required GoldenKind kind,
  List<ThemeMode> modes = const [ThemeMode.light],
  List<double> scales = const [1],
  List<ThemeMode>? desktopModes,
}) {
  for (final locale in visualLocales) {
    for (final size in [phone, desktop]) {
      testWidgets('$name ${locale.languageCode} ${size.width}', (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = size;
        addTearDown(tester.view.reset);
        final sizeModes = size == desktop ? desktopModes ?? modes : modes;
        final variants = <(ThemeMode, double)>{
          (ThemeMode.light, 1.0),
          for (final mode in sizeModes)
            for (final scale in scales) (mode, scale),
        };
        late final Uint8List baseline;
        for (final (mode, scale) in variants) {
          final key = GlobalKey();
          await tester.pumpWidget(
            RepaintBoundary(key: key, child: build(locale, mode, scale)),
          );
          await tester.pumpAndSettle();
          await interact(tester, locale);
          await tester.pumpAndSettle();
          expect(
            tester.takeException(),
            isNull,
            reason: '$name ${mode.name} ${scale}x',
          );

          final boundary = tester.renderObject<RenderRepaintBoundary>(
            find.byKey(key),
          );
          final png = (await tester.runAsync(() async {
            final image = await boundary.toImage(
              pixelRatio: goldenPixelRatioFor(size),
            );
            try {
              final data = await image.toByteData(
                format: ui.ImageByteFormat.png,
              );
              return data!.buffer.asUint8List();
            } finally {
              image.dispose();
            }
          }))!;
          final path = scale == 1
              ? goldenPath(name, locale, size, mode, kind: kind)
              : goldenPathWithTextScale(
                  name,
                  locale,
                  size,
                  scale,
                  mode,
                  kind: kind,
                );
          if (mode == ThemeMode.light && scale == 1) {
            baseline = png;
          } else {
            expect(
              listEquals(png, baseline),
              isFalse,
              reason: '$path must differ from the 1x light golden',
            );
          }
          await expectVisualGolden(png, path);
        }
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
    // The test engine otherwise draws extracted text and code as Ahem blocks.
    _loadFont(
      'monospace',
      fonts.resolve(
        '../../dart-sdk/bin/resources/devtools/assets/fonts/Roboto_Mono/',
      ),
      ['robotomono-regular.ttf'],
    ),
  ]);
}

Future<void> _loadFont(String family, Uri directory, List<String> names) async {
  final loader = FontLoader(family);
  // Newer Flutter SDKs ship the bundled fonts TitleCase
  // (Roboto-Regular.ttf) where older ones used lowercase
  // (roboto-regular.ttf); match filenames case-insensitively.
  final byLowerName = <String, File>{};
  final dir = Directory.fromUri(directory);
  if (dir.existsSync()) {
    for (final entity in dir.listSync()) {
      if (entity is File) {
        byLowerName[entity.uri.pathSegments.last.toLowerCase()] = entity;
      }
    }
  }
  for (final name in names) {
    final font =
        byLowerName[name.toLowerCase()] ??
        File.fromUri(directory.resolve(name));
    if (!font.existsSync()) {
      throw StateError(
        'Flutter screenshot font missing: ${font.path}. Run flutter precache.',
      );
    }
    loader.addFont(font.readAsBytes().then(ByteData.sublistView));
  }
  await loader.load();
}

/// Package root found by walking up from the current working directory.
/// Kept next to the comparator so the baseline existence check resolves
/// against the same root the comparator uses.
final _packageRoot = _findPackageRoot();
final _comparator = LocalFileComparator(
  _packageRoot.uri.resolve('.goldens_root_placeholder'),
);

Directory _findPackageRoot() {
  var directory = Directory.current;
  while (true) {
    if (File.fromUri(directory.uri.resolve('pubspec.yaml')).existsSync()) {
      return directory;
    }
    if (directory.path == directory.parent.path) {
      throw StateError('Run the golden tests from the StudyKing project.');
    }
    directory = directory.parent;
  }
}

/// Keep flow and accessibility assertions running on baseline-free checkouts.
///
/// Captures the [boundary] at [goldenPixelRatioFor] the boundary's logical
/// size and writes `test/goldens/screens/flows/<name>.png` through
/// [expectVisualGolden]. This gives phone baselines a 3x (1170x2532) PNG
/// instead of the 1x `matchesGoldenFile` capture.
Future<void> expectLocalViewport(GlobalKey boundary, String name) async {
  final path = '$goldenFlowsRoot/$name.png';
  final file = File.fromUri(_packageRoot.uri.resolve(path));
  if (!autoUpdateGoldenFiles && !exportingScreenshots && !file.existsSync()) {
    missingGoldenBaselineSkips++;
    // Only the pixel comparison is skipped. The widget test still runs.
    debugPrint(
      '[golden] No local $path, skipping pixel comparison. '
      'Run flutter test --update-goldens to generate it.',
    );
    return;
  }
  final png = (await TestWidgetsFlutterBinding.instance.runAsync<Uint8List>(
    () async {
      final object =
          boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await object.toImage(
        pixelRatio: goldenPixelRatioFor(object.size),
      );
      try {
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        return data!.buffer.asUint8List();
      } finally {
        image.dispose();
      }
    },
  ))!;
  if (autoUpdateGoldenFiles) {
    file.parent.createSync(recursive: true);
  }
  await expectVisualGolden(png, path);
}

/// Where a baseline path lands inside `STUDYKING_SCREENSHOT_OUTPUT`.
///
/// Keeps the `widgets/` and `screens/` roots and their suite subfolders
/// (`screens/themes/r99`, `screens/languages`, `screens/settings`,
/// `screens/flows`) so exported screenshots keep the same organisation as the
/// local baseline folders instead of colliding in a flat directory.
String _exportRelativePath(Uri path) {
  final raw = path.path;
  for (final (prefix, replacement) in const [
    ('test/goldens/', ''),
    ('goldens/', ''),
  ]) {
    if (raw.startsWith(prefix)) {
      return replacement + raw.substring(prefix.length);
    }
  }
  return path.pathSegments.last;
}

Future<void> expectVisualGolden(Uint8List png, String relativePath) async {
  final path = Uri.parse(relativePath);
  final output = _exportDirectory;
  if (output != null) {
    final file = File.fromUri(
      Directory(output).absolute.uri.resolve(_exportRelativePath(path)),
    );
    savePng(png, file.path);
    return;
  }

  final uri = _comparator.getTestUri(path, null);
  final target = File.fromUri(_packageRoot.uri.resolveUri(uri));
  if (autoUpdateGoldenFiles) {
    target.parent.createSync(recursive: true);
  }
  // getTestUri returns the key unchanged and LocalFileComparator resolves
  // it against its basedir (the package root), so the existence check must
  // resolve against that same root: a bare File.fromUri(uri) uses the cwd
  // and silently skips every golden when tests run from a subdirectory.
  if (!autoUpdateGoldenFiles && !target.existsSync()) {
    // Golden PNGs are untracked fixtures (see test/goldens/.gitignore),
    // regenerated locally via `flutter test --update-goldens`. A clean
    // checkout (e.g. CI) has none, so there is nothing to compare against -
    // but the skip must stay visible instead of passing silently (#656).
    missingGoldenBaselineSkips++;
    final reason =
        'No golden baseline at ${uri.path} - run '
        '`flutter test --update-goldens` to generate it.';
    if (_isCi) {
      // Shows up in the test summary as a skip with this reason.
      markTestSkipped(reason);
    } else {
      // ignore: avoid_print
      print('[golden] skipped: $reason');
    }
    return;
  }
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
