import 'dart:async';
import 'dart:io';
import 'dart:ui' show Size;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_to_image/flutter_to_image.dart';

final _exportDirectory = Platform.environment['STUDYKING_SCREENSHOT_OUTPUT'];

bool get exportingScreenshots => _exportDirectory != null;

/// Adds larger viewports to full-screen exports while keeping baseline sizes.
List<Size> screenshotScreenSizes(List<Size> baselineSizes) =>
    exportingScreenshots
    ? {
        ...baselineSizes,
        const Size(768, 1024),
        const Size(1440, 900),
        const Size(1920, 1080),
      }.toList()
    : baselineSizes;

/// Load the fonts supplied by the Flutter SDK used to launch this test.
Future<void> loadScreenshotFonts() async {
  if (!exportingScreenshots) return;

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
