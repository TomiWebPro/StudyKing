import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/errors/data_failure.dart';
import 'package:studyking/core/data/extraction/pdf_extractor.dart';
import 'package:studyking/core/errors/result.dart';

/// Builds a minimal, valid (uncompressed) PDF document with the given page
/// texts. The structure is straightforward enough that the real parser can
/// resolve the page tree and extract text from the content streams.
Uint8List _buildPdf(List<String> pageTexts) {
  final fontNum = 3 + pageTexts.length * 2;
  final buffer = StringBuffer();
  buffer.writeln('%PDF-1.4');

  // 1: Catalog
  buffer.writeln('1 0 obj');
  buffer.writeln('<< /Type /Catalog /Pages 2 0 R >>');
  buffer.writeln('endobj');

  // 2: Pages
  final kids = <String>[];
  for (var i = 0; i < pageTexts.length; i++) {
    kids.add('${3 + i * 2} 0 R');
  }
  buffer.writeln('2 0 obj');
  buffer.writeln(
    '<< /Type /Pages /Kids [${kids.join(' ')}] /Count ${pageTexts.length} >>',
  );
  buffer.writeln('endobj');

  // Per-page: page object + content stream object.
  for (var i = 0; i < pageTexts.length; i++) {
    final pageNum = 3 + i * 2;
    final contentNum = 4 + i * 2;
    final content = 'BT /F1 12 Tf 72 720 Td (${pageTexts[i]}) Tj ET';
    buffer.writeln('$pageNum 0 obj');
    buffer.writeln(
      '<< /Type /Page /Parent 2 0 R /Contents $contentNum 0 R '
      '/Resources << /Font << /F1 $fontNum 0 R >> >> >>',
    );
    buffer.writeln('endobj');
    buffer.writeln('$contentNum 0 obj');
    buffer.writeln('<< /Length ${content.length} >>');
    buffer.writeln('stream');
    buffer.write(content);
    buffer.writeln();
    buffer.writeln('endstream');
    buffer.writeln('endobj');
  }

  // Shared font object.
  buffer.writeln('$fontNum 0 obj');
  buffer.writeln('<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>');
  buffer.writeln('endobj');

  buffer.writeln('trailer');
  buffer.writeln('<< /Root 1 0 R >>');
  buffer.writeln('startxref');
  buffer.writeln('0');
  buffer.writeln('%%EOF');

  return Uint8List.fromList(buffer.toString().codeUnits);
}

/// One-page PDF with two simple fonts: F1 maps code 65 to `A`, F2 maps it to
/// `Z`. Used to observe which font is active when a string is shown (#2582).
/// [moreContents] follow [content] as further streams of an indirect
/// `/Contents` array (#1970).
Uint8List _buildPdfWithFontStack(
  String content, {
  List<String> moreContents = const [],
}) {
  return _wrapPdf([
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
    '<< /Type /Page /Parent 2 0 R '
        '/Contents ${moreContents.isEmpty ? 4 : 7} 0 R '
        '/Resources << /Font << /F1 5 0 R /F2 6 0 R >> >> >>',
    _streamBody('', content.codeUnits),
    '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica '
        '/Encoding << /Type /Encoding /BaseEncoding /WinAnsiEncoding '
        '/Differences [65 /A] >> >>',
    '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica '
        '/Encoding << /Type /Encoding /BaseEncoding /WinAnsiEncoding '
        '/Differences [65 /Z] >> >>',
    if (moreContents.isNotEmpty)
      '[4 0 R ${[for (var i = 0; i < moreContents.length; i++) '${8 + i} 0 R'].join(' ')}]',
    for (final more in moreContents) _streamBody('', more.codeUnits),
  ]);
}

/// Wraps object bodies (index+1 is the object number) in a minimal PDF.
Uint8List _wrapPdf(List<String> bodies) {
  final buffer = StringBuffer('%PDF-1.4\n');
  for (var i = 0; i < bodies.length; i++) {
    buffer.writeln('${i + 1} 0 obj');
    buffer.writeln(bodies[i]);
    buffer.writeln('endobj');
  }
  buffer.writeln('trailer');
  buffer.writeln('<< /Root 1 0 R >>');
  buffer.writeln('startxref');
  buffer.writeln('0');
  buffer.writeln('%%EOF');
  return Uint8List.fromList(buffer.toString().codeUnits);
}

/// A stream object body with a direct (authoritative) `/Length`.
String _streamBody(String dictEntries, List<int> streamBytes) {
  final bytes = String.fromCharCodes(streamBytes);
  return '<< $dictEntries /Length ${streamBytes.length} >>\n'
      'stream\n$bytes\nendstream';
}

/// Minimal PDF with no classic trailer and no xref stream, so the catalog
/// must be recovered by scanning objects for `/Type /Catalog` (#2583).
/// When [decoyType] is given, an extra object declaring `/Type /<decoyType>`
/// with a dangling `/Pages` reference is emitted first: only an exact type
/// match skips it and finds the real catalog.
Uint8List _buildPdfWithoutTrailer({String? decoyType}) {
  final content = 'BT /F1 12 Tf (NoTrailerText) Tj ET';
  final offset = decoyType != null ? 1 : 0;
  final pagesNum = 2 + offset;
  final pageNum = 3 + offset;
  final contentNum = 4 + offset;
  final fontNum = 5 + offset;
  final bodies = <String>[
    if (decoyType != null) '<< /Type /$decoyType /Pages 99 0 R >>',
    '<< /Type /Catalog /Pages $pagesNum 0 R >>',
    '<< /Type /Pages /Kids [$pageNum 0 R] /Count 1 >>',
    '<< /Type /Page /Parent $pagesNum 0 R /Contents $contentNum 0 R '
        '/Resources << /Font << /F1 $fontNum 0 R >> >> >>',
    _streamBody('', content.codeUnits),
    '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
  ];
  final buffer = StringBuffer('%PDF-1.4\n');
  for (var i = 0; i < bodies.length; i++) {
    buffer.writeln('${i + 1} 0 obj');
    buffer.writeln(bodies[i]);
    buffer.writeln('endobj');
  }
  buffer.writeln('%%EOF');
  return Uint8List.fromList(buffer.toString().codeUnits);
}

/// One-page PDF whose page tree nests a `/Type /Pages` node: the leaf page
/// must be found by recursing instead of treating the intermediate node as a
/// page (#2583).
Uint8List _buildPdfWithNestedPageTree() {
  return _wrapPdf([
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
    '<< /Type /Pages /Parent 2 0 R /Kids [4 0 R] /Count 1 >>',
    '<< /Type /Page /Parent 3 0 R /Contents 5 0 R '
        '/Resources << /Font << /F1 6 0 R >> >> >>',
    _streamBody('', 'BT /F1 12 Tf (NestedPagesText) Tj ET'.codeUnits),
    '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
  ]);
}

String _ascii85Encode(List<int> bytes) {
  final buf = StringBuffer();
  for (var i = 0; i < bytes.length; i += 4) {
    final chunk = bytes.sublist(i, (i + 4).clamp(0, bytes.length));
    if (chunk.length == 4 && chunk.every((b) => b == 0)) {
      buf.write('z');
      continue;
    }
    var value = 0;
    for (var j = 0; j < 4; j++) {
      value = (value << 8) | (j < chunk.length ? chunk[j] : 0);
    }
    final chars = List<String>.filled(5, '');
    var v = value;
    for (var j = 4; j >= 0; j--) {
      chars[j] = String.fromCharCode((v % 85) + 33);
      v ~/= 85;
    }
    buf.write(
      chars.join().substring(0, chunk.length == 4 ? 5 : chunk.length + 1),
    );
  }
  return buf.toString();
}

List<int> _hexBytesOfHex(String hex) {
  final out = <int>[];
  for (var i = 0; i + 1 < hex.length; i += 2) {
    out.add(int.parse(hex.substring(i, i + 2), radix: 16));
  }
  return out;
}

Uint8List _buildPdfWithFormText({required bool selfReferencing}) {
  final formContent = selfReferencing
      ? '/Fm1 Do BT /F1 12 Tf (HelloForm) Tj ET'
      : 'BT /F1 12 Tf (HelloForm) Tj ET';
  return _wrapPdf([
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
    '<< /Type /Page /Parent 2 0 R /Contents 4 0 R '
        '/Resources << /XObject << /Fm1 5 0 R >> /Font << /F1 6 0 R >> >> >>',
    _streamBody('', '/Fm1 Do'.codeUnits),
    _streamBody(
      '/Type /XObject /Subtype /Form /BBox [0 0 200 20] '
      '/Resources << /Font << /F1 6 0 R >> >>',
      formContent.codeUnits,
    ),
    '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
  ]);
}

/// One-page PDF with visible text plus a single image XObject (`/img_1`)
/// reachable according to [resourcesMode]: inline on the page, inherited
/// from the `/Pages` node, or via indirect `/Resources` + `/XObject`.
/// The page paints the image via `/img_1 Do` unless [invokeImage] is
/// false (#1297: merely listing it in `/Resources` must not emit it).
Uint8List _buildPdfWithImage({
  required String resourcesMode,
  required List<int> imageStreamBytes,
  String imageDictExtra = '',
  String colorSpace = '/DeviceRGB',
  int width = 1,
  int height = 1,
  bool invokeImage = true,
}) {
  final pagesBody = resourcesMode == 'inherited'
      ? '<< /Type /Pages /Kids [3 0 R] /Count 1 '
            '/Resources << /XObject << /img_1 7 0 R >> >> >>'
      : '<< /Type /Pages /Kids [3 0 R] /Count 1 >>';
  final pageBody = switch (resourcesMode) {
    'indirect' =>
      '<< /Type /Page /Parent 2 0 R /Contents 4 0 R /Resources 8 0 R >>',
    'direct' =>
      '<< /Type /Page /Parent 2 0 R /Contents 4 0 R '
          '/Resources << /XObject << /img_1 7 0 R >> >> >>',
    _ => '<< /Type /Page /Parent 2 0 R /Contents 4 0 R >>',
  };
  final content = invokeImage
      ? 'BT /F1 12 Tf (HelloImageText) Tj ET /img_1 Do'
      : 'BT /F1 12 Tf (HelloImageText) Tj ET';
  return _wrapPdf([
    '<< /Type /Catalog /Pages 2 0 R >>',
    pagesBody,
    pageBody,
    _streamBody('', content.codeUnits),
    '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
    '<< >>',
    _streamBody(
      '/Type /XObject /Subtype /Image /Width $width /Height $height '
      '/ColorSpace $colorSpace /BitsPerComponent 8 $imageDictExtra',
      imageStreamBytes,
    ),
    resourcesMode == 'indirect' ? '<< /XObject 9 0 R >>' : '<< >>',
    resourcesMode == 'indirect' ? '<< /img_1 7 0 R >>' : '<< >>',
  ]);
}

/// Two-page PDF whose `/Pages` node carries one shared image resource
/// (`/img_1`, object 9) inherited by both pages (#1297). Page 1 always
/// paints it; page 2 paints it only when [secondPageInvokes] is true.
Uint8List _buildPdfSharedInheritedImage({required bool secondPageInvokes}) {
  final pageTwoContent = secondPageInvokes
      ? 'BT /F1 12 Tf (SharedPageTwo) Tj ET /img_1 Do'
      : 'BT /F1 12 Tf (SharedPageTwo) Tj ET';
  return _wrapPdf([
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R 4 0 R] /Count 2 '
        '/Resources << /XObject << /img_1 9 0 R >> >> >>',
    '<< /Type /Page /Parent 2 0 R /Contents 5 0 R >>',
    '<< /Type /Page /Parent 2 0 R /Contents 6 0 R >>',
    _streamBody('', 'BT /F1 12 Tf (SharedPageOne) Tj ET /img_1 Do'.codeUnits),
    _streamBody('', pageTwoContent.codeUnits),
    '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
    '<< >>',
    _streamBody(
      '/Type /XObject /Subtype /Image /Width 1 /Height 1 '
      '/ColorSpace /DeviceRGB /BitsPerComponent 8',
      const [9, 8, 7],
    ),
  ]);
}

/// Two-page PDF sharing a resource dictionary with two distinct images;
/// page 1 paints only `/img_1` (object 9), page 2 only `/img_2`
/// (object 10) (#1297).
Uint8List _buildPdfSharedDistinctImages() {
  return _wrapPdf([
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R 4 0 R] /Count 2 '
        '/Resources << /XObject << /img_1 9 0 R /img_2 10 0 R >> >> >>',
    '<< /Type /Page /Parent 2 0 R /Contents 5 0 R >>',
    '<< /Type /Page /Parent 2 0 R /Contents 6 0 R >>',
    _streamBody('', 'BT /F1 12 Tf (DistinctPageOne) Tj ET /img_1 Do'.codeUnits),
    _streamBody('', 'BT /F1 12 Tf (DistinctPageTwo) Tj ET /img_2 Do'.codeUnits),
    '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
    '<< >>',
    _streamBody(
      '/Type /XObject /Subtype /Image /Width 1 /Height 1 '
      '/ColorSpace /DeviceRGB /BitsPerComponent 8',
      const [1, 2, 3],
    ),
    _streamBody(
      '/Type /XObject /Subtype /Image /Width 1 /Height 1 '
      '/ColorSpace /DeviceRGB /BitsPerComponent 8',
      const [4, 5, 6],
    ),
  ]);
}

/// One-page PDF whose page paints a Form XObject (`/Fm1`, object 5) that
/// in turn paints an image (`/img_1`, object 6) from its own resources
/// (#1297: the invoked-name walk must follow forms).
Uint8List _buildPdfWithFormImage() {
  return _wrapPdf([
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
    '<< /Type /Page /Parent 2 0 R /Contents 4 0 R '
        '/Resources << /XObject << /Fm1 5 0 R >> /Font << /F1 8 0 R >> >> >>',
    _streamBody('', 'BT /F1 12 Tf (FormPageText) Tj ET /Fm1 Do'.codeUnits),
    _streamBody(
      '/Type /XObject /Subtype /Form /BBox [0 0 200 20] '
      '/Resources << /XObject << /img_1 6 0 R >> /Font << /F1 8 0 R >> >>',
      '/img_1 Do BT /F1 12 Tf (FormImageText) Tj ET'.codeUnits,
    ),
    _streamBody(
      '/Type /XObject /Subtype /Image /Width 1 /Height 1 '
      '/ColorSpace /DeviceRGB /BitsPerComponent 8',
      const [7, 7, 7],
    ),
    '<< >>',
    '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
  ]);
}

Uint8List _buildPdfWithFilteredContent({
  required String filterDict,
  required List<int> streamBytes,
}) {
  return _wrapPdf([
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
    '<< /Type /Page /Parent 2 0 R /Contents 4 0 R >>',
    _streamBody(filterDict, streamBytes),
  ]);
}

/// One-page PDF with a literal content stream and a `/F1` font resource.
Uint8List _buildPdfWithContent(String content, {String? fontBody}) {
  return _wrapPdf([
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
    '<< /Type /Page /Parent 2 0 R /Contents 4 0 R '
        '/Resources << /Font << /F1 5 0 R >> >> >>',
    _streamBody('', content.codeUnits),
    fontBody ?? '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
  ]);
}

/// One-page PDF whose single font carries [differencesArray] as its
/// `/Differences`, with [textBytes] shown as a literal string.
Uint8List _buildPdfWithDifferences(
  String differencesArray,
  List<int> textBytes,
) {
  return _buildPdfWithContent(
    'BT /F1 12 Tf (${String.fromCharCodes(textBytes)}) Tj ET',
    fontBody: '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica '
        '/Encoding << /Differences $differencesArray >> >>',
  );
}

void main() {
  group('PdfExtractionResult', () {
    test('stores all properties', () {
      const result = PdfExtractionResult(
        text: 'hello',
        pageCount: 3,
        extractionMethod: 'pdf_text_extracted',
      );
      expect(result.text, 'hello');
      expect(result.pageCount, 3);
      expect(result.extractionMethod, 'pdf_text_extracted');
    });

    test('pageCount can be null', () {
      const result = PdfExtractionResult(
        text: 'hello',
        extractionMethod: 'pdf_text_extracted',
      );
      expect(result.pageCount, isNull);
    });
  });

  group('PdfExtractor', () {
    late PdfExtractor extractor;

    setUp(() => extractor = PdfExtractor());

    group('extractFromBytes', () {
      test('returns empty_content for empty bytes', () async {
        final result = await extractor.extractFromBytes(Uint8List(0));
        expect(result.isSuccess, isTrue);
        expect(
          result.fold((d) => d.extractionMethod, (_) => ''),
          'empty_content',
        );
      });

      test('extracts text from a generated single-page PDF', () async {
        final bytes = _buildPdf(['Hello World from a proper parser']);
        final result = await extractor.extractFromBytes(bytes);

        expect(result.isSuccess, isTrue);
        final data = result.fold((d) => d, (_) => null);
        expect(data, isNotNull);
        expect(data!.text, contains('Hello World from a proper parser'));
        expect(data.extractionMethod, 'pdf_text_extracted');
        expect(data.pageCount, 1);
      });

      test('mixed PDF reports the image-only page without losing text (#359)', () async {
        final bytes = _wrapPdf([
          '<< /Type /Catalog /Pages 2 0 R >>',
          '<< /Type /Pages /Kids [3 0 R 5 0 R] /Count 2 >>',
          '<< /Type /Page /Parent 2 0 R /Contents 4 0 R >>',
          _streamBody('', 'BT /F1 12 Tf (Readable) Tj ET'.codeUnits),
          '<< /Type /Page /Parent 2 0 R /Contents 6 0 R '
              '/Resources << /XObject << /img 7 0 R >> >> >>',
          _streamBody('', 'q /img Do Q'.codeUnits),
          _streamBody('/Type /XObject /Subtype /Image /Width 1 /Height 1 '
              '/ColorSpace /DeviceRGB /BitsPerComponent 8', [1, 2, 3]),
        ]);
        final result = await extractor.extractFromBytes(bytes);
        expect(result.data!.text, contains('Readable'));
        expect(result.data!.pageCount, 2);
        expect(result.data!.pagesWithoutText, [2]);
      });

      test('Q restores the font a q block changed (#2582)', () async {
        // F2 is set inside q/Q: after Q the active font must be F1 again,
        // so code 65 decodes to A, not Z.
        final bytes = _buildPdfWithFontStack(
          'BT /F1 12 Tf 72 720 Td q /F2 12 Tf Q (A) Tj ET',
        );
        final result = await extractor.extractFromBytes(bytes);

        expect(result.isSuccess, isTrue);
        final data = result.fold((d) => d, (_) => null);
        expect(data, isNotNull);
        expect(data!.text.trim(), 'A');
      });

      test('font and saved state carry over between content streams (#1970)',
          () async {
        final result = await extractor.extractFromBytes(
          _buildPdfWithFontStack(
            // F2 is set and saved in the first stream; the second changes the
            // font and restores the saved one.
            'BT /F2 12 Tf 72 720 Td (A) Tj q',
            moreContents: const ['(A) Tj /F1 12 Tf (A) Tj', 'Q (A) Tj ET'],
          ),
        );

        expect(result.isSuccess, isTrue);
        expect(result.data!.text.trim(), 'ZZAZ');
      });

      test('nested q/Q restores the matching font depth (#2582)', () async {
        final bytes = _buildPdfWithFontStack(
          'BT /F1 12 Tf 72 720 Td q /F2 12 Tf q Q (A) Tj Q (A) Tj ET',
        );
        final result = await extractor.extractFromBytes(bytes);

        expect(result.isSuccess, isTrue);
        final data = result.fold((d) => d, (_) => null);
        expect(data, isNotNull);
        // First string still inside the outer q sees F2 (Z); after the
        // outer Q the original F1 (A) is back.
        expect(data!.text.replaceAll(RegExp(r'\s'), ''), 'ZA');
      });

      test('font operators inside literal strings do not change state (#2582)',
          () async {
        final bytes = _buildPdfWithFontStack(
          'BT /F1 12 Tf 72 720 Td (q Q /F2 12 Tf) Tj q /F2 12 Tf Q (A) Tj ET',
        );
        final result = await extractor.extractFromBytes(bytes);

        expect(result.isSuccess, isTrue);
        final data = result.fold((d) => d, (_) => null);
        expect(data, isNotNull);
        expect(data!.text, contains('q Q /F2 12 Tf'));
        expect(data.text.trim().endsWith('A'), isTrue);
      });

      test(
        'extracts text and tracks page metadata for multi-page PDF',
        () async {
          final bytes = _buildPdf([
            'Page one content here',
            'Page two content here',
            'Page three content here',
          ]);
          final result = await extractor.extractFromBytes(bytes);

          expect(result.isSuccess, isTrue);
          final data = result.fold((d) => d, (_) => null);
          expect(data, isNotNull);
          expect(data!.pageCount, 3);
          expect(data.pages, isNotNull);
          expect(data.pages!.length, 3);
          expect(data.pages![0].pageNumber, 1);
          expect(data.pages![0].text, contains('Page one'));
          expect(data.pages![1].pageNumber, 2);
          expect(data.pages![1].text, contains('Page two'));
          expect(data.pages![2].pageNumber, 3);
          expect(data.pages![2].text, contains('Page three'));
          expect(data.text, contains('Page one content here'));
          expect(data.text, contains('Page three content here'));
        },
      );

      test('decodes escaped characters in text strings', () async {
        final bytes = _buildPdf([r'Hello \(escaped\) and \n newline']);
        final result = await extractor.extractFromBytes(bytes);
        expect(result.isSuccess, isTrue);
        final data = result.fold((d) => d, (_) => null);
        expect(data!.text, contains('Hello (escaped) and'));
      });

      test('ignores backslash-LF continuation in literal strings', () async {
        // PDF 32000-1 §7.3.4.2: `\` + EOL inside `( ... )` is ignored.
        final bytes = _buildPdf(['Hello \\\nWorld']);
        final result = await extractor.extractFromBytes(bytes);
        expect(result.isSuccess, isTrue);
        final data = result.fold((d) => d, (_) => null);
        expect(data!.text, contains('Hello World'));
      });

      test('ignores backslash-CRLF continuation in literal strings', () async {
        final bytes = _buildPdf(['Hello \\\r\nWorld']);
        final result = await extractor.extractFromBytes(bytes);
        expect(result.isSuccess, isTrue);
        final data = result.fold((d) => d, (_) => null);
        expect(data!.text, contains('Hello World'));
      });

      test('line continuation inside a TJ array string', () async {
        const content = 'BT /F1 12 Tf [(Hello \\\nWorld)] TJ ET';
        final result = await extractor.extractFromBytes(
          _buildPdfWithFilteredContent(
            filterDict: '',
            streamBytes: content.codeUnits,
          ),
        );
        expect(result.isSuccess, isTrue);
        final data = result.fold((d) => d, (_) => null);
        expect(data!.text, contains('Hello World'));
      });

      test('extracts text from TJ arrays', () async {
        final pdf = _buildPdfWithTjArray('Hello', 'World');
        final result = await extractor.extractFromBytes(pdf);
        expect(result.isSuccess, isTrue);
        final data = result.fold((d) => d, (_) => null);
        expect(data!.text, contains('Hello'));
        expect(data.text, contains('World'));
      });

      test('reports noTextFound as failure for image-only PDF', () async {
        // Content stream with no text-showing operators -> scanned-like PDF.
        final bytes = _buildPdfWithoutText();
        final result = await extractor.extractFromBytes(bytes);
        expect(result.isFailure, isTrue);
        expect(result.failure?.code, DataFailureCode.noTextFound);
        expect(result.errorKind, ResultErrorKind.noTextFound);
      });

      test('reports unreadableFile for non-PDF bytes', () async {
        final bytes = Uint8List.fromList('just some plain text'.codeUnits);
        final result = await extractor.extractFromBytes(bytes);
        expect(result.isFailure, isTrue);
        expect(result.failure?.code, DataFailureCode.invalidDocument);
        expect(result.errorKind, ResultErrorKind.unreadableFile);
      });
    });

    group('malformed numeric arrays (#1769)', () {
      // A bare sign token consumed no characters in _parsePdfValue, so
      // the array loop re-parsed it forever. Extraction must terminate
      // (and still recover the page text) for each variant.
      for (final mediaBox in [
        '[ - 612 792 ]',
        '[ + 612 792 ]',
        '[ -612 792 ]',
      ]) {
        test('terminates for /MediaBox $mediaBox', () async {
          final result = await extractor.extractFromBytes(
            _buildPdfWithMediaBox(mediaBox),
          );

          expect(result.isSuccess, isTrue);
          final data = result.fold((d) => d, (_) => null);
          expect(data, isNotNull);
          expect(data!.text, contains('MediaBoxText'));
        });
      }
    });

    group('quote text-showing operators (#1295)', () {
      test("extracts literal text shown with the ' operator", () async {
        const content = "BT /F1 12 Tf (HelloSingleQuote) ' ET";
        final result = await extractor.extractFromBytes(
          _buildPdfWithFilteredContent(
            filterDict: '',
            streamBytes: content.codeUnits,
          ),
        );
        expect(result.isSuccess, isTrue);
        final data = result.fold((d) => d, (_) => null);
        expect(data!.text, contains('HelloSingleQuote'));
      });

      test("extracts hex text shown with the ' operator", () async {
        // <48656C6C6F486578> is "HelloHex".
        const content = "BT /F1 12 Tf <48656C6C6F486578> ' ET";
        final result = await extractor.extractFromBytes(
          _buildPdfWithFilteredContent(
            filterDict: '',
            streamBytes: content.codeUnits,
          ),
        );
        expect(result.isSuccess, isTrue);
        final data = result.fold((d) => d, (_) => null);
        expect(data!.text, contains('HelloHex'));
      });

      test('extracts literal text shown with the " operator', () async {
        // The aw/ac spacing operands before the string are ignored for
        // extraction; only the shown string matters.
        const content = 'BT /F1 12 Tf 3 5 (HelloDoubleQuote) " ET';
        final result = await extractor.extractFromBytes(
          _buildPdfWithFilteredContent(
            filterDict: '',
            streamBytes: content.codeUnits,
          ),
        );
        expect(result.isSuccess, isTrue);
        final data = result.fold((d) => d, (_) => null);
        expect(data!.text, contains('HelloDoubleQuote'));
      });

      test('extracts hex text shown with the " operator', () async {
        // <48656C6C6F486578> is "HelloHex".
        const content = 'BT /F1 12 Tf 3 5 <48656C6C6F486578> " ET';
        final result = await extractor.extractFromBytes(
          _buildPdfWithFilteredContent(
            filterDict: '',
            streamBytes: content.codeUnits,
          ),
        );
        expect(result.isSuccess, isTrue);
        final data = result.fold((d) => d, (_) => null);
        expect(data!.text, contains('HelloHex'));
      });

      test(
        'extracts Tj, single-quote and double-quote text together',
        () async {
          const content =
              'BT /F1 12 Tf (ViaTj) Tj (ViaSingle) \' 2 4 (ViaDouble) " ET';
          final result = await extractor.extractFromBytes(
            _buildPdfWithFilteredContent(
              filterDict: '',
              streamBytes: content.codeUnits,
            ),
          );
          expect(result.isSuccess, isTrue);
          final data = result.fold((d) => d, (_) => null);
          expect(data!.text, contains('ViaTj'));
          expect(data.text, contains('ViaSingle'));
          expect(data.text, contains('ViaDouble'));
        },
      );
    });

    group('Form XObject text (#693)', () {
      test('extracts text that lives only inside a Form XObject', () async {
        final result = await extractor.extractFromBytes(
          _buildPdfWithFormText(selfReferencing: false),
        );
        expect(result.isSuccess, isTrue);
        final data = result.fold((d) => d, (_) => null);
        expect(data!.text, contains('HelloForm'));
      });

      test(
        'self-referencing form terminates and still extracts text',
        () async {
          final result = await extractor.extractFromBytes(
            _buildPdfWithFormText(selfReferencing: true),
          );
          expect(result.isSuccess, isTrue);
          final data = result.fold((d) => d, (_) => null);
          expect(data!.text, contains('HelloForm'));
        },
      );
    });

    group('inherited/indirect resources (#694)', () {
      for (final mode in ['inherited', 'indirect', 'direct']) {
        test('yields the /img_1 image with $mode resources', () async {
          final result = await extractor.extractFromBytes(
            _buildPdfWithImage(
              resourcesMode: mode,
              imageStreamBytes: const [9, 8, 7],
            ),
          );
          expect(result.isSuccess, isTrue);
          final data = result.fold((d) => d, (_) => null);
          expect(data!.text, contains('HelloImageText'));
          expect(data.images, isNotNull);
          expect(data.images!.length, 1);
          expect(data.images!.single.name, 'img_1');
          expect(data.images!.single.bytes, [9, 8, 7]);
        });
      }

      test('PDF without images returns an empty image list', () async {
        final result = await extractor.extractFromBytes(
          _buildPdf(['Hello World from a proper parser']),
        );
        final data = result.fold((d) => d, (_) => null);
        expect(data!.images, isEmpty);
      });
    });

    group('inherited resources de-duplication (#1297)', () {
      test(
        'shared inherited image painted on both pages is emitted once',
        () async {
          final result = await extractor.extractFromBytes(
            _buildPdfSharedInheritedImage(secondPageInvokes: true),
          );
          expect(result.isSuccess, isTrue);
          final data = result.fold((d) => d, (_) => null);
          expect(data!.text, contains('SharedPageOne'));
          expect(data.text, contains('SharedPageTwo'));
          expect(data.images, hasLength(1));
          expect(data.images!.single.name, 'img_1');
          expect(data.images!.single.pageNumber, 1);
          expect(data.images!.single.bytes, [9, 8, 7]);
        },
      );

      test(
        'shared inherited image painted only on page 1 is emitted on page 1',
        () async {
          final result = await extractor.extractFromBytes(
            _buildPdfSharedInheritedImage(secondPageInvokes: false),
          );
          expect(result.isSuccess, isTrue);
          final data = result.fold((d) => d, (_) => null);
          expect(data!.images, hasLength(1));
          expect(data.images!.single.pageNumber, 1);
          expect(data.images!.single.bytes, [9, 8, 7]);
        },
      );

      test(
        'image listed in resources but never invoked is not emitted',
        () async {
          final result = await extractor.extractFromBytes(
            _buildPdfWithImage(
              resourcesMode: 'direct',
              imageStreamBytes: const [9, 8, 7],
              invokeImage: false,
            ),
          );
          expect(result.isSuccess, isTrue);
          final data = result.fold((d) => d, (_) => null);
          expect(data!.text, contains('HelloImageText'));
          expect(data.images, isEmpty);
        },
      );

      test('image painted inside a form is emitted for that page', () async {
        final result = await extractor.extractFromBytes(
          _buildPdfWithFormImage(),
        );
        expect(result.isSuccess, isTrue);
        final data = result.fold((d) => d, (_) => null);
        expect(data!.text, contains('FormImageText'));
        expect(data.images, hasLength(1));
        expect(data.images!.single.name, 'img_1');
        expect(data.images!.single.pageNumber, 1);
        expect(data.images!.single.bytes, [7, 7, 7]);
      });

      test('distinct shared images keep their painting page', () async {
        final result = await extractor.extractFromBytes(
          _buildPdfSharedDistinctImages(),
        );
        expect(result.isSuccess, isTrue);
        final data = result.fold((d) => d, (_) => null);
        expect(data!.images, hasLength(2));
        expect(data.images![0].name, 'img_1');
        expect(data.images![0].pageNumber, 1);
        expect(data.images![0].bytes, [1, 2, 3]);
        expect(data.images![1].name, 'img_2');
        expect(data.images![1].pageNumber, 2);
        expect(data.images![1].bytes, [4, 5, 6]);
      });
    });

    group('ordered filter chains (#695)', () {
      test('ASCII85-then-Flate content stream yields its text', () async {
        const content = 'BT /F1 12 Tf (Hello85Flate) Tj ET';
        final compressed = const ZLibEncoder().encode(content.codeUnits);
        final encoded = _ascii85Encode(compressed).codeUnits;
        final result = await extractor.extractFromBytes(
          _buildPdfWithFilteredContent(
            filterDict: '/Filter [/ASCII85Decode /FlateDecode]',
            streamBytes: encoded,
          ),
        );
        expect(result.isSuccess, isTrue);
        final data = result.fold((d) => d, (_) => null);
        expect(data!.text, contains('Hello85Flate'));
      });

      test('ASCIIHex content stream yields its text', () async {
        const content = 'BT /F1 12 Tf (HelloHex) Tj ET';
        final hexBody = content.codeUnits
            .map((b) => b.toRadixString(16).padLeft(2, '0').toUpperCase())
            .join();
        final hex = '$hexBody>';
        final result = await extractor.extractFromBytes(
          _buildPdfWithFilteredContent(
            filterDict: '/Filter /ASCIIHexDecode',
            streamBytes: hex.codeUnits,
          ),
        );
        final data = result.fold((d) => d, (_) => null);
        expect(data!.text, contains('HelloHex'));
      });

      test('RunLength content stream yields its text', () async {
        const content = 'BT /F1 12 Tf (HelloRL) Tj ET';
        final encoded = <int>[content.length - 1, ...content.codeUnits, 128];
        final result = await extractor.extractFromBytes(
          _buildPdfWithFilteredContent(
            filterDict: '/Filter /RunLengthDecode',
            streamBytes: encoded,
          ),
        );
        final data = result.fold((d) => d, (_) => null);
        expect(data!.text, contains('HelloRL'));
      });

      test('LZW content stream yields its text', () async {
        // Golden vector produced by pypdf's LzwCodec for the payload
        // 'BT /F1 12 Tf (HelloLzw) Tj ET' (independent of this decoder).
        final encoded = _hexBytesOfHex(
          '80108a820179186220188c84054330805048329b0d86f261e8ee29859a840452a404',
        );
        final result = await extractor.extractFromBytes(
          _buildPdfWithFilteredContent(
            filterDict: '/Filter /LZWDecode',
            streamBytes: encoded,
          ),
        );
        final data = result.fold((d) => d, (_) => null);
        expect(data!.text, contains('HelloLzw'));
      });

      test('unsupported filter produces no garbage text', () async {
        const content = 'BT /F1 12 Tf (GarbageText) Tj ET';
        final result = await extractor.extractFromBytes(
          _buildPdfWithFilteredContent(
            filterDict: '/Filter /JBIG2Decode',
            streamBytes: content.codeUnits,
          ),
        );
        expect(result.isFailure, isTrue);
        expect(result.failure?.code, DataFailureCode.noTextFound);
        expect(result.errorKind, ResultErrorKind.noTextFound);
      });

      test('image with a filter array is decoded, never raw bytes', () async {
        final compressed = const ZLibEncoder().encode(const [10, 20, 30, 40]);
        final result = await extractor.extractFromBytes(
          _buildPdfWithImage(
            resourcesMode: 'direct',
            imageStreamBytes: _ascii85Encode(compressed).codeUnits,
            imageDictExtra: '/Filter [/ASCII85Decode /FlateDecode]',
            width: 2,
            height: 2,
          ),
        );
        final data = result.fold((d) => d, (_) => null);
        expect(data!.images, hasLength(1));
        expect(data.images!.single.bytes, [10, 20, 30, 40]);
        expect(data.images!.single.filter, 'ASCII85Decode,FlateDecode');
      });

      test(
        'image with an unsupported filter is skipped, not returned',
        () async {
          final result = await extractor.extractFromBytes(
            _buildPdfWithImage(
              resourcesMode: 'direct',
              imageStreamBytes: 'raw!'.codeUnits,
              imageDictExtra: '/Filter /JBIG2Decode',
            ),
          );
          expect(result.isSuccess, isTrue);
          final data = result.fold((d) => d, (_) => null);
          expect(data!.text, contains('HelloImageText'));
          expect(data.images, isEmpty);
        },
      );

      test('Flate image honours DecodeParms PNG predictor', () async {
        // Row 1: filter None, pixels [10, 20].
        // Row 2: filter Up, deltas [1, 1] -> pixels [11, 21].
        final encoded = const ZLibEncoder().encode(const [0, 10, 20, 2, 1, 1]);
        final result = await extractor.extractFromBytes(
          _buildPdfWithImage(
            resourcesMode: 'direct',
            imageStreamBytes: encoded,
            imageDictExtra:
                '/Filter /FlateDecode '
                '/DecodeParms << /Predictor 12 /Columns 2 /Colors 1 '
                '/BitsPerComponent 8 >>',
            width: 2,
            height: 2,
          ),
        );
        final data = result.fold((d) => d, (_) => null);
        expect(data!.images, hasLength(1));
        expect(data.images!.single.bytes, [10, 20, 11, 21]);
      });

      test(
        'enormous PNG predictor /Columns is rejected without a large allocation',
        () async {
          // Tiny Flate payload declaring a ~1e9-column row (#1296): the
          // row buffer must never be sized from this value. The image is
          // skipped and the page text still extracts (no OOM/hang).
          final encoded = const ZLibEncoder().encode(const [0, 10, 20]);
          final result = await extractor.extractFromBytes(
            _buildPdfWithImage(
              resourcesMode: 'direct',
              imageStreamBytes: encoded,
              imageDictExtra:
                  '/Filter /FlateDecode '
                  '/DecodeParms << /Predictor 12 /Columns 1000000000 '
                  '/Colors 1 /BitsPerComponent 8 >>',
              width: 2,
              height: 2,
            ),
          );
          expect(result.isSuccess, isTrue);
          final data = result.fold((d) => d, (_) => null);
          expect(data!.text, contains('HelloImageText'));
          expect(data.images, isEmpty);
        },
      );

      test('PNG predictor row longer than the payload is rejected', () async {
        // 1_000_000 columns is under the absolute cap but still far
        // longer than the 3-byte decompressed payload (#1296).
        final encoded = const ZLibEncoder().encode(const [0, 10, 20]);
        final result = await extractor.extractFromBytes(
          _buildPdfWithImage(
            resourcesMode: 'direct',
            imageStreamBytes: encoded,
            imageDictExtra:
                '/Filter /FlateDecode '
                '/DecodeParms << /Predictor 12 /Columns 1000000 '
                '/Colors 1 /BitsPerComponent 8 >>',
            width: 2,
            height: 2,
          ),
        );
        expect(result.isSuccess, isTrue);
        final data = result.fold((d) => d, (_) => null);
        expect(data!.text, contains('HelloImageText'));
        expect(data.images, isEmpty);
      });

      test('TIFF predictor row longer than the payload is rejected', () async {
        // 1_000_000 columns is under the absolute cap but still far
        // longer than the 3-byte decompressed payload (#1296).
        final encoded = const ZLibEncoder().encode(const [0, 10, 20]);
        final result = await extractor.extractFromBytes(
          _buildPdfWithImage(
            resourcesMode: 'direct',
            imageStreamBytes: encoded,
            imageDictExtra:
                '/Filter /FlateDecode '
                '/DecodeParms << /Predictor 2 /Columns 1000000 '
                '/Colors 1 /BitsPerComponent 8 >>',
            width: 2,
            height: 2,
          ),
        );
        expect(result.isSuccess, isTrue);
        final data = result.fold((d) => d, (_) => null);
        expect(data!.text, contains('HelloImageText'));
        expect(data.images, isEmpty);
      });

      test(
        'PNG predictor resolves ICCBased array /ColorSpace to 3 components',
        () async {
          // 2x2 RGB image, /Colors absent: the component count must come
          // from [/ICCBased <profile>] (/N 3), else rowSize is 2 not 6.
          // Row 1: filter None, pixels [10,20,30,40,50,60].
          // Row 2: filter Up, deltas [1..6] -> [11,22,33,44,55,66].
          final encoded = const ZLibEncoder().encode(const [
            0,
            10,
            20,
            30,
            40,
            50,
            60,
            2,
            1,
            2,
            3,
            4,
            5,
            6,
          ]);
          final pdf = _wrapPdf([
            '<< /Type /Catalog /Pages 2 0 R >>',
            '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
            '<< /Type /Page /Parent 2 0 R /Contents 4 0 R '
                '/Resources << /XObject << /img_1 6 0 R >> >> >>',
            // The image must be painted: this branch only emits invoked
            // XObjects (#1297). Painting keeps this test focused on the
            // ICCBased component count (#1977).
            _streamBody(
              '',
              'BT /F1 12 Tf (HelloImageText) Tj ET /img_1 Do'.codeUnits,
            ),
            '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
            _streamBody(
              '/Type /XObject /Subtype /Image /Width 2 /Height 2 '
              '/ColorSpace [/ICCBased 7 0 R] /BitsPerComponent 8 '
              '/Filter /FlateDecode '
              '/DecodeParms << /Predictor 12 /Columns 2 >>',
              encoded,
            ),
            '<< /N 3 >>',
          ]);
          final result = await extractor.extractFromBytes(pdf);
          final data = result.fold((d) => d, (_) => null);
          expect(data!.images, hasLength(1));
          expect(data.images!.single.bytes, [
            10, 20, 30, 40, 50, 60, //
            11, 22, 33, 44, 55, 66,
          ]);
        },
      );

      test(
        'PNG predictor resolves CalRGB array /ColorSpace to 3 components',
        () async {
          final encoded = const ZLibEncoder().encode(const [
            0,
            1,
            2,
            3,
            4,
            5,
            6,
            2,
            1,
            1,
            1,
            1,
            1,
            1,
          ]);
          final result = await extractor.extractFromBytes(
            _buildPdfWithImage(
              resourcesMode: 'direct',
              imageStreamBytes: encoded,
              colorSpace: '[/CalRGB << /WhitePoint [0.95 1 1.09] >>]',
              imageDictExtra:
                  '/Filter /FlateDecode /DecodeParms << /Predictor 12 >>',
              width: 2,
              height: 2,
            ),
          );
          final data = result.fold((d) => d, (_) => null);
          expect(data!.images, hasLength(1));
          expect(data.images!.single.bytes, [
            1,
            2,
            3,
            4,
            5,
            6,
            2,
            3,
            4,
            5,
            6,
            7,
          ]);
        },
      );
    });

    group('indirect /Length (#930)', () {
      test('extracts the same text as the direct-length PDF', () async {
        final indirect = await extractor.extractFromBytes(
          _buildPdfWithIndirectLength(),
        );
        final direct = await extractor.extractFromBytes(
          _buildPdf(['IndirectLengthText']),
        );
        expect(indirect.isSuccess, isTrue);
        final indirectData = indirect.fold((d) => d, (_) => null);
        final directData = direct.fold((d) => d, (_) => null);
        expect(indirectData!.text, directData!.text);
        expect(indirectData.text, contains('IndirectLengthText'));
      });
    });

    group('indirect /Contents array (#816)', () {
      test(
        'extracts text from streams referenced by an indirect array',
        () async {
          final result = await extractor.extractFromBytes(
            _buildPdfWithIndirectContentsArray(),
          );
          expect(result.isSuccess, isTrue);
          final data = result.fold((d) => d, (_) => null);
          expect(data!.text, contains('FirstPart'));
          expect(data.text, contains('SecondPart'));
        },
      );

      test('cyclic /Contents terminates with noTextFound', () async {
        final result = await extractor.extractFromBytes(
          _buildPdfWithIndirectContentsArray(cyclic: true),
        );
        expect(result.isFailure, isTrue);
        expect(result.failure?.code, DataFailureCode.noTextFound);
        expect(result.errorKind, ResultErrorKind.noTextFound);
      });

      test('missing /Contents object terminates with noTextFound', () async {
        final result = await extractor.extractFromBytes(
          _buildPdfWithMissingContents(),
        );
        expect(result.isFailure, isTrue);
        expect(result.failure?.code, DataFailureCode.noTextFound);
        expect(result.errorKind, ResultErrorKind.noTextFound);
      });
    });

    group('hardening (#1294/#1522/#1631/#1632)', () {
      test('indirect /Kids array extracts its pages (#1522)', () async {
        final result = await extractor.extractFromBytes(
          _buildPdfWithIndirectKidsAndFont(),
        );
        expect(result.isSuccess, isTrue);
        final data = result.fold((d) => d, (_) => null);
        expect(data!.text, contains('HelloIndirectKids'));
        expect(data.pageCount, 1);
      });

      test('repeated /Pages node does not explode (#1631)', () async {
        final stopwatch = Stopwatch()..start();
        final result = await extractor.extractFromBytes(
          _buildPdfWithRepeatedPages(),
        );
        stopwatch.stop();
        expect(result.isSuccess, isTrue);
        final data = result.fold((d) => d, (_) => null);
        expect(data!.pageCount, 1);
        expect(data.text.split('RepeatedPagesText').length - 1, 1);
        expect(stopwatch.elapsed, lessThan(const Duration(seconds: 10)));
      });

      test('catalog inside an object stream extracts text (#1294)', () async {
        final result = await extractor.extractFromBytes(
          _buildPdfWithObjectStreams(),
        );
        expect(result.isSuccess, isTrue);
        final data = result.fold((d) => d, (_) => null);
        expect(data!.text, contains('ObjectStreamText'));
        expect(data.pageCount, 1);
      });

      test(
        'many object markers with no endobj finishes bounded (#1632)',
        () async {
          final stopwatch = Stopwatch()..start();
          final result = await extractor.extractFromBytes(
            _buildPdfWithManyUnterminatedObjects(),
          );
          stopwatch.stop();
          expect(result.isFailure, isTrue);
          expect(result.errorKind, ResultErrorKind.unreadableFile);
          expect(stopwatch.elapsed, lessThan(const Duration(seconds: 10)));
        },
      );
    });

    group('CID/Type0 fonts (#817)', () {
      test('decodes CID text through its /ToUnicode CMap', () async {
        final result = await extractor.extractFromBytes(
          _buildPdfWithCidText(withToUnicode: true),
        );
        expect(result.isSuccess, isTrue);
        final data = result.fold((d) => d, (_) => null);
        expect(data!.text, contains('HelloWXY'));
        expect(data.hasUnmappedCidText, isFalse);
        expect(data.pages!.single.hasUnmappedCidText, isFalse);
        expect(data.text, isNot(contains('\u0000')));
      });

      test(
        'unmapped CID text fails instead of reporting garbage success',
        () async {
          final result = await extractor.extractFromBytes(
            _buildPdfWithCidText(withToUnicode: false),
          );
          expect(result.isFailure, isTrue);
          expect(result.failure?.code, DataFailureCode.noTextFound);
          expect(result.errorKind, ResultErrorKind.noTextFound);
        },
      );

      test(
        'mixed page keeps real text, drops CID garbage, flags unmapped',
        () async {
          final result = await extractor.extractFromBytes(
            _buildPdfWithMixedSimpleAndUnmappedCidText(),
          );
          expect(result.isSuccess, isTrue);
          final data = result.fold((d) => d, (_) => null);
          expect(data!.text, contains('RealText'));
          expect(data.hasUnmappedCidText, isTrue);
          expect(data.pages!.single.hasUnmappedCidText, isTrue);
          expect(data.text, isNot(contains('\u0000')));
        },
      );
    });

    group('glyph names in /Differences (#2224)', () {
      test('maps a Latin-1 glyph name instead of the WinAnsi byte', () async {
        // Byte 130 is WinAnsi '‚', but /eacute must decode to 'é'.
        final result = await extractor.extractFromBytes(
          _buildPdfWithDifferences('[130 /eacute]', [130]),
        );
        expect(result.isSuccess, isTrue);
        final data = result.fold((d) => d, (_) => null);
        expect(data!.text, contains('é'));
        expect(data.text, isNot(contains('\u201A')));
      });

      test('drops a byte whose /Differences glyph name is unmapped', () async {
        final result = await extractor.extractFromBytes(
          _buildPdfWithDifferences(
            '[130 /notarealglyphname]',
            [65, 130, 66],
          ),
        );
        expect(result.isSuccess, isTrue);
        final data = result.fold((d) => d, (_) => null);
        expect(data!.text, contains('AB'));
        expect(data.text, isNot(contains('\u201A')));
      });

      test('keeps typographic punctuation names', () async {
        final result = await extractor.extractFromBytes(
          _buildPdfWithDifferences(
            '[1 /quotedblleft /emdash /bullet /quotedblright]',
            [1, 2, 3, 4],
          ),
        );
        expect(result.isSuccess, isTrue);
        final data = result.fold((d) => d, (_) => null);
        expect(data!.text, contains('\u201C\u2014\u2022\u201D'));
      });
    });

    group('simple-font base encoding (#1972)', () {
      test('MacRoman /Encoding decodes high bytes', () async {
        final result = await extractor.extractFromBytes(
          _buildPdfWithSimpleFontEncoding(
            encodingEntry: '/Encoding /MacRomanEncoding',
            stringBytes: const [0x63, 0x61, 0x66, 0x8E],
          ),
        );
        expect(result.isSuccess, isTrue);
        final data = result.fold((d) => d, (_) => null);
        expect(data!.text, contains('café'));
        // 0x8E is 'é' in MacRoman but 'Ž' under the default WinAnsi table.
        expect(data.text, isNot(contains('Ž')));
      });

      test('/Differences overrides /BaseEncoding', () async {
        final result = await extractor.extractFromBytes(
          _buildPdfWithSimpleFontEncoding(
            encodingEntry:
                '/Encoding << /BaseEncoding /MacRomanEncoding '
                '/Differences [142 /A] >>',
            stringBytes: const [0x8E],
          ),
        );
        expect(result.isSuccess, isTrue);
        final data = result.fold((d) => d, (_) => null);
        expect(data!.text.trim(), 'A');
      });
    });

    group('simple-font /ToUnicode fallback (#1972)', () {
      test('unmapped byte falls through to the default byte table', () async {
        final result = await extractor.extractFromBytes(
          _buildPdfWithSimpleFontPartialToUnicode(),
        );
        expect(result.isSuccess, isTrue);
        final data = result.fold((d) => d, (_) => null);
        // 0x41 is mapped by /ToUnicode to 'X'; 0x42 is not mapped there and
        // must fall through to the base/default byte table ('B').
        expect(data!.text, contains('XB'));
      });
    });

    group('mixed codespace skip (#1973)', () {
      test('keeps codes following an unmapped one', () async {
        final result = await extractor.extractFromBytes(
          _buildPdfWithMixedCodespaceCidText(),
        );
        expect(result.isSuccess, isTrue);
        final data = result.fold((d) => d, (_) => null);
        // <01FF02>: 01 -> A, FF unmapped, 02 -> B. Skipping the longest
        // code length would swallow 02 and lose B.
        expect(data!.text, contains('AB'));
        expect(data.hasUnmappedCidText, isTrue);
      });
    });

    group('LZW DecodeParms (#1974)', () {
      test('LZW stream with a TIFF predictor is unfiltered', () async {
        const content = 'BT /F1 12 Tf (HelloLzwPredictor) Tj ET';
        final encoded = _lzwEncodeLiteral(
          _tiffPredictEncode(content.codeUnits),
        );
        final result = await extractor.extractFromBytes(
          _buildPdfWithFilteredContent(
            filterDict:
                '/Filter /LZWDecode /DecodeParms << /Predictor 2 '
                '/Columns ${content.length} /Colors 1 /BitsPerComponent 8 >>',
            streamBytes: encoded,
          ),
        );
        expect(result.isSuccess, isTrue);
        final data = result.fold((d) => d, (_) => null);
        expect(data!.text, contains('HelloLzwPredictor'));
      });
    });

    group('indirect /Differences (#1975)', () {
      test('applies an indirect /Differences array', () async {
        final result = await extractor.extractFromBytes(
          _buildPdfWithIndirectDifferences(),
        );
        expect(result.isSuccess, isTrue);
        final data = result.fold((d) => d, (_) => null);
        expect(data!.text.trim(), 'B');
      });

      test(
        '/Encoding as an indirect dictionary applies its /Differences',
        () async {
          final result = await extractor.extractFromBytes(
            _buildPdfWithIndirectEncoding('<< /Differences [65 /B] >>'),
          );
          expect(result.isSuccess, isTrue);
          final data = result.fold((d) => d, (_) => null);
          expect(data!.text.trim(), 'B');
        },
      );

      test(
        'missing /Differences object logs and keeps default decoding',
        () async {
          final result = await extractor.extractFromBytes(
            _buildPdfWithIndirectEncoding('<< /Differences 99 0 R >>'),
          );
          expect(result.isSuccess, isTrue);
          final data = result.fold((d) => d, (_) => null);
          // No glyph names applied; 0x41 decodes through the default table.
          expect(data!.text.trim(), 'A');
        },
      );
    });

    group('indirect /Kids array (#2316)', () {
      test('extracts text when /Kids is an indirect array', () async {
        final result = await extractor.extractFromBytes(
          _buildPdfWithIndirectKids(),
        );
        expect(result.isSuccess, isTrue);
        final data = result.fold((d) => d, (_) => null);
        expect(data!.text, contains('IndirectKidsText'));
        expect(data.pageCount, 1);
      });
    });

    group('object streams (#2315)', () {
      test('extracts text with catalog/pages inside an ObjStm', () async {
        final result = await extractor.extractFromBytes(_buildPdfWithObjStm());
        expect(result.isSuccess, isTrue);
        final data = result.fold((d) => d, (_) => null);
        expect(data!.text, contains('ObjStmText'));
        expect(data.pageCount, 1);
      });

      test('reads /Root from an XRef stream dictionary', () async {
        final result = await extractor.extractFromBytes(
          _buildPdfWithObjStmAndXRefRoot(),
        );
        expect(result.isSuccess, isTrue);
        final data = result.fold((d) => d, (_) => null);
        expect(data!.text, contains('XRefRootText'));
        expect(data.pageCount, 1);
      });
    });

    group('page completeness invariant (#360)', () {
      test('ObjStm page tree reports every page', () async {
        final result = await extractor.extractFromBytes(_buildPdfWithObjStm());
        expect(result.isSuccess, isTrue);
        final data = result.fold((d) => d, (_) => null);
        expect(data!.pageCount, 1);
        expect(data.pages, hasLength(1));
        expect(data.pages!.single.pageNumber, 1);
        expect(data.pages!.single.text, contains('ObjStmText'));
      });

      test(
        'mixed scanned/text keeps both pages with per-page text/image status',
        () async {
          final result = await extractor.extractFromBytes(
            _buildPdfMixedScannedText(),
          );
          expect(result.isSuccess, isTrue);
          final data = result.fold((d) => d, (_) => null);
          expect(data!.pageCount, 2);
          expect(data.pages, hasLength(2));
          expect(data.pages![0].text, contains('TextPage'));
          expect(data.pages![1].text, isEmpty);
          expect(data.images!.map((image) => image.pageNumber), [2]);
        },
      );

      test('broken xref fixture still pages the document', () async {
        final fixture = _buildPdfWithBrokenXref();
        expect(String.fromCharCodes(fixture), contains('startxref\n424242'));
        final result = await extractor.extractFromBytes(fixture);
        expect(result.isSuccess, isTrue);
        final data = result.fold((d) => d, (_) => null);
        expect(data!.pageCount, 2);
        expect(data.pages![0].text, contains('BrokenXrefOne'));
        expect(data.pages![1].text, contains('BrokenXrefTwo'));
      });

      test(
        'missing /Kids reference is logged and resolvable pages kept',
        () async {
          final logs = _captureDebugPrint();
          final result = await extractor.extractFromBytes(
            _buildPdfWithMissingKidsEntry(),
          );
          expect(result.isSuccess, isTrue);
          final data = result.fold((d) => d, (_) => null);
          expect(data!.pageCount, 1);
          expect(data.pages!.single.text, contains('ResolvablePage'));
          expect(
            logs.any((l) => l.contains('Unresolved object reference 99')),
            isTrue,
            reason: 'a skipped kid reference must be logged, not silent',
          );
        },
      );

      test(
        '/Count greater than collected pages returns failure naming pages',
        () async {
          final result = await extractor.extractFromBytes(
            _buildPdfWithPageCountMismatch(),
          );
          expect(result.isSuccess, isFalse);
          final message = result.failure?.technicalDetail ?? '';
          expect(message, contains('/Count 3'));
          expect(message, contains('1 page(s) were collected'));
          expect(message, contains('2 page(s) unaccounted for'));
        },
      );

      test('/Count smaller than collected pages warns and keeps pages', () async {
        final logs = _captureDebugPrint();
        final result = await extractor.extractFromBytes(
          _buildPdfWithUndercount(),
        );
        expect(result.isSuccess, isTrue);
        final data = result.fold((d) => d, (_) => null);
        expect(data!.pageCount, 2);
        expect(
          logs.any((l) => l.contains('smaller than the 2 collected page(s)')),
          isTrue,
        );
      });

      test('absent /Count warns and keeps the extracted pages', () async {
        final logs = _captureDebugPrint();
        final result = await extractor.extractFromBytes(
          _buildPdfWithoutPageCount(),
        );
        expect(result.isSuccess, isTrue);
        final data = result.fold((d) => d, (_) => null);
        expect(data!.pageCount, 1);
        expect(logs.any((l) => l.contains('no /Count')), isTrue);
      });

      test('indirect /Count equal to collected pages succeeds', () async {
        final result = await extractor.extractFromBytes(
          _buildPdfWithIndirectPageCount(1),
        );
        expect(result.isSuccess, isTrue);
        final data = result.fold((d) => d, (_) => null);
        expect(data!.pageCount, 1);
        expect(data.pages!.single.text, contains('IndirectCountPage'));
      });

      test(
        'indirect /Count greater than collected pages returns failure',
        () async {
          final result = await extractor.extractFromBytes(
            _buildPdfWithIndirectPageCount(3),
          );
          expect(result.isSuccess, isFalse);
          final message = result.failure?.technicalDetail ?? '';
          expect(message, contains('/Count 3'));
          expect(message, contains('1 page(s) were collected'));
        },
      );

      test('chained indirect /Count is resolved', () async {
        final result = await extractor.extractFromBytes(
          _buildPdfWithChainedPageCount(),
        );
        expect(result.isSuccess, isTrue);
        final data = result.fold((d) => d, (_) => null);
        expect(data!.pageCount, 1);
      });

      test('unresolvable /Count warns and keeps the extracted pages', () async {
        final logs = _captureDebugPrint();
        final result = await extractor.extractFromBytes(
          _buildPdfWithUnresolvedPageCount(),
        );
        expect(result.isSuccess, isTrue);
        final data = result.fold((d) => d, (_) => null);
        expect(data!.pageCount, 1);
        expect(
          logs.any((l) => l.contains('no integer could be resolved')),
          isTrue,
        );
      });
    });

    group('huge bfrange cap (#2317, #1390)', () {
      test('completes quickly with an enormous bfrange', () async {
        final logs = _captureDebugPrint();
        final stopwatch = Stopwatch()..start();
        final result = await extractor.extractFromBytes(
          _buildPdfWithHugeBfrange(),
        );
        stopwatch.stop();
        expect(result.isSuccess, isTrue);
        final data = result.fold((d) => d, (_) => null);
        expect(data!.text, contains('Hello'));
        expect(
          stopwatch.elapsed,
          lessThan(const Duration(seconds: 10)),
          reason: 'huge bfrange expansion must be capped',
        );
        expect(
          logs.any((l) => l.contains('bfrange budget')),
          isTrue,
          reason: 'a truncated bfrange must be logged',
        );
      });

      test('skips a reversed bfrange (last < first) with a log', () async {
        final logs = _captureDebugPrint();
        final result = await extractor.extractFromBytes(
          _buildPdfWithReversedBfrange(),
        );
        expect(result.isSuccess, isTrue);
        final data = result.fold((d) => d, (_) => null);
        expect(data!.text, contains('Hello'));
        expect(
          logs.any((l) => l.contains('reversed')),
          isTrue,
          reason: 'a skipped reversed bfrange must be logged',
        );
      });
    });

    group('catalog recovery (#2583)', () {
      test(
        'extracts text from a no-trailer PDF with a plain catalog object',
        () async {
          final result = await extractor.extractFromBytes(
            _buildPdfWithoutTrailer(),
          );
          expect(result.isSuccess, isTrue);
          final data = result.fold((d) => d, (_) => null);
          expect(data!.text, contains('NoTrailerText'));
          expect(data.pageCount, 1);
        },
      );

      test('does not mistake /Type /CatalogEntry for the catalog', () async {
        final result = await extractor.extractFromBytes(
          _buildPdfWithoutTrailer(decoyType: 'CatalogEntry'),
        );
        expect(result.isSuccess, isTrue);
        final data = result.fold((d) => d, (_) => null);
        expect(data!.text, contains('NoTrailerText'));
      });

      test('recurses into nested /Type /Pages nodes instead of treating them '
          'as pages', () async {
        final result = await extractor.extractFromBytes(
          _buildPdfWithNestedPageTree(),
        );
        expect(result.isSuccess, isTrue);
        final data = result.fold((d) => d, (_) => null);
        expect(data!.text, contains('NestedPagesText'));
        expect(data.pageCount, 1);
      });
    });

    group('pdf header search (#933)', () {
      test('accepts a PDF prefixed with a UTF-8 BOM', () async {
        final pdf = _buildPdf(['BomPrefixedText']);
        final bytes = Uint8List.fromList([0xEF, 0xBB, 0xBF, ...pdf]);
        final result = await extractor.extractFromBytes(bytes);
        expect(result.isSuccess, isTrue);
        final data = result.fold((d) => d, (_) => null);
        expect(data!.text, contains('BomPrefixedText'));
      });

      test('accepts a PDF prefixed with extraneous preamble bytes', () async {
        final pdf = _buildPdf(['PrefixedText']);
        final bytes = Uint8List.fromList([
          ...'MIME preamble junk\r\n'.codeUnits,
          ...pdf,
        ]);
        final result = await extractor.extractFromBytes(bytes);
        expect(result.isSuccess, isTrue);
        final data = result.fold((d) => d, (_) => null);
        expect(data!.text, contains('PrefixedText'));
      });

      test(
        'rejects a header located beyond the 1024-byte search window',
        () async {
          final pdf = _buildPdf(['TooFarText']);
          final bytes = Uint8List.fromList([
            ...List<int>.filled(1100, 0x78),
            ...pdf,
          ]);
          final result = await extractor.extractFromBytes(bytes);
          expect(result.isFailure, isTrue);
          expect(result.errorKind, ResultErrorKind.unreadableFile);
        },
      );
    });

    group('stream-aware object indexing (#932)', () {
      test(
        'content stream containing fake object headers still extracts',
        () async {
          // The payload literally contains "2 0 obj" (the real /Pages
          // object number) plus the words endobj/endstream inside text
          // strings. Indexing must hop over the payload so the real
          // page tree survives.
          const content =
              'BT /F1 12 Tf (Hello 2 0 obj fake) Tj '
              '(Still here endobj endstream) Tj ET';
          final bytes = _wrapPdf([
            '<< /Type /Catalog /Pages 2 0 R >>',
            '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
            '<< /Type /Page /Parent 2 0 R /Contents 4 0 R >>',
            _streamBody('', content.codeUnits),
          ]);
          final result = await extractor.extractFromBytes(bytes);
          expect(result.isSuccess, isTrue);
          final data = result.fold((d) => d, (_) => null);
          expect(data!.text, contains('Hello 2 0 obj fake'));
          expect(data.text, contains('Still here endobj endstream'));
        },
      );

      test(
        'endobj inside a literal string does not truncate the object',
        () async {
          // Object 1 carries a literal string containing both `endobj` and a
          // fake `2 0 obj` header before its real /Pages entry. A scan that
          // trusts the first `endobj` loses the catalog and the page tree.
          final bytes = _wrapPdf([
            '<< /Type /Catalog /Title (ignore endobj 2 0 obj) /Pages 2 0 R >>',
            '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
            '<< /Type /Page /Parent 2 0 R /Contents 4 0 R '
                '/Resources << /Font << /F1 5 0 R >> >> >>',
            _streamBody(
              '',
              'BT /F1 12 Tf 72 720 Td (String kept) Tj ET'.codeUnits,
            ),
            '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
          ]);
          final result = await extractor.extractFromBytes(bytes);
          expect(result.isSuccess, isTrue);
          final data = result.fold((d) => d, (_) => null);
          expect(data!.text, contains('String kept'));
        },
      );

      test(
        'nested strings, comments and hex strings in a body are opaque',
        () async {
          // endobj appears (a) inside a nested unescaped literal string,
          // (b) after an escaped parenthesis, (c) in a comment and
          // (d) hex-encoded in a hex string. None may end object 1.
          final bytes = _wrapPdf([
            '<< /Type /Catalog /Title (outer (inner endobj) still) '
                '/Author (escaped \\( endobj) % endobj 2 0 obj\n'
                '/Subject <656e646f626a> /Pages 2 0 R >>',
            '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
            '<< /Type /Page /Parent 2 0 R /Contents 4 0 R '
                '/Resources << /Font << /F1 5 0 R >> >> >>',
            _streamBody(
              '',
              'BT /F1 12 Tf 72 720 Td (Lexer kept) Tj ET'.codeUnits,
            ),
            '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
          ]);
          final result = await extractor.extractFromBytes(bytes);
          expect(result.isSuccess, isTrue);
          final data = result.fold((d) => d, (_) => null);
          expect(data!.text, contains('Lexer kept'));
        },
      );

      test('stream with an indirect /Length is still indexed', () async {
        const content = 'BT /F1 12 Tf 72 720 Td (Indirect length kept) Tj ET';
        final bytes = _wrapPdf([
          '<< /Type /Catalog /Pages 2 0 R >>',
          '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
          '<< /Type /Page /Parent 2 0 R /Contents 4 0 R '
              '/Resources << /Font << /F1 5 0 R >> >> >>',
          '<< /Length 6 0 R >>\nstream\n$content\nendstream',
          '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
          '${content.length}',
        ]);
        final result = await extractor.extractFromBytes(bytes);
        expect(result.isSuccess, isTrue);
        final data = result.fold((d) => d, (_) => null);
        expect(data!.text, contains('Indirect length kept'));
      });
    });

    group('decompression-bomb caps (#931)', () {
      test('image inflating past its declared dimensions is skipped', () async {
        // The default fixture image is 1x1 DeviceRGB (3 raw bytes);
        // this stream inflates to a megabyte of zeros.
        final compressed = const ZLibEncoder().encode(Uint8List(1024 * 1024));
        final result = await extractor.extractFromBytes(
          _buildPdfWithImage(
            resourcesMode: 'direct',
            imageStreamBytes: compressed,
            imageDictExtra: '/Filter /FlateDecode',
          ),
        );
        expect(result.isSuccess, isTrue);
        final data = result.fold((d) => d, (_) => null);
        expect(data!.text, contains('HelloImageText'));
        expect(data.images, isEmpty);
      });

      test('image inflating to exactly its declared size is kept', () async {
        final compressed = const ZLibEncoder().encode(const [7, 8, 9]);
        final result = await extractor.extractFromBytes(
          _buildPdfWithImage(
            resourcesMode: 'direct',
            imageStreamBytes: compressed,
            imageDictExtra: '/Filter /FlateDecode',
          ),
        );
        expect(result.isSuccess, isTrue);
        final data = result.fold((d) => d, (_) => null);
        expect(data!.images, hasLength(1));
        expect(data.images!.single.bytes, [7, 8, 9]);
      });

      test(
        'content stream inflating past the content cap is skipped',
        () async {
          // Valid text followed by enough zeros to inflate past the
          // cap: pre-fix this extracted the text; now the whole stream
          // is skipped, leaving no extractable text.
          const text = 'BT /F1 12 Tf (BombText) Tj ET';
          final payload = Uint8List.fromList([
            ...text.codeUnits,
            ...Uint8List(PdfExtractor.maxDecodedContentStreamBytes),
          ]);
          final compressed = const ZLibEncoder().encode(payload);
          final result = await extractor.extractFromBytes(
            _buildPdfWithFilteredContent(
              filterDict: '/Filter /FlateDecode',
              streamBytes: compressed,
            ),
          );
          expect(result.isFailure, isTrue);
          expect(result.errorKind, ResultErrorKind.noTextFound);
        },
      );

      test('RunLength content stream past the cap is skipped', () async {
        const text = 'BT /F1 12 Tf (BombRLText) Tj ET';
        final encoded = <int>[
          text.length - 1,
          ...text.codeUnits,
          // Each [129, 0] pair repeats one zero byte 128 times.
          ...List<int>.generate(
            (PdfExtractor.maxDecodedContentStreamBytes ~/ 128 + 2) * 2,
            (i) => i.isEven ? 129 : 0,
          ),
          128,
        ];
        final result = await extractor.extractFromBytes(
          _buildPdfWithFilteredContent(
            filterDict: '/Filter /RunLengthDecode',
            streamBytes: encoded,
          ),
        );
        expect(result.isFailure, isTrue);
        expect(result.errorKind, ResultErrorKind.noTextFound);
      });
    });

    group('content scanner scope (#2222)', () {
      test(
        'only the array preceding TJ is its operand, font applies to all',
        () async {
          final pdf = _buildPdfWithContent(
            '[2 2] 0 d BT /F1 12 Tf (Hi) Tj [(A) (B)] TJ',
            fontBody:
                '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica '
                '/Encoding << /Differences [65 /X] >> >>',
          );

          final result = await extractor.extractFromBytes(pdf);

          expect(result.isSuccess, isTrue);
          final data = result.fold((d) => d, (_) => null);
          final collapsed = data!.text.replaceAll(RegExp(r'\s+'), '');
          expect(collapsed, contains('HiXB'));
        },
      );

      test('inline image payload contributes no text', () async {
        final pdf = _buildPdfWithContent(
          'BI /W 4 /H 4 /CS /G /BPC 8 ID (fake) Tj [xx EI\n'
          'BT /F1 12 Tf (Visible) Tj ET',
        );

        final result = await extractor.extractFromBytes(pdf);

        expect(result.isSuccess, isTrue);
        final data = result.fold((d) => d, (_) => null);
        expect(data!.text, contains('Visible'));
        expect(data.text, isNot(contains('fake')));
      });
    });

    group('form values and annotation appearances (#2223)', () {
      test('extracts a filled field value from /AcroForm', () async {
        final pdf = _wrapPdf([
          '<< /Type /Catalog /Pages 2 0 R /AcroForm 5 0 R >>',
          '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
          '<< /Type /Page /Parent 2 0 R /Contents 4 0 R /Annots [6 0 R] >>',
          _streamBody('', 'BT (Template) Tj ET'.codeUnits),
          '<< /Fields [6 0 R] >>',
          '<< /Type /Annot /Subtype /Widget /FT /Tx /T (answer1) '
              '/V (TypedAnswer) /Rect [0 0 10 10] >>',
        ]);

        final result = await extractor.extractFromBytes(pdf);

        expect(result.isSuccess, isTrue);
        final data = result.fold((d) => d, (_) => null);
        expect(data!.text, contains('Template'));
        expect(data.text, contains('TypedAnswer'));
      });

      test(
        'paints widget /AP /N without duplicating the field value',
        () async {
          final pdf = _wrapPdf([
            '<< /Type /Catalog /Pages 2 0 R /AcroForm 5 0 R >>',
            '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
            '<< /Type /Page /Parent 2 0 R /Contents 4 0 R /Annots [6 0 R] >>',
            _streamBody('', 'BT (Template) Tj ET'.codeUnits),
            '<< /Fields [6 0 R] >>',
            '<< /Type /Annot /Subtype /Widget /FT /Tx /T (answer1) '
                '/V (PaintedAnswer) /Rect [0 0 10 10] /AP << /N 7 0 R >> >>',
            _streamBody(
              '/Type /XObject /Subtype /Form /BBox [0 0 100 20]',
              'BT (PaintedAnswer) Tj ET'.codeUnits,
            ),
          ]);

          final result = await extractor.extractFromBytes(pdf);

          expect(result.isSuccess, isTrue);
          final data = result.fold((d) => d, (_) => null);
          expect('PaintedAnswer'.allMatches(data!.text).length, 1);
        },
      );
    });

    group('lexer-based object parsing (#1857)', () {
      test('catalog string containing stream does not truncate it', () async {
        final result = await extractor.extractFromBytes(
          _buildPdfWithPrefixedContent(
            'BT /F1 12 Tf (CatalogTitleText) Tj ET',
            catalogPrefix: '/Title (live stream)',
          ),
        );
        expect(result.isSuccess, isTrue);
        final data = result.fold((d) => d, (_) => null);
        expect(data!.text, contains('CatalogTitleText'));
      });

      test('catalog name containing stream does not truncate it', () async {
        final result = await extractor.extractFromBytes(
          _buildPdfWithPrefixedContent(
            'BT /F1 12 Tf (CatalogNameText) Tj ET',
            catalogPrefix: '/Subject /stream-of-consciousness',
          ),
        );
        expect(result.isSuccess, isTrue);
        final data = result.fold((d) => d, (_) => null);
        expect(data!.text, contains('CatalogNameText'));
      });

      test('nested dictionary with stream strings still parses', () async {
        final result = await extractor.extractFromBytes(
          _buildPdfWithPrefixedContent(
            'BT /F1 12 Tf (NestedStreamText) Tj ET',
            catalogPrefix:
                '/Meta << /Note (stream) /List [(a stream b) /stream] >>',
          ),
        );
        expect(result.isSuccess, isTrue);
        final data = result.fold((d) => d, (_) => null);
        expect(data!.text, contains('NestedStreamText'));
      });

      test('page keys after a stream-containing string survive', () async {
        final result = await extractor.extractFromBytes(
          _buildPdfWithPrefixedContent(
            'BT /F1 12 Tf (PageTitleText) Tj ET',
            pagePrefix: '/Title (live stream page)',
          ),
        );
        expect(result.isSuccess, isTrue);
        final data = result.fold((d) => d, (_) => null);
        expect(data!.text, contains('PageTitleText'));
      });

      test('a string containing >> stays inside the dictionary', () async {
        final result = await extractor.extractFromBytes(
          _buildPdfWithPrefixedContent(
            'BT /F1 12 Tf (AngleText) Tj ET',
            catalogPrefix: '/Title (ends >> here)',
          ),
        );
        expect(result.isSuccess, isTrue);
        final data = result.fold((d) => d, (_) => null);
        expect(data!.text, contains('AngleText'));
      });

      test('stream payload keeps endstream-like words intact', () async {
        final result = await extractor.extractFromBytes(
          _buildPdfWithContent(
            'BT /F1 12 Tf (stream and endstream inside text) Tj ET',
          ),
        );
        expect(result.isSuccess, isTrue);
        final data = result.fold((d) => d, (_) => null);
        expect(data!.text, contains('stream and endstream inside text'));
      });

      test(
        'stream dictionary with a stream-containing title still decodes',
        () async {
          final result = await extractor.extractFromBytes(
            _buildPdfWithTitledStream(
              'BT /F1 12 Tf (TitledStreamText) Tj ET',
              flate: true,
            ),
          );
          expect(result.isSuccess, isTrue);
          final data = result.fold((d) => d, (_) => null);
          expect(data!.text, contains('TitledStreamText'));
        },
      );
    });

    group('text fragment assembly (#1854)', () {
      test('joins consecutive Tj fragments on the same line', () async {
        final result = await extractor.extractFromBytes(
          _buildPdfWithContent('BT /F1 12 Tf 72 720 Td (Hel) Tj (lo) Tj ET'),
        );
        expect(result.isSuccess, isTrue);
        final data = result.fold((d) => d, (_) => null);
        expect(data!.text, contains('Hello'));
        expect(data.text, isNot(contains('Hel\nlo')));
      });

      test('small TJ adjustments stay inside the word', () async {
        final result = await extractor.extractFromBytes(
          _buildPdfWithContent(
            'BT /F1 12 Tf 72 720 Td [(exam) -20 (ple)] TJ ET',
          ),
        );
        expect(result.isSuccess, isTrue);
        final data = result.fold((d) => d, (_) => null);
        expect(data!.text, contains('example'));
      });

      test('large TJ adjustments become a space', () async {
        final result = await extractor.extractFromBytes(
          _buildPdfWithContent(
            'BT /F1 12 Tf 72 720 Td [(Hello) -300 (World)] TJ ET',
          ),
        );
        expect(result.isSuccess, isTrue);
        final data = result.fold((d) => d, (_) => null);
        expect(data!.text, contains('Hello World'));
      });

      test('Td-moved lines keep a newline between them', () async {
        final result = await extractor.extractFromBytes(
          _buildPdfWithContent(
            'BT /F1 12 Tf 72 720 Td (Line1) Tj 0 -14 Td (Line2) Tj ET',
          ),
        );
        expect(result.isSuccess, isTrue);
        final data = result.fold((d) => d, (_) => null);
        expect(data!.text, contains('Line1\nLine2'));
      });

      test('Tm-moved lines keep a newline between them', () async {
        final result = await extractor.extractFromBytes(
          _buildPdfWithContent(
            'BT /F1 12 Tf (First) Tj 1 0 0 1 72 700 Tm (Second) Tj ET',
          ),
        );
        expect(result.isSuccess, isTrue);
        final data = result.fold((d) => d, (_) => null);
        expect(data!.text, contains('First\nSecond'));
      });
    });

    group('value parser depth limit (#1517)', () {
      test('moderately nested values still parse', () async {
        final deep = '${'[' * 100}${']' * 100}';
        final result = await extractor.extractFromBytes(
          _buildPdfWithPrefixedContent(
            'BT /F1 12 Tf (NestedValueText) Tj ET',
            catalogPrefix: '/Deep $deep',
          ),
        );
        expect(result.isSuccess, isTrue);
        final data = result.fold((d) => d, (_) => null);
        expect(data!.text, contains('NestedValueText'));
      });

      test('a 100k-deep nested array fails as unreadable', () async {
        final result = await extractor.extractFromBytes(
          _buildPdfWithDeepContents(100000),
        );
        expect(result.isFailure, isTrue);
        expect(result.errorKind, ResultErrorKind.unreadableFile);
        final error = result.failure?.technicalDetail ?? '';
        // The depth limit must report a parse error, not leak a stack
        // overflow from the recursive-descent parser.
        expect(error, isNot(contains('Stack Overflow')));
        expect(error, contains('nesting exceeds'));
      }, timeout: const Timeout(Duration(minutes: 2)));

      test('a 1000-deep nested array is rejected by the depth limit', () async {
        final result = await extractor.extractFromBytes(
          _buildPdfWithDeepContents(1000),
        );
        expect(result.isFailure, isTrue);
        expect(result.errorKind, ResultErrorKind.unreadableFile);
        expect(
          result.failure?.technicalDetail ?? '',
          contains('nesting exceeds'),
        );
      }, timeout: const Timeout(Duration(minutes: 2)));
    });

    group('extractFromFile', () {
      test('returns file_not_found for missing file', () async {
        final result = await extractor.extractFromFile('/nonexistent/file.pdf');
        expect(result.isSuccess, isTrue);
        final data = result.fold((d) => d, (_) => null);
        expect(data!.extractionMethod, 'file_not_found');
        expect(data.text, '');
      });

      test('extracts text from a written PDF file', () async {
        final dir = Directory.systemTemp.createTempSync('pdf_extract_test_');
        try {
          final file = File('${dir.path}/doc.pdf');
          await file.writeAsBytes(_buildPdf(['File-based extraction works']));

          final result = await extractor.extractFromFile(file.path);
          expect(result.isSuccess, isTrue);
          final data = result.fold((d) => d, (_) => null);
          expect(data!.text, contains('File-based extraction works'));
          expect(data.pageCount, 1);
        } finally {
          dir.deleteSync(recursive: true);
        }
      });

      test('rejects an oversized file before reading it (#1514)', () async {
        final dir = Directory.systemTemp.createTempSync('pdf_too_large_');
        try {
          final file = File('${dir.path}/huge.pdf')..createSync();
          // Sparse: logical size above the cap without writing 50 MB.
          final raf = file.openSync(mode: FileMode.write);
          raf.truncateSync(PdfExtractor.maxFileBytes + 1);
          raf.closeSync();

          final result = await extractor.extractFromFile(file.path);
          expect(result.isFailure, isTrue);
          expect(result.failure?.params['reason'], 'file_too_large');
        } finally {
          dir.deleteSync(recursive: true);
        }
      });

      test('rejects oversized in-memory bytes (#1514)', () async {
        final result = await extractor.extractFromBytes(
          Uint8List(PdfExtractor.maxFileBytes + 1),
        );
        expect(result.isFailure, isTrue);
        expect(result.failure?.params['reason'], 'file_too_large');
      });

      test('skips a decoded image above the size ceiling (#1514)', () async {
        // A tiny compressed stream that inflates past the decoded-image
        // ceiling: the image is dropped, page text still extracts.
        final bomb = const ZLibEncoder().encode(
          Uint8List(PdfExtractor.maxDecodedImageBytes + 1),
        );
        final result = await extractor.extractFromBytes(
          _buildPdfWithImage(
            resourcesMode: 'direct',
            imageStreamBytes: bomb,
            imageDictExtra: '/Filter /FlateDecode',
            width: 2,
            height: 2,
          ),
        );
        expect(result.isSuccess, isTrue);
        final data = result.fold((d) => d, (_) => null);
        expect(data!.text, contains('HelloImageText'));
        expect(data.images, isEmpty);
      });
    });
  });

  group('typed extraction failures (#1087)', () {
    late PdfExtractor extractor;
    setUp(() => extractor = PdfExtractor());

    test(
      'trailer /Encrypt fails with encryptedFile kind, not no_text',
      () async {
        final result = await extractor.extractFromBytes(_buildEncryptedPdf());
        expect(result.isFailure, isTrue);
        expect(result.errorKind, ResultErrorKind.encryptedFile);
        expect(result.failure?.params['reason'], 'encrypted');
      },
    );

    test('xref-stream /Encrypt fails with encryptedFile kind', () async {
      final result = await extractor.extractFromBytes(
        _buildPdfWithXrefEncrypt(),
      );
      expect(result.isFailure, isTrue);
      expect(result.errorKind, ResultErrorKind.encryptedFile);
    });

    test('unencrypted text-free PDF fails with noTextFound kind', () async {
      final result = await extractor.extractFromBytes(_buildPdfWithoutText());
      expect(result.isFailure, isTrue);
      expect(result.errorKind, ResultErrorKind.noTextFound);
    });
  });

  group('content scanner (#1106, #1107)', () {
    late PdfExtractor extractor;
    setUp(() => extractor = PdfExtractor());

    Future<String> extractText(String content) async {
      final result = await extractor.extractFromBytes(
        _buildPdfWithContent(content),
      );
      expect(result.isSuccess, isTrue);
      return result.fold((d) => d.text, (_) => '');
    }

    test('large negative TJ adjustment inserts a word space', () async {
      final text = await extractText(
        'BT /F1 12 Tf [(Hello) -300 (World)] TJ ET',
      );
      expect(text, contains('Hello World'));
    });

    test('small TJ kerning joins without a space', () async {
      final text = await extractText('BT /F1 12 Tf [(T) -20 (e)] TJ ET');
      expect(text, contains('Te'));
      expect(text, isNot(contains('T e')));
    });

    test('balanced nested parentheses in a literal string survive', () async {
      expect(await extractText('BT /F1 12 Tf (f(x)) Tj ET'), contains('f(x)'));
      expect(
        await extractText('BT /F1 12 Tf ((x (y) z)) Tj ET'),
        contains('(x (y) z)'),
      );
    });

    test('nested parens inside a TJ array element are preserved', () async {
      expect(
        await extractText('BT /F1 12 Tf [(a(b)) 10 (c)] TJ ET'),
        contains('a(b)c'),
      );
    });

    test("' and \" string-showing operators still extract (#1295)", () async {
      expect(
        await extractText("BT /F1 12 Tf (QuoteA) ' ET"),
        contains('QuoteA'),
      );
      expect(
        await extractText('BT /F1 12 Tf 1 2 (QuoteB) " ET'),
        contains('QuoteB'),
      );
    });
  });
}

/// Builds a PDF whose single page shows two strings via a `TJ` array.
Uint8List _buildPdfWithTjArray(String a, String b) {
  final content = 'BT /F1 12 Tf 72 720 Td [($a) 12 ($b)] TJ ET';
  final fontNum = 5;
  final buffer = StringBuffer();
  buffer.writeln('%PDF-1.4');
  buffer.writeln('1 0 obj');
  buffer.writeln('<< /Type /Catalog /Pages 2 0 R >>');
  buffer.writeln('endobj');
  buffer.writeln('2 0 obj');
  buffer.writeln('<< /Type /Pages /Kids [3 0 R] /Count 1 >>');
  buffer.writeln('endobj');
  buffer.writeln('3 0 obj');
  buffer.writeln(
    '<< /Type /Page /Parent 2 0 R /Contents 4 0 R '
    '/Resources << /Font << /F1 $fontNum 0 R >> >> >>',
  );
  buffer.writeln('endobj');
  buffer.writeln('4 0 obj');
  buffer.writeln('<< /Length ${content.length} >>');
  buffer.writeln('stream');
  buffer.write(content);
  buffer.writeln();
  buffer.writeln('endstream');
  buffer.writeln('endobj');
  buffer.writeln('$fontNum 0 obj');
  buffer.writeln('<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>');
  buffer.writeln('endobj');
  buffer.writeln('trailer');
  buffer.writeln('<< /Root 1 0 R >>');
  buffer.writeln('startxref');
  buffer.writeln('0');
  buffer.writeln('%%EOF');
  return Uint8List.fromList(buffer.toString().codeUnits);
}

/// Builds a PDF whose content stream has no text-showing operators, simulating
/// a scanned / image-only document.
Uint8List _buildPdfWithoutText() {
  final content = 'BT /F1 12 Tf 72 720 Td ET'; // no Tj / TJ
  final fontNum = 5;
  final buffer = StringBuffer();
  buffer.writeln('%PDF-1.4');
  buffer.writeln('1 0 obj');
  buffer.writeln('<< /Type /Catalog /Pages 2 0 R >>');
  buffer.writeln('endobj');
  buffer.writeln('2 0 obj');
  buffer.writeln('<< /Type /Pages /Kids [3 0 R] /Count 1 >>');
  buffer.writeln('endobj');
  buffer.writeln('3 0 obj');
  buffer.writeln('<< /Type /Page /Parent 2 0 R /Contents 4 0 R >>');
  buffer.writeln('endobj');
  buffer.writeln('4 0 obj');
  buffer.writeln('<< /Length ${content.length} >>');
  buffer.writeln('stream');
  buffer.write(content);
  buffer.writeln();
  buffer.writeln('endstream');
  buffer.writeln('endobj');
  buffer.writeln('$fontNum 0 obj');
  buffer.writeln('<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>');
  buffer.writeln('endobj');
  buffer.writeln('trailer');
  buffer.writeln('<< /Root 1 0 R >>');
  buffer.writeln('startxref');
  buffer.writeln('0');
  buffer.writeln('%%EOF');
  return Uint8List.fromList(buffer.toString().codeUnits);
}

/// One-page PDF whose content stream uses an indirect `/Length 10 0 R`
/// (#930). Object 10 holds the stream length as a bare integer, so the
/// old length regex backtracked `10` down to a 1-byte declared length.
Uint8List _buildPdfWithIndirectLength() {
  const content = 'BT /F1 12 Tf (IndirectLengthText) Tj ET';
  return _wrapPdf([
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
    '<< /Type /Page /Parent 2 0 R /Contents 4 0 R '
        '/Resources << /Font << /F1 5 0 R >> >> >>',
    '<< /Length 10 0 R >>\nstream\n$content\nendstream',
    '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
    '<< >>',
    '<< >>',
    '<< >>',
    '<< >>',
    '${content.length}',
  ]);
}

/// One-page PDF whose page `/Contents 4 0 R` points at an indirect array
/// object `[5 0 R 6 0 R]` holding the two content streams (#816). With
/// [cyclic] the array references itself instead.
Uint8List _buildPdfWithIndirectContentsArray({bool cyclic = false}) {
  return _wrapPdf([
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
    '<< /Type /Page /Parent 2 0 R /Contents 4 0 R '
        '/Resources << /Font << /F1 7 0 R >> >> >>',
    cyclic ? '[4 0 R]' : '[5 0 R 6 0 R]',
    _streamBody('', 'BT /F1 12 Tf (FirstPart) Tj ET'.codeUnits),
    _streamBody('', 'BT /F1 12 Tf (SecondPart) Tj ET'.codeUnits),
    '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
  ]);
}

/// One-page PDF whose page dict carries the given `/MediaBox` array
/// (#1769), e.g. a bare sign token such as `[ - 612 792 ]`.
Uint8List _buildPdfWithMediaBox(String mediaBox) {
  return _wrapPdf([
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
    '<< /Type /Page /Parent 2 0 R /MediaBox $mediaBox /Contents 4 0 R '
        '/Resources << /Font << /F1 5 0 R >> >> >>',
    _streamBody('', 'BT /F1 12 Tf (MediaBoxText) Tj ET'.codeUnits),
    '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
  ]);
}

/// One-page PDF whose page references a nonexistent `/Contents` object.
Uint8List _buildPdfWithMissingContents() {
  return _wrapPdf([
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
    '<< /Type /Page /Parent 2 0 R /Contents 99 0 R >>',
    _streamBody('', 'BT /F1 12 Tf (NeverSeen) Tj ET'.codeUnits),
    '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
  ]);
}

/// One-page PDF drawing CID codes with a Type0 font (#817): codes
/// 0001..0005 map to H,e,l,l,o via `bfchar` and 0010..0012 to W,X,Y via
/// `bfrange` in the `/ToUnicode` CMap (object 7, referenced only when
/// [withToUnicode] is true). Decoded byte-by-byte the codes would read
/// as NUL-laden garbage.
Uint8List _buildPdfWithCidText({required bool withToUnicode}) {
  const content =
      'BT /F1 24 Tf [<000100020003> 20 <00030005001000110012>] TJ ET';
  final cmap = <String>[
    '/CIDInit /ProcSet findresource begin',
    '12 dict begin',
    'begincmap',
    '/CIDSystemInfo',
    '<< /Registry (Adobe) /Ordering (UCS) /Supplement 0 >> def',
    '/CMapName /Adobe-Identity-UCS def',
    '/CMapType 2 def',
    '1 begincodespacerange',
    '<0000> <FFFF>',
    'endcodespacerange',
    '5 beginbfchar',
    '<0001> <0048>',
    '<0002> <0065>',
    '<0003> <006C>',
    '<0004> <006C>',
    '<0005> <006F>',
    'endbfchar',
    '1 beginbfrange',
    '<0010> <0012> <0057>',
    'endbfrange',
    'endcmap',
    'CMapName currentdict /CMap defineredef',
    'pop',
    'end',
    'end',
  ].join('\n');
  final fontBody = withToUnicode
      ? '<< /Type /Font /Subtype /Type0 /BaseFont /FakeCID '
            '/Encoding /Identity-H /DescendantFonts [6 0 R] '
            '/ToUnicode 7 0 R >>'
      : '<< /Type /Font /Subtype /Type0 /BaseFont /FakeCID '
            '/Encoding /Identity-H /DescendantFonts [6 0 R] >>';
  return _wrapPdf([
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
    '<< /Type /Page /Parent 2 0 R /Contents 4 0 R '
        '/Resources << /Font << /F1 5 0 R >> >> >>',
    _streamBody('', content.codeUnits),
    fontBody,
    '<< /Type /Font /Subtype /CIDFontType2 /BaseFont /FakeCID '
        '/CIDSystemInfo << /Registry (Adobe) /Ordering (Identity) '
        '/Supplement 0 >> /CIDToGIDMap /Identity >>',
    _streamBody('', cmap.codeUnits),
  ]);
}

/// One-page PDF whose `/Kids 7 0 R` is an indirect array object (#2316);
/// object 7 holds `[3 0 R]`.
Uint8List _buildPdfWithIndirectKids() {
  return _wrapPdf([
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids 7 0 R /Count 1 >>',
    '<< /Type /Page /Parent 2 0 R /Contents 4 0 R >>',
    _streamBody('', 'BT /F1 12 Tf (IndirectKidsText) Tj ET'.codeUnits),
    '<< >>',
    '<< >>',
    '[3 0 R]',
  ]);
}

/// One-page PDF with the catalog (1) and pages node (2) packed into a
/// FlateDecode object stream (6), qpdf-style (#2315). Objects 3-5 stay
/// literal; the classic trailer still declares `/Root 1 0 R`.
Uint8List _buildPdfWithObjStm() {
  const catalogBody = '<< /Type /Catalog /Pages 2 0 R >>';
  const pagesBody = '<< /Type /Pages /Kids [3 0 R] /Count 1 >>';
  final header = '1 0 2 ${catalogBody.length + 1} ';
  final plain = '$header$catalogBody $pagesBody';
  final compressed = const ZLibEncoder().encode(plain.codeUnits);
  // Objects 1-2 exist ONLY inside the ObjStm (6); emitting literal
  // placeholders for them would shadow the embedded ones.
  final bodies = <int, String>{
    3: '<< /Type /Page /Parent 2 0 R /Contents 4 0 R >>',
    4: _streamBody('', 'BT /F1 12 Tf (ObjStmText) Tj ET'.codeUnits),
    5: '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
    6: _streamBody(
      '/Type /ObjStm /N 2 /First ${header.length} /Filter /FlateDecode',
      compressed,
    ),
  };
  final buffer = StringBuffer('%PDF-1.5\n');
  bodies.forEach((objNum, body) {
    buffer.writeln('$objNum 0 obj');
    buffer.writeln(body);
    buffer.writeln('endobj');
  });
  buffer.writeln('trailer');
  buffer.writeln('<< /Root 1 0 R >>');
  buffer.writeln('startxref');
  buffer.writeln('0');
  buffer.writeln('%%EOF');
  return Uint8List.fromList(buffer.toString().codeUnits);
}

/// Like [_buildPdfWithObjStm] but with no classic trailer: `/Root` is
/// declared only in the dictionary of a literal `/Type /XRef` stream
/// object (7), exercising the xref-stream root lookup (#2315).
Uint8List _buildPdfWithObjStmAndXRefRoot() {
  const catalogBody = '<< /Type /Catalog /Pages 2 0 R >>';
  const pagesBody = '<< /Type /Pages /Kids [3 0 R] /Count 1 >>';
  final header = '1 0 2 ${catalogBody.length + 1} ';
  final plain = '$header$catalogBody $pagesBody';
  final compressed = const ZLibEncoder().encode(plain.codeUnits);
  // Objects 1-2 exist ONLY inside the ObjStm (6).
  final bodies = <int, String>{
    3: '<< /Type /Page /Parent 2 0 R /Contents 4 0 R >>',
    4: _streamBody('', 'BT /F1 12 Tf (XRefRootText) Tj ET'.codeUnits),
    5: '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
    6: _streamBody(
      '/Type /ObjStm /N 2 /First ${header.length} /Filter /FlateDecode',
      compressed,
    ),
    7: _streamBody('/Type /XRef /Size 8 /Root 1 0 R /W [1 4 2]', const [0, 0]),
  };
  final buffer = StringBuffer('%PDF-1.5\n');
  bodies.forEach((objNum, body) {
    buffer.writeln('$objNum 0 obj');
    buffer.writeln(body);
    buffer.writeln('endobj');
  });
  buffer.writeln('startxref');
  buffer.writeln('0');
  buffer.writeln('%%EOF');
  return Uint8List.fromList(buffer.toString().codeUnits);
}

/// Golden corpus fixture (#360): two pages where page 1 carries text and
/// page 2 paints a 1x1 gray image only, so per-page text/image status is
/// assertable.
Uint8List _buildPdfMixedScannedText() {
  return _wrapPdf([
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R 4 0 R] /Count 2 >>',
    '<< /Type /Page /Parent 2 0 R /Contents 5 0 R >>',
    '<< /Type /Page /Parent 2 0 R /Contents 6 0 R '
        '/Resources << /XObject << /Im1 7 0 R >> >> >>',
    _streamBody('', 'BT /F1 12 Tf 72 720 Td (TextPage) Tj ET'.codeUnits),
    _streamBody('', 'q 10 0 0 10 0 0 cm /Im1 Do Q'.codeUnits),
    _streamBody(
      '/Type /XObject /Subtype /Image /Width 1 /Height 1 '
      '/BitsPerComponent 8 /ColorSpace /DeviceGray',
      const [0x80],
    ),
  ]);
}

/// Golden corpus fixture (#360): literal objects behind a classic xref
/// table whose offsets are all wrong and whose `startxref` points nowhere.
/// The parser indexes objects by scanning, so every page must still resolve.
Uint8List _buildPdfWithBrokenXref() {
  final valid = _wrapPdf([
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R 5 0 R] /Count 2 >>',
    '<< /Type /Page /Parent 2 0 R /Contents 4 0 R >>',
    _streamBody('', 'BT /F1 12 Tf (BrokenXrefOne) Tj ET'.codeUnits),
    '<< /Type /Page /Parent 2 0 R /Contents 6 0 R >>',
    _streamBody('', 'BT /F1 12 Tf (BrokenXrefTwo) Tj ET'.codeUnits),
  ]);
  final corrupted = String.fromCharCodes(valid).replaceFirst(
    'trailer\n<< /Root 1 0 R >>\nstartxref\n0',
    'xref\n0 7\n0000000000 65535 f \n0000000017 00000 n \n'
    '0000009999 00000 n \n0000008888 00000 n \n0000007777 00000 n \n'
    '0000006666 00000 n \n0000005555 00000 n \n'
    'trailer\n<< /Root 1 0 R /Size 7 >>\nstartxref\n424242',
  );
  return Uint8List.fromList(corrupted.codeUnits);
}

/// One-page PDF whose `/Kids` lists an object that does not exist (#360);
/// `/Count` matches the resolvable pages so extraction still succeeds.
Uint8List _buildPdfWithMissingKidsEntry() {
  return _wrapPdf([
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R 99 0 R] /Count 1 >>',
    '<< /Type /Page /Parent 2 0 R /Contents 4 0 R >>',
    _streamBody('', 'BT /F1 12 Tf (ResolvablePage) Tj ET'.codeUnits),
  ]);
}

/// One-page PDF whose page tree declares `/Count 3` (#360): a short page
/// list must be a failure, not a silent success.
Uint8List _buildPdfWithPageCountMismatch() {
  return _wrapPdf([
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R] /Count 3 >>',
    '<< /Type /Page /Parent 2 0 R /Contents 4 0 R >>',
    _streamBody('', 'BT /F1 12 Tf (OnlyPage) Tj ET'.codeUnits),
  ]);
}

/// Two-page PDF whose page tree declares `/Count 1` (#360): over-collection
/// is a warning, not page loss.
Uint8List _buildPdfWithUndercount() {
  return _wrapPdf([
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R 5 0 R] /Count 1 >>',
    '<< /Type /Page /Parent 2 0 R /Contents 4 0 R >>',
    _streamBody('', 'BT /F1 12 Tf (UndercountOne) Tj ET'.codeUnits),
    '<< /Type /Page /Parent 2 0 R /Contents 6 0 R >>',
    _streamBody('', 'BT /F1 12 Tf (UndercountTwo) Tj ET'.codeUnits),
  ]);
}

/// One-page PDF whose page tree has no `/Count` at all (#360): extraction
/// succeeds with a warning because completeness cannot be verified.
Uint8List _buildPdfWithoutPageCount() {
  return _wrapPdf([
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R] >>',
    '<< /Type /Page /Parent 2 0 R /Contents 4 0 R >>',
    _streamBody('', 'BT /F1 12 Tf (NoCountText) Tj ET'.codeUnits),
  ]);
}

/// One-page PDF whose page tree declares `/Count 5 0 R` (#360, gate-2):
/// object 5 holds [declared]. The reference must be resolved through the
/// object graph instead of comparing the object number 5.
Uint8List _buildPdfWithIndirectPageCount(int declared) {
  return _wrapPdf([
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R] /Count 5 0 R >>',
    '<< /Type /Page /Parent 2 0 R /Contents 4 0 R >>',
    _streamBody('', 'BT /F1 12 Tf (IndirectCountPage) Tj ET'.codeUnits),
    '$declared',
  ]);
}

/// Like [_buildPdfWithIndirectPageCount] but `/Count` chains through two
/// objects: 5 -> 6 0 R, 6 -> 1 (#360).
Uint8List _buildPdfWithChainedPageCount() {
  return _wrapPdf([
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R] /Count 5 0 R >>',
    '<< /Type /Page /Parent 2 0 R /Contents 4 0 R >>',
    _streamBody('', 'BT /F1 12 Tf (ChainedCountPage) Tj ET'.codeUnits),
    '6 0 R',
    '1',
  ]);
}

/// One-page PDF whose page tree declares `/Count 9 0 R` but object 9 does
/// not exist (#360): the count is unverifiable, so extraction keeps the
/// pages and warns instead of rejecting a valid document.
Uint8List _buildPdfWithUnresolvedPageCount() {
  return _wrapPdf([
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R] /Count 9 0 R >>',
    '<< /Type /Page /Parent 2 0 R /Contents 4 0 R >>',
    _streamBody('', 'BT /F1 12 Tf (UnresolvedCountPage) Tj ET'.codeUnits),
  ]);
}

/// One-page CID PDF whose `/ToUnicode` CMap declares a maliciously huge
/// `bfrange` (`<00000000> <FFFFFFFF> <0041>`, ~4.3B entries) alongside the
/// real `bfchar` mappings used by the content (#2317). Extraction must
/// cap the expansion instead of iterating billions of times.
Uint8List _buildPdfWithHugeBfrange() =>
    _buildPdfWithBfrange('<00000000> <FFFFFFFF> <0041>');

/// Like [_buildPdfWithHugeBfrange] but the `bfrange` is reversed
/// (`<0012> <0010> ...`, i.e. last < first) (#1390): a malformed range that
/// must be skipped and logged, never expanded (its negative span used to
/// grow the expansion budget).
Uint8List _buildPdfWithReversedBfrange() =>
    _buildPdfWithBfrange('<0012> <0010> <0041>');

/// Captures [debugPrint] output for the current test and restores the
/// original printer when the test ends.
List<String> _captureDebugPrint() {
  final logs = <String>[];
  final original = debugPrint;
  debugPrint = (String? message, {int? wrapWidth}) {
    if (message != null) logs.add(message);
  };
  addTearDown(() => debugPrint = original);
  return logs;
}

Uint8List _buildPdfWithBfrange(String rangeLine) {
  const content = 'BT /F1 24 Tf [<00010002000300040005>] TJ ET';
  final cmap = <String>[
    '/CIDInit /ProcSet findresource begin',
    '12 dict begin',
    'begincmap',
    '1 begincodespacerange',
    '<0000> <FFFF>',
    'endcodespacerange',
    '5 beginbfchar',
    '<0001> <0048>',
    '<0002> <0065>',
    '<0003> <006C>',
    '<0004> <006C>',
    '<0005> <006F>',
    'endbfchar',
    '1 beginbfrange',
    rangeLine,
    'endbfrange',
    'endcmap',
    'end',
    'end',
  ].join('\n');
  return _wrapPdf([
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
    '<< /Type /Page /Parent 2 0 R /Contents 4 0 R '
        '/Resources << /Font << /F1 5 0 R >> >> >>',
    _streamBody('', content.codeUnits),
    '<< /Type /Font /Subtype /Type0 /BaseFont /FakeCID '
        '/Encoding /Identity-H /DescendantFonts [6 0 R] '
        '/ToUnicode 7 0 R >>',
    '<< /Type /Font /Subtype /CIDFontType2 /BaseFont /FakeCID '
        '/CIDSystemInfo << /Registry (Adobe) /Ordering (Identity) '
        '/Supplement 0 >> /CIDToGIDMap /Identity >>',
    _streamBody('', cmap.codeUnits),
  ]);
}

/// Page mixing simple-font text with unmapped Type0 CID text (#817): the
/// simple text must survive, the CID bytes must be dropped (no NULs), and
/// the result must be flagged.
Uint8List _buildPdfWithMixedSimpleAndUnmappedCidText() {
  const content = 'BT /F1 12 Tf (RealText) Tj ET BT /F2 24 Tf <00010002> Tj ET';
  return _wrapPdf([
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
    '<< /Type /Page /Parent 2 0 R /Contents 4 0 R '
        '/Resources << /Font << /F1 5 0 R /F2 6 0 R >> >> >>',
    _streamBody('', content.codeUnits),
    '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
    '<< /Type /Font /Subtype /Type0 /BaseFont /FakeCID '
        '/Encoding /Identity-H /DescendantFonts [7 0 R] >>',
    '<< /Type /Font /Subtype /CIDFontType2 /BaseFont /FakeCID '
        '/CIDSystemInfo << /Registry (Adobe) /Ordering (Identity) '
        '/Supplement 0 >> /CIDToGIDMap /Identity >>',
  ]);
}

/// One-page PDF whose `/Pages` node references its kids indirectly via
/// `/Kids 8 0 R`, where object 8 is the array `[3 0 R]` (#1522).
Uint8List _buildPdfWithIndirectKidsAndFont() {
  return _wrapPdf([
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids 8 0 R /Count 1 >>',
    '<< /Type /Page /Parent 2 0 R /Contents 4 0 R '
        '/Resources << /Font << /F1 5 0 R >> >> >>',
    _streamBody('', 'BT /F1 12 Tf (HelloIndirectKids) Tj ET'.codeUnits),
    '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
    '<< >>',
    '<< >>',
    '[3 0 R]',
  ]);
}

/// PDF whose page tree is a chain of [depth] `/Pages` nodes, each listing
/// the next node twice in `/Kids`. Without a visited set the single leaf
/// page would be extracted 2^depth times (#1631).
Uint8List _buildPdfWithRepeatedPages({int depth = 20}) {
  final bodies = <String>[
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R 3 0 R] /Count 1 >>',
  ];
  for (var i = 0; i < depth; i++) {
    final nextNum = 4 + i;
    bodies.add('<< /Type /Pages /Kids [$nextNum 0 R $nextNum 0 R] /Count 1 >>');
  }
  final pageNum = 3 + depth;
  final contentNum = pageNum + 1;
  final fontNum = contentNum + 1;
  bodies.add(
    '<< /Type /Page /Parent 2 0 R /Contents $contentNum 0 R '
    '/Resources << /Font << /F1 $fontNum 0 R >> >> >>',
  );
  bodies.add(
    _streamBody('', 'BT /F1 12 Tf (RepeatedPagesText) Tj ET'.codeUnits),
  );
  bodies.add('<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>');
  return _wrapPdf(bodies);
}

/// Header plus a flood of `1 0 obj` markers and no `endobj` at all: the
/// old per-marker `indexOf('endobj')` restart made this quadratic (#1632).
Uint8List _buildPdfWithManyUnterminatedObjects({int markers = 50000}) {
  final buffer = StringBuffer('%PDF-1.4\n')..write('1 0 obj\n' * markers);
  return Uint8List.fromList(buffer.toString().codeUnits);
}

/// PDF whose catalog (1), pages node (2) and page (3) live only inside
/// the Flate-compressed object stream in object 5; the content stream
/// (4) and font (6) are top-level, and object 7 is an xref stream whose
/// dictionary carries `/Root 1 0 R` (no classic `trailer`) (#1294).
Uint8List _buildPdfWithObjectStreams() {
  const containedBodies = <String>[
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
    '<< /Type /Page /Parent 2 0 R /Contents 4 0 R '
        '/Resources << /Font << /F1 6 0 R >> >> >>',
  ];
  final offset1 = containedBodies[0].length + 1;
  final offset2 = offset1 + containedBodies[1].length + 1;
  final header = '1 0 2 $offset1 3 $offset2';
  final first = header.length + 1;
  final decoded = '$header\n${containedBodies.join('\n')}';
  final compressed = const ZLibEncoder().encode(decoded.codeUnits);
  const content = 'BT /F1 12 Tf (ObjectStreamText) Tj ET';

  final parts = <int>[];
  void addStr(String s) => parts.addAll(s.codeUnits);

  addStr('%PDF-1.5\n');
  addStr('4 0 obj\n<< /Length ${content.length} >>\nstream\n$content\n');
  addStr('endstream\nendobj\n');
  addStr(
    '5 0 obj\n<< /Type /ObjStm /N 3 /First $first '
    '/Length ${compressed.length} /Filter /FlateDecode >>\nstream\n',
  );
  parts.addAll(compressed);
  addStr('\nendstream\nendobj\n');
  addStr('6 0 obj\n<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>\n');
  addStr('endobj\n');
  addStr(
    '7 0 obj\n<< /Type /XRef /Size 8 /Root 1 0 R /Length 0 >>\nstream\n\n',
  );
  addStr('endstream\nendobj\n');
  addStr('startxref\n0\n%%EOF\n');
  return Uint8List.fromList(parts);
}

/// One-page PDF with a simple font whose `/Encoding` entry is
/// [encodingEntry] (e.g. `/Encoding /MacRomanEncoding`) and whose content
/// shows [stringBytes] as a literal string (#1972).
Uint8List _buildPdfWithSimpleFontEncoding({
  required String encodingEntry,
  required List<int> stringBytes,
}) {
  final content = 'BT /F1 12 Tf (${String.fromCharCodes(stringBytes)}) Tj ET';
  return _wrapPdf([
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
    '<< /Type /Page /Parent 2 0 R /Contents 4 0 R '
        '/Resources << /Font << /F1 5 0 R >> >> >>',
    _streamBody('', content.codeUnits),
    '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica $encodingEntry >>',
  ]);
}

/// One-page PDF with a 1/2-byte codespace CMap whose content is
/// `<01FF02>`: 0x01 and 0x02 map to A and B while 0xFF is unmapped. The
/// skip after the unmapped code must not swallow the trailing 0x02 (#1973).
Uint8List _buildPdfWithMixedCodespaceCidText() {
  const content = 'BT /F1 24 Tf [<01FF02>] TJ ET';
  final cmap = <String>[
    '/CIDInit /ProcSet findresource begin',
    '12 dict begin',
    'begincmap',
    '2 begincodespacerange',
    '<00> <7F>',
    '<8000> <FFFF>',
    'endcodespacerange',
    '2 beginbfchar',
    '<01> <0041>',
    '<02> <0042>',
    'endbfchar',
    'endcmap',
    'end',
    'end',
  ].join('\n');
  return _wrapPdf([
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
    '<< /Type /Page /Parent 2 0 R /Contents 4 0 R '
        '/Resources << /Font << /F1 5 0 R >> >> >>',
    _streamBody('', content.codeUnits),
    '<< /Type /Font /Subtype /Type0 /BaseFont /FakeCID '
        '/Encoding /Identity-H /DescendantFonts [6 0 R] /ToUnicode 7 0 R >>',
    '<< /Type /Font /Subtype /CIDFontType2 /BaseFont /FakeCID '
        '/CIDSystemInfo << /Registry (Adobe) /Ordering (Identity) '
        '/Supplement 0 >> /CIDToGIDMap /Identity >>',
    _streamBody('', cmap.codeUnits),
  ]);
}

/// TIFF predictor 2 pre-encoding (horizontal differencing), the inverse of
/// the decoder's in-place reconstruction (#1974).
List<int> _tiffPredictEncode(List<int> bytes) {
  final out = List<int>.from(bytes);
  for (var i = out.length - 1; i >= 1; i--) {
    out[i] = (out[i] - out[i - 1]) & 0xFF;
  }
  return out;
}

/// A valid, deliberately uncompressed LZW stream: every byte is emitted as
/// its own 9-bit literal code preceded by a clear code, so the decoder's
/// table never grows and the code width stays 9 bits (#1974).
List<int> _lzwEncodeLiteral(List<int> bytes) {
  final codes = <int>[];
  for (final byte in bytes) {
    codes
      ..add(256) // clear
      ..add(byte);
  }
  codes.add(257); // EOD
  final out = <int>[];
  var buffer = 0;
  var bitCount = 0;
  for (final code in codes) {
    buffer = (buffer << 9) | code;
    bitCount += 9;
    while (bitCount >= 8) {
      bitCount -= 8;
      out.add((buffer >> bitCount) & 0xFF);
    }
    buffer &= (1 << bitCount) - 1;
  }
  if (bitCount > 0) out.add((buffer << (8 - bitCount)) & 0xFF);
  return out;
}

/// One-page PDF whose simple font `/Encoding` is the indirect object 6
/// with body [encodingObject] (e.g. `<< /Differences [65 /B] >>`), so the
/// indirect-dictionary path and the missing-object warning are exercised
/// (#1975).
Uint8List _buildPdfWithIndirectEncoding(String encodingObject) {
  return _wrapPdf([
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
    '<< /Type /Page /Parent 2 0 R /Contents 4 0 R '
        '/Resources << /Font << /F1 5 0 R >> >> >>',
    _streamBody('', 'BT /F1 12 Tf (A) Tj ET'.codeUnits),
    '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica '
        '/Encoding 6 0 R >>',
    encodingObject,
  ]);
}

/// One-page PDF with a simple font whose `/ToUnicode` CMap maps only code
/// 0x41 to `X`; the content `(AB)` therefore decodes `A` through the CMap
/// and `B` through the base/default byte table (#1972).
Uint8List _buildPdfWithSimpleFontPartialToUnicode() {
  final cmap = <String>[
    '/CIDInit /ProcSet findresource begin',
    '12 dict begin',
    'begincmap',
    '1 begincodespacerange',
    '<00> <FF>',
    'endcodespacerange',
    '1 beginbfchar',
    '<41> <0058>',
    'endbfchar',
    'endcmap',
    'end',
    'end',
  ].join('\n');
  return _wrapPdf([
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
    '<< /Type /Page /Parent 2 0 R /Contents 4 0 R '
        '/Resources << /Font << /F1 5 0 R >> >> >>',
    _streamBody('', 'BT /F1 12 Tf (AB) Tj ET'.codeUnits),
    '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica '
        '/ToUnicode 6 0 R >>',
    _streamBody('', cmap.codeUnits),
  ]);
}

/// One-page PDF whose simple font has `/Encoding << /Differences 7 0 R >>`:
/// object 7 is the array `[65 /B]`, mapping code 65 to glyph `B` (#1975).
Uint8List _buildPdfWithIndirectDifferences() {
  return _wrapPdf([
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
    '<< /Type /Page /Parent 2 0 R /Contents 4 0 R '
        '/Resources << /Font << /F1 5 0 R >> >> >>',
    _streamBody('', 'BT /F1 12 Tf (A) Tj ET'.codeUnits),
    '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica '
        '/Encoding << /Differences 7 0 R >> >>',
    '<< >>',
    '[65 /B]',
  ]);
}

/// One-page PDF declaring encryption via `/Encrypt 6 0 R` in its trailer,
/// with ciphertext-like content bytes (#1087).
Uint8List _buildEncryptedPdf() {
  final buffer = StringBuffer('%PDF-1.4\n');
  final bodies = <String>[
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
    '<< /Type /Page /Parent 2 0 R /Contents 4 0 R '
        '/Resources << /Font << /F1 5 0 R >> >> >>',
    // Ciphertext stand-in: undecodable as a content stream.
    _streamBody('', const [0x9A, 0x3F, 0x77, 0x01, 0xC4, 0x55, 0x08, 0xEE]),
    '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
    '<< /Filter /Standard /V 4 /R 4 /Length 128 '
        '/CF << /StdCF << /AuthEvent /DocOpen /CFM /AESV2 /Length 16 >> >> '
        '/StmF /StdCF /StrF /StdCF /P -3904 '
        '/O <00112233445566778899aabbccddeeff00112233445566778899aabbccddeeff> '
        '/U <ffeeddccbbaa99887766554433221100ffeeddccbbaa99887766554433221100> >>',
  ];
  for (var i = 0; i < bodies.length; i++) {
    buffer.writeln('${i + 1} 0 obj');
    buffer.writeln(bodies[i]);
    buffer.writeln('endobj');
  }
  buffer.writeln('trailer');
  buffer.writeln(
    '<< /Size 7 /Root 1 0 R /Encrypt 6 0 R '
    '/ID [<abababababababababababababababab>'
    '<abababababababababababababababab>] >>',
  );
  buffer.writeln('startxref');
  buffer.writeln('0');
  buffer.writeln('%%EOF');
  return Uint8List.fromList(buffer.toString().codeUnits);
}

/// One-page PDF whose xref-stream dictionary carries `/Encrypt` instead
/// of a classic trailer entry (#1087). The classic trailer emitted by
/// `_wrapPdf` deliberately omits it.
Uint8List _buildPdfWithXrefEncrypt() {
  return _wrapPdf([
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
    '<< /Type /Page /Parent 2 0 R /Contents 4 0 R >>',
    _streamBody('', 'BT (NeverReadable) Tj ET'.codeUnits),
    '<< /Type /XRef /Size 6 /Root 1 0 R /Encrypt 6 0 R /W [1 4 2] '
        '/Length 4 >>\nstream\nabcd\nendstream',
    '<< /Filter /Standard /V 2 /R 3 /Length 128 /P -3904 >>',
  ]);
}

/// One-page PDF with [content] as its content stream. [catalogPrefix] and
/// [pagePrefix] are inserted into the catalog / page dictionaries after the
/// type entry, so a lexer that truncates on a substring inside them drops
/// the keys that follow (`/Pages`, `/Parent`, `/Contents`, ...).
Uint8List _buildPdfWithPrefixedContent(
  String content, {
  String catalogPrefix = '',
  String pagePrefix = '',
}) {
  return _wrapPdf([
    '<< /Type /Catalog $catalogPrefix /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
    '<< /Type /Page $pagePrefix /Parent 2 0 R /Contents 4 0 R '
        '/Resources << /Font << /F1 5 0 R >> >> >>',
    _streamBody('', content.codeUnits),
    '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
  ]);
}

/// One-page PDF whose content stream object carries a `/Title` literal
/// string containing `stream` before its real `/Length` (and `/Filter`
/// when [flate] is set). A dictionary split on the first `stream` substring
/// loses those entries and cannot decode the payload.
Uint8List _buildPdfWithTitledStream(String content, {bool flate = false}) {
  final payload = flate
      ? const ZLibEncoder().encode(content.codeUnits)
      : content.codeUnits;
  final filter = flate ? '/Filter /FlateDecode ' : '';
  final streamText = String.fromCharCodes(payload);
  return _wrapPdf([
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
    '<< /Type /Page /Parent 2 0 R /Contents 4 0 R '
        '/Resources << /Font << /F1 5 0 R >> >> >>',
    '<< /Title (live stream) $filter/Length ${payload.length} >>\n'
        'stream\n$streamText\nendstream',
    '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
  ]);
}

/// One-page PDF whose `/Contents` points at an object holding a
/// [depth]-deep nested array (`[[[...]]]`), used to prove the value parser
/// reports a parse failure instead of overflowing the stack (#1517).
Uint8List _buildPdfWithDeepContents(int depth) {
  final deep = '${'[' * depth}${']' * depth}';
  return _wrapPdf([
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
    '<< /Type /Page /Parent 2 0 R /Contents 4 0 R >>',
    deep,
  ]);
}
