import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show FlutterError;
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:studyking/core/utils/pdf_fonts.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(PdfFonts.resetCache);

  test('loads the bundled Unicode fallback fonts into a theme', () async {
    final theme = await PdfFonts.theme();
    expect(theme, isA<pw.ThemeData>());
    expect(theme.defaultTextStyle.fontFallback, isNotEmpty);
  });

  test('caches the loaded theme until the cache is reset', () async {
    final first = await PdfFonts.theme();
    final second = await PdfFonts.theme();
    expect(identical(first, second), isTrue);

    PdfFonts.resetCache();

    final third = await PdfFonts.theme();
    expect(identical(first, third), isFalse);
  });

  test(
    'retries after a failed font load instead of reusing the failed future',
    () async {
      // First asset read fails (as when a font is missing in a stripped build),
      // later reads succeed. A failed load must not be memoized: otherwise
      // every later PDF export in the process keeps failing with the stale
      // error even after the cause is gone.
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var assetReads = 0;
      messenger.setMockMessageHandler('flutter/assets', (message) async {
        assetReads++;
        if (assetReads == 1) return null;
        final key = utf8.decode(
          message!.buffer.asUint8List(
            message.offsetInBytes,
            message.lengthInBytes,
          ),
        );
        return ByteData.sublistView(await File(key).readAsBytes());
      });
      addTearDown(
        () => messenger.setMockMessageHandler('flutter/assets', null),
      );

      await expectLater(PdfFonts.theme(), throwsA(isA<FlutterError>()));

      final theme = await PdfFonts.theme();
      expect(theme, isA<pw.ThemeData>());
      expect(theme.defaultTextStyle.fontFallback, isNotEmpty);
      expect(assetReads, greaterThan(1));
    },
  );
}
