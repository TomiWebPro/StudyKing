import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/extraction/pdf_extractor.dart';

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
Uint8List _buildPdfWithImage({
  required String resourcesMode,
  required List<int> imageStreamBytes,
  String imageDictExtra = '',
  int width = 1,
  int height = 1,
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
  final content = 'BT /F1 12 Tf (HelloImageText) Tj ET';
  return _wrapPdf([
    '<< /Type /Catalog /Pages 2 0 R >>',
    pagesBody,
    pageBody,
    _streamBody('', content.codeUnits),
    '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
    '<< >>',
    _streamBody(
      '/Type /XObject /Subtype /Image /Width $width /Height $height '
      '/ColorSpace /DeviceRGB /BitsPerComponent 8 $imageDictExtra',
      imageStreamBytes,
    ),
    resourcesMode == 'indirect' ? '<< /XObject 9 0 R >>' : '<< >>',
    resourcesMode == 'indirect' ? '<< /img_1 7 0 R >>' : '<< >>',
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

      test('extracts text from TJ arrays', () async {
        final pdf = _buildPdfWithTjArray('Hello', 'World');
        final result = await extractor.extractFromBytes(pdf);
        expect(result.isSuccess, isTrue);
        final data = result.fold((d) => d, (_) => null);
        expect(data!.text, contains('Hello'));
        expect(data.text, contains('World'));
      });

      test('reports no_text_found as failure for image-only PDF', () async {
        // Content stream with no text-showing operators -> scanned-like PDF.
        final bytes = _buildPdfWithoutText();
        final result = await extractor.extractFromBytes(bytes);
        expect(result.isFailure, isTrue);
        expect(result.fold((_) => '', (e) => e), contains('no_text_found'));
      });

      test('reports extraction_failed for non-PDF bytes', () async {
        final bytes = Uint8List.fromList('just some plain text'.codeUnits);
        final result = await extractor.extractFromBytes(bytes);
        expect(result.isFailure, isTrue);
        expect(result.fold((_) => '', (e) => e), contains('extraction_failed'));
      });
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
        expect(result.fold((_) => '', (e) => e), contains('no_text_found'));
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
          expect(
            result.fold((_) => '', (e) => e),
            contains('extraction_failed'),
          );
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
          expect(result.fold((_) => '', (e) => e), contains('no_text_found'));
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
        expect(result.fold((_) => '', (e) => e), contains('no_text_found'));
      });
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
