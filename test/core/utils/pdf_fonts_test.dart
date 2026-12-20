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
}
