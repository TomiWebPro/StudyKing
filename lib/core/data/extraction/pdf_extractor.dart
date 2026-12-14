import 'dart:io';
import 'dart:typed_data';

import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';

/// Page-level extraction metadata for a single PDF page.
class PdfPageText {
  final int pageNumber;
  final String text;
  final int charCount;

  const PdfPageText({
    required this.pageNumber,
    required this.text,
    required this.charCount,
  });
}

/// A single image (figure, chart, diagram) extracted from a PDF page.
///
/// Created when the page's `/Resources /XObject` contains an image XObject
/// (`/Subtype /Image`). The image bytes are the decoded pixel data; for
/// `DCTDecode` (JPEG) streams the bytes are the raw JPEG file and for
/// `FlateDecode` streams they are decompressed via zlib.
class PdfPageImage {
  final int pageNumber;
  final Uint8List bytes;
  final int width;
  final int height;
  final int bitsPerComponent;
  final String colorSpace;
  final String? filter;
  final String? name;

  PdfPageImage({
    required this.pageNumber,
    required this.bytes,
    this.width = 0,
    this.height = 0,
    this.bitsPerComponent = 0,
    this.colorSpace = 'Unknown',
    this.filter,
    this.name,
  });
}

/// Result of extracting text from a PDF document.
class PdfExtractionResult {
  final String text;
  final int? pageCount;
  final String extractionMethod;

  /// Per-page text with metadata. `null` when page tracking was not performed.
  final List<PdfPageText>? pages;

  /// Images (figures, charts, diagrams) found on pages. `null` when image
  /// extraction was not performed; an empty list when the document had no
  /// images.
  final List<PdfPageImage>? images;

  const PdfExtractionResult({
    required this.text,
    this.pageCount,
    required this.extractionMethod,
    this.pages,
    this.images,
  });
}

/// A PDF text extractor that parses the PDF object structure properly instead
/// of scanning raw bytes with a regex.
///
/// It resolves the document catalog, walks the page tree, decompresses
/// content streams (FlateDecode via the native zlib filter, output-capped),
/// and extracts text from the text-showing operators (`Tj` / `TJ`).
/// Per-page boundaries are tracked and
/// only one page's decompressed content is held in memory at a time (chunked
/// reading) so large documents do not need to be fully decoded up-front.
///
/// Scanned/image-only PDFs cannot yield text here (no OCR engine is bundled),
/// so extraction reports `no_text_found` as a [Result.failure] rather than
/// crashing or silently returning garbage.
class PdfExtractor {
  static final Logger _logger = const Logger('PdfExtractor');

  /// Hard ceiling for one decoded content (or form) stream. Streams that
  /// inflate past this are skipped instead of being materialized, which
  /// bounds memory against decompression bombs in untrusted PDFs.
  static const int maxDecodedContentStreamBytes = 16 * 1024 * 1024;

  /// Hard ceiling for one decoded image stream. When an image declares
  /// its dimensions, the tighter dimension-derived size applies instead.
  static const int maxDecodedImageStreamBytes = 64 * 1024 * 1024;

  /// Ceiling on the total decoded image bytes retained for one document.
  static const int maxRetainedImageBytesPerDocument = 128 * 1024 * 1024;

  /// PDF readers are expected to locate the `%PDF-` header within the
  /// first 1024 bytes (ISO 32000-1 §7.5.2); leading BOM/preamble bytes
  /// before it are tolerated.
  static const int _headerSearchWindowBytes = 1024;

  Future<Result<PdfExtractionResult>> extractFromFile(String filePath) async {
    final file = File(filePath);
    if (!file.existsSync()) {
      _logger.w('PDF file not found: $filePath');
      return Result.success(
        const PdfExtractionResult(text: '', extractionMethod: 'file_not_found'),
      );
    }
    try {
      final bytes = await file.readAsBytes();
      return await extractFromBytes(bytes);
    } catch (e, st) {
      _logger.w('Failed to read PDF file: $filePath', e, st);
      return Result.failure('Failed to read PDF file: $e');
    }
  }

  Future<Result<PdfExtractionResult>> extractFromBytes(Uint8List bytes) async {
    if (bytes.isEmpty) {
      return Result.success(
        const PdfExtractionResult(text: '', extractionMethod: 'empty_content'),
      );
    }

    try {
      final headerOffset = _findPdfHeaderOffset(bytes);
      if (headerOffset == -1) {
        _logger.w(
          'Input is not a PDF document (no %PDF- header in first '
          '$_headerSearchWindowBytes bytes)',
        );
        return Result.failure('extraction_failed: not a PDF document');
      }

      final bodyBytes = headerOffset == 0 ? bytes : bytes.sublist(headerOffset);
      final parser = _PdfParser(bodyBytes);
      final parsed = parser.parse();

      if (parsed.text.trim().isEmpty) {
        _logger.w(
          'No extractable text found in PDF (likely scanned/image-only)',
        );
        return Result.failure(
          'no_text_found: no extractable text; OCR not available',
        );
      }

      return Result.success(
        PdfExtractionResult(
          text: parsed.text,
          pageCount: parsed.pageCount,
          extractionMethod: 'pdf_text_extracted',
          pages: parsed.pages,
          images: parsed.images,
        ),
      );
    } catch (e, st) {
      _logger.w('PDF text extraction failed', e, st);
      return Result.failure('extraction_failed: $e');
    }
  }
}

class _ParsedPdf {
  final String text;
  final int? pageCount;
  final List<PdfPageText> pages;
  final List<PdfPageImage> images;

  _ParsedPdf(this.text, this.pageCount, this.pages, this.images);
}

/// Minimal but correct PDF object parser tailored to text extraction.
class _PdfParser {
  final Uint8List bytes;
  late final String _src;

  _PdfParser(this.bytes) {
    // latin1 mapping keeps a 1:1 correspondence between string indices and
    // byte offsets, which lets us slice bytes precisely from string matches.
    _src = String.fromCharCodes(bytes);
  }

  final Map<int, _PdfObject> _objects = {};

  /// Total decoded image bytes retained so far for this document;
  /// guarded against [PdfExtractor.maxRetainedImageBytesPerDocument].
  int _retainedImageBytes = 0;

  _ParsedPdf parse() {
    _indexObjects();
    final root = _findRoot();
    if (root == null) {
      throw const PdfParseException(
        'Could not locate document catalog (/Root)',
      );
    }

    final catalogObj = _objects[root];
    if (catalogObj == null) {
      throw PdfParseException('Catalog object $root is missing');
    }
    final catalog = _parseDict(catalogObj.dict);
    final pagesNum = catalog['/Pages'];
    if (pagesNum is! int) {
      throw const PdfParseException('Catalog has no /Pages reference');
    }
    final pagesObj = _objects[pagesNum];
    if (pagesObj == null) {
      throw PdfParseException('Pages object $pagesNum is missing');
    }
    final pagesNode = _parseDict(pagesObj.dict);

    final pageTexts = <PdfPageText>[];
    final pageImages = <PdfPageImage>[];
    _collectPages(pagesNode, pageTexts, pageImages, 0, null);

    final buffer = StringBuffer();
    for (var i = 0; i < pageTexts.length; i++) {
      if (i > 0) buffer.writeln();
      buffer.write(pageTexts[i].text);
    }

    return _ParsedPdf(
      buffer.toString().trim(),
      pageTexts.isNotEmpty ? pageTexts.length : null,
      pageTexts,
      pageImages,
    );
  }

  /// Indexes indirect objects sequentially, skipping stream payloads so
  /// text like `2 0 obj` or `endobj` inside a stream cannot corrupt the
  /// object map. Matches that fall inside a skipped payload (before
  /// [skipUntil]) are ignored.
  void _indexObjects() {
    final re = RegExp(r'(\d+)\s+(\d+)\s+obj(?![\w])');
    var skipUntil = 0;
    for (final m in re.allMatches(_src)) {
      if (m.start < skipUntil) continue;
      final num = int.parse(m.group(1)!);
      final span = _scanObjectBody(m.end);
      if (span == null) break;
      _objects[num] = _PdfObject(num, _src.substring(m.end, span.bodyEnd));
      skipUntil = span.nextPos;
    }
  }

  /// Finds the end of the object body starting at [bodyStart], hopping
  /// over a `stream` payload (by declared `/Length` when available,
  /// otherwise to `endstream`) before looking for `endobj`. Returns
  /// `null` for a truncated object with no terminating `endobj`.
  ({int bodyEnd, int nextPos})? _scanObjectBody(int bodyStart) {
    var searchFrom = bodyStart;
    while (true) {
      final streamIdx = _src.indexOf('stream', searchFrom);
      final endObjIdx = _src.indexOf('endobj', bodyStart);
      if (streamIdx == -1 || (endObjIdx != -1 && streamIdx > endObjIdx)) {
        if (endObjIdx == -1) return null;
        return (bodyEnd: endObjIdx, nextPos: endObjIdx + 'endobj'.length);
      }
      // The `stream` keyword must be followed by an EOL; a `stream`
      // substring elsewhere (e.g. inside a dictionary string) is not
      // the keyword, so keep scanning after it.
      final afterStream = streamIdx + 'stream'.length;
      if (afterStream < _src.length &&
          _src[afterStream] != '\r' &&
          _src[afterStream] != '\n') {
        searchFrom = afterStream;
        continue;
      }
      final dataStart = _streamDataStart(streamIdx);
      final declared = _declaredStreamLength(bodyStart, streamIdx);
      final int searchEndFrom;
      if (declared != null &&
          declared >= 0 &&
          dataStart + declared <= _src.length) {
        searchEndFrom = dataStart + declared;
      } else {
        final endstreamIdx = _src.indexOf('endstream', dataStart);
        if (endstreamIdx == -1) {
          final endObj = _src.indexOf('endobj', dataStart);
          if (endObj == -1) return null;
          return (bodyEnd: endObj, nextPos: endObj + 'endobj'.length);
        }
        searchEndFrom = endstreamIdx + 'endstream'.length;
      }
      final objEnd = _src.indexOf('endobj', searchEndFrom);
      if (objEnd == -1) return null;
      return (bodyEnd: objEnd, nextPos: objEnd + 'endobj'.length);
    }
  }

  /// Index just past the `stream` keyword at [streamIdx] and its
  /// single trailing EOL (CRLF counts as one).
  int _streamDataStart(int streamIdx) {
    var i = streamIdx + 'stream'.length;
    if (i < _src.length && (_src[i] == '\r' || _src[i] == '\n')) {
      final wasCr = _src[i] == '\r';
      i++;
      if (wasCr && i < _src.length && _src[i] == '\n') i++;
    }
    return i;
  }

  /// Direct (non-indirect) `/Length` declared between [from] and [to];
  /// the trailing negative lookahead rejects `/Length 5 0 R`.
  int? _declaredStreamLength(int from, int to) {
    final m = RegExp(
      r'/Length\s+(\d+)(?!\s+\d+\s+R)',
    ).firstMatch(_src.substring(from, to));
    return m == null ? null : int.tryParse(m.group(1)!);
  }

  int? _findRoot() {
    final trailerIdx = _src.lastIndexOf('trailer');
    if (trailerIdx != -1) {
      final startxrefIdx = _src.indexOf('startxref', trailerIdx);
      final sliceEnd = startxrefIdx != -1 ? startxrefIdx : _src.length;
      final slice = _src.substring(trailerIdx, sliceEnd);
      final rootRef = _refIn(slice, '/Root');
      if (rootRef != null) return rootRef;
    }
    // Fallback: scan for an object that declares itself the catalog.
    for (final obj in _objects.values) {
      if (_hasType(obj.dict, 'Catalog')) {
        final pages = _refIn(obj.dict, '/Pages');
        if (pages != null) return obj.num;
      }
    }
    return null;
  }

  void _collectPages(
    Map<String, dynamic> pagesNode,
    List<PdfPageText> out,
    List<PdfPageImage> imagesOut,
    int depth,
    dynamic inheritedResources,
  ) {
    if (depth > 64) {
      // Guard against malformed cyclic page trees.
      throw const PdfParseException('Page tree too deep (possible cycle)');
    }
    // /Resources is inheritable: a /Pages node (or the page itself) may
    // supply it for descendants. Page-level entries win on conflicts.
    final currentInherited = _mergeResources(
      inheritedResources,
      pagesNode['/Resources'],
    );
    final kidsRaw = pagesNode['/Kids'];
    final kids = kidsRaw is List
        ? kidsRaw.whereType<int>().toList()
        : const <int>[];
    if (kids.isEmpty) return;

    for (final kidNum in kids) {
      final kidObj = _objects[kidNum];
      if (kidObj == null) continue;
      if (_hasType(kidObj.dict, 'Page')) {
        final pageNumber = out.length + 1;
        final pageDict = _parseDict(kidObj.dict);
        final effectiveResources = _mergeResources(
          currentInherited,
          pageDict['/Resources'],
        );
        final text = _extractPageText(kidObj, effectiveResources);
        out.add(
          PdfPageText(
            pageNumber: pageNumber,
            text: text,
            charCount: text.length,
          ),
        );
        imagesOut.addAll(_extractPageImages(effectiveResources, pageNumber));
      } else if (_hasType(kidObj.dict, 'Pages')) {
        final childNode = _parseDict(kidObj.dict);
        _collectPages(childNode, out, imagesOut, depth + 1, currentInherited);
      }
    }
  }

  // --- Image (figure/chart) extraction for vision-solidification ---

  /// Finds image XObjects declared in a page's effective (possibly
  /// inherited or indirect) `/Resources /XObject` and decodes each into a
  /// [PdfPageImage]. Images nested inside Form XObjects are followed too.
  List<PdfPageImage> _extractPageImages(dynamic resources, int pageNumber) {
    final result = <PdfPageImage>[];
    _collectImages(resources, pageNumber, <int>{}, 0, result);
    return result;
  }

  void _collectImages(
    dynamic resources,
    int pageNumber,
    Set<int> visitedForms,
    int depth,
    List<PdfPageImage> out,
  ) {
    if (depth > 20) {
      PdfExtractor._logger.w(
        'Form XObject nesting too deep while collecting page $pageNumber images; stopping',
      );
      return;
    }
    final xobjects = _xObjectMap(resources);
    if (xobjects == null) return;

    for (final entry in xobjects.entries) {
      final ref = entry.value;
      if (ref is! int) continue;
      final name = entry.key.startsWith('/')
          ? entry.key.substring(1)
          : entry.key;
      final obj = _objects[ref];
      if (obj == null) continue;
      final parsed = _parseDict(obj.dict);
      final subtype = _nameValue(parsed['/Subtype']);

      if (subtype == 'Image') {
        final image = _decodeImage(obj, pageNumber, name);
        if (image == null) continue;
        if (_retainedImageBytes + image.bytes.length >
            PdfExtractor.maxRetainedImageBytesPerDocument) {
          PdfExtractor._logger.w(
            'Skipping image $name on page $pageNumber: retaining it would '
            'exceed the per-document image byte cap '
            '(${PdfExtractor.maxRetainedImageBytesPerDocument})',
          );
          continue;
        }
        _retainedImageBytes += image.bytes.length;
        out.add(image);
      } else if (subtype == 'Form') {
        if (!visitedForms.add(ref)) continue;
        try {
          final formResources = _mergeResources(
            resources,
            parsed['/Resources'],
          );
          _collectImages(
            formResources,
            pageNumber,
            visitedForms,
            depth + 1,
            out,
          );
        } finally {
          visitedForms.remove(ref);
        }
      }
    }
  }

  static int? _getInt(String dict, String key) {
    final m = RegExp('${RegExp.escape(key)}\\s+(\\d+)').firstMatch(dict);
    return m != null ? int.tryParse(m.group(1)!) : null;
  }

  static String? _getName(String dict, String key) {
    final m = RegExp(
      '${RegExp.escape(key)}\\s*/([^\\s\\(\\)<>\\[\\]\\{}/%]+)',
    ).firstMatch(dict);
    if (m == null) return null;
    return _decodePdfName(m.group(1)!);
  }

  /// Decodes `#xx` hex escapes in a PDF name (without the leading `/`).
  static String _decodePdfName(String raw) {
    final buf = StringBuffer();
    var i = 0;
    while (i < raw.length) {
      if (raw[i] == '#' && i + 2 < raw.length) {
        final code = int.tryParse(raw.substring(i + 1, i + 3), radix: 16);
        if (code != null) {
          buf.writeCharCode(code);
          i += 3;
          continue;
        }
      }
      buf.write(raw[i]);
      i++;
    }
    return buf.toString();
  }

  /// Normalises a parsed PDF name value (`/Image`) to its bare name.
  static String? _nameValue(dynamic value) {
    if (value is String && value.startsWith('/')) {
      return value.substring(1);
    }
    return null;
  }

  /// Decodes an image XObject's stream bytes into raw pixel data.
  ///
  /// Applies the declared filter chain (single name or array) in order,
  /// honouring `/DecodeParms` predictors. `DCTDecode` (JPEG) bytes are
  /// kept as-is once any preceding filters have been applied. When any
  /// filter is unsupported or decoding fails the image is skipped
  /// (returns `null`) rather than returning undecoded bytes as pixels.
  PdfPageImage? _decodeImage(_PdfObject imageObj, int pageNumber, String name) {
    final dict = imageObj.dict;
    final parsed = _parseDict(dict);

    final width = _intValue(parsed['/Width']) ?? _getInt(dict, '/Width');
    final height = _intValue(parsed['/Height']) ?? _getInt(dict, '/Height');
    final bitsPerComponent =
        _intValue(parsed['/BitsPerComponent']) ??
        _getInt(dict, '/BitsPerComponent');
    var colorSpace = _nameValue(parsed['/ColorSpace']);
    if (colorSpace == null && parsed['/ColorSpace'] is List) {
      final cs = parsed['/ColorSpace'] as List;
      if (cs.isNotEmpty) colorSpace = _nameValue(cs.first);
    }
    colorSpace ??= _getName(dict, '/ColorSpace');

    final filters = _filtersFromParsed(parsed, dict);
    final streamBytes = imageObj.streamBytes;
    if (streamBytes == null) return null;

    final decodedBytes = _applyFilters(
      streamBytes,
      filters,
      parsed,
      isImage: true,
    );
    if (decodedBytes == null) {
      PdfExtractor._logger.w(
        'Skipping image $name on page $pageNumber: unsupported or failed filter(s) $filters',
      );
      return null;
    }

    return PdfPageImage(
      pageNumber: pageNumber,
      bytes: decodedBytes,
      width: width ?? 0,
      height: height ?? 0,
      bitsPerComponent: bitsPerComponent ?? 0,
      colorSpace: colorSpace ?? 'Unknown',
      filter: filters.isEmpty
          ? null
          : filters
                .map((f) => f.startsWith('/') ? f.substring(1) : f)
                .join(','),
      name: name,
    );
  }

  static int? _intValue(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return null;
  }

  String _extractPageText(_PdfObject pageObj, dynamic resources) {
    final pageDict = _parseDict(pageObj.dict);

    final contentRefs = <int>[];
    final contents = pageDict['/Contents'];
    if (contents is int) {
      contentRefs.add(contents);
    } else if (contents is List) {
      contentRefs.addAll(contents.whereType<int>());
    }

    final buffer = StringBuffer();
    for (final ref in contentRefs) {
      final contentObj = _objects[ref];
      if (contentObj == null) continue;
      final streamBytes = contentObj.streamBytes;
      if (streamBytes == null) continue;
      final decoded = _decodeStreamBytes(streamBytes, contentObj.dict);
      if (decoded == null) continue;
      _appendTextFromContent(
        String.fromCharCodes(decoded),
        resources,
        <int>{},
        0,
        buffer,
      );
    }
    return buffer.toString().trim();
  }

  /// Scans decoded content in operator order, following `/Name Do` into
  /// Form XObjects so text painted only inside a form is extracted.
  void _appendTextFromContent(
    String content,
    dynamic resources,
    Set<int> visitedForms,
    int depth,
    StringBuffer buffer,
  ) {
    if (depth > 20) {
      PdfExtractor._logger.w(
        'Form XObject nesting too deep while extracting text; stopping',
      );
      return;
    }
    final tokenRe = RegExp(
      r'\((?:[^()\\]|\\.)*\)\s*Tj'
      r'|<[0-9A-Fa-f\s]*>\s*Tj'
      r'|\[[\s\S]*?\]\s*TJ'
      r'|/([^\s\(\)\<\>\[\]\{\}/%]+)\s+Do(?![A-Za-z])',
    );

    for (final m in tokenRe.allMatches(content)) {
      final doName = m.group(1);
      if (doName != null) {
        _appendFormText(
          _decodePdfName(doName),
          resources,
          visitedForms,
          depth,
          buffer,
        );
        continue;
      }
      final token = m.group(0)!;
      if (token.trim().endsWith('TJ')) {
        final inner = token.substring(
          token.indexOf('[') + 1,
          token.lastIndexOf(']'),
        );
        final innerStrings = _allStringTokens(inner);
        final decoded = innerStrings.map(_decodeStringToken).join();
        if (decoded.trim().isNotEmpty) {
          buffer.writeln(decoded);
        }
      } else {
        final tjIdx = token.lastIndexOf(RegExp(r'\s*Tj'));
        final decoded = _decodeStringToken(token.substring(0, tjIdx));
        if (decoded.trim().isNotEmpty) {
          buffer.writeln(decoded);
        }
      }
    }
  }

  void _appendFormText(
    String name,
    dynamic resources,
    Set<int> visitedForms,
    int depth,
    StringBuffer buffer,
  ) {
    if (depth >= 20) {
      PdfExtractor._logger.w(
        'Form XObject nesting too deep at /$name while extracting text; stopping',
      );
      return;
    }
    final xobjects = _xObjectMap(resources);
    if (xobjects == null) return;
    final ref = xobjects['/$name'];
    if (ref is! int) return;
    // Stack semantics: a form may be painted several times on a page,
    // but a (directly or indirectly) self-referencing form is cut off.
    if (!visitedForms.add(ref)) return;
    try {
      final obj = _objects[ref];
      if (obj == null) return;
      final parsed = _parseDict(obj.dict);
      final subtype = _nameValue(parsed['/Subtype']);
      if (subtype == 'Image') return;
      if (subtype != null && subtype != 'Form') return;
      final streamBytes = obj.streamBytes;
      if (streamBytes == null) return;
      final decoded = _decodeStreamBytes(streamBytes, obj.dict);
      if (decoded == null) return;
      final formResources = _mergeResources(resources, parsed['/Resources']);
      _appendTextFromContent(
        String.fromCharCodes(decoded),
        formResources,
        visitedForms,
        depth + 1,
        buffer,
      );
    } finally {
      visitedForms.remove(ref);
    }
  }

  List<String> _allStringTokens(String inner) {
    final tokens = <String>[];
    final re = RegExp(r'\((?:[^()\\]|\\.)*\)|<[0-9A-Fa-f\s]*>');
    for (final m in re.allMatches(inner)) {
      tokens.add(m.group(0)!);
    }
    return tokens;
  }

  String _decodeStringToken(String token) {
    final trimmed = token.trim();
    if (trimmed.startsWith('(') && trimmed.endsWith(')')) {
      return _decodeLiteral(trimmed.substring(1, trimmed.length - 1));
    } else if (trimmed.startsWith('<') && trimmed.endsWith('>')) {
      return _decodeHex(trimmed.substring(1, trimmed.length - 1));
    }
    return '';
  }

  String _decodeLiteral(String s) {
    final buf = StringBuffer();
    var i = 0;
    while (i < s.length) {
      final c = s[i];
      if (c == '\\' && i + 1 < s.length) {
        final n = s[i + 1];
        if (n == 'n') {
          buf.write('\n');
        } else if (n == 'r') {
          buf.write('\r');
        } else if (n == 't') {
          buf.write('\t');
        } else if (n == 'b') {
          buf.write('\b');
        } else if (n == 'f') {
          buf.write('\f');
        } else if (n == '(') {
          buf.write('(');
        } else if (n == ')') {
          buf.write(')');
        } else if (n == '\\') {
          buf.write('\\');
        } else if (n == '/') {
          buf.write('/');
        } else if (n.codeUnitAt(0) >= 0x30 && n.codeUnitAt(0) <= 0x37) {
          var j = i + 1;
          var digits = '';
          while (j < s.length &&
              digits.length < 3 &&
              s[j].codeUnitAt(0) >= 0x30 &&
              s[j].codeUnitAt(0) <= 0x37) {
            digits += s[j];
            j++;
          }
          final code = int.tryParse(digits, radix: 8) ?? 0;
          buf.write(_decodeByte(code));
          i = j;
          continue;
        } else {
          buf.write(n);
        }
        i += 2;
        continue;
      } else {
        buf.write(_decodeByte(c.codeUnitAt(0)));
      }
      i++;
    }
    return buf.toString();
  }

  String _decodeHex(String s) {
    final clean = s.replaceAll(RegExp(r'\s'), '');
    final buf = StringBuffer();
    for (var i = 0; i < clean.length - 1; i += 2) {
      final byte = int.tryParse(clean.substring(i, i + 2), radix: 16);
      if (byte != null) buf.write(_decodeByte(byte));
    }
    return buf.toString();
  }

  // --- Dictionary / reference helpers ---

  // Scanner state for the recursive-descent dictionary parser below.
  // _parseDict is never re-entered while a scan is in progress (nested
  // dictionaries are consumed by _parsePdfDictValue on the same scan).
  String _scanSrc = '';
  int _scanPos = 0;

  /// Parses a PDF dictionary body into its top level entries. Values may
  /// be indirect references (returned as the object number), nested
  /// dictionaries, arrays, names (`/Foo`), numbers, strings, booleans or
  /// `null`. Arrays of only references/numbers stay `List<int>` for the
  /// page-tree callers that rely on that shape.
  Map<String, dynamic> _parseDict(String body) {
    _scanSrc = body;
    _scanPos = 0;
    _skipScanWhitespace();
    final value = _parsePdfValue();
    if (value is Map<String, dynamic>) return value;
    if (value is Map) return Map<String, dynamic>.from(value);
    return <String, dynamic>{};
  }

  Map<String, dynamic> _parsePdfDictValue() {
    // Consume '<<'.
    _scanPos += 2;
    final result = <String, dynamic>{};
    while (true) {
      _skipScanWhitespace();
      if (_scanPos >= _scanSrc.length) break;
      if (_scanSrc.startsWith('>>', _scanPos)) {
        _scanPos += 2;
        break;
      }
      if (_scanSrc[_scanPos] == '/') {
        final key = _parsePdfValue() as String;
        result[key] = _parsePdfValue();
      } else {
        // Malformed entry: advance one char to guarantee progress.
        _scanPos++;
      }
    }
    return result;
  }

  dynamic _parsePdfValue() {
    _skipScanWhitespace();
    if (_scanPos >= _scanSrc.length) return null;
    final c = _scanSrc[_scanPos];

    if (c == '<' &&
        _scanPos + 1 < _scanSrc.length &&
        _scanSrc[_scanPos + 1] == '<') {
      return _parsePdfDictValue();
    }
    if (c == '[') {
      _scanPos++;
      final elements = <dynamic>[];
      while (true) {
        _skipScanWhitespace();
        if (_scanPos >= _scanSrc.length) break;
        if (_scanSrc[_scanPos] == ']') {
          _scanPos++;
          break;
        }
        elements.add(_parsePdfValue());
      }
      return _normalizeList(elements);
    }
    if (c == '/') {
      _scanPos++;
      final start = _scanPos;
      while (_scanPos < _scanSrc.length &&
          !_isNameDelimiter(_scanSrc[_scanPos])) {
        _scanPos++;
      }
      return '/${_decodePdfName(_scanSrc.substring(start, _scanPos))}';
    }
    if (c == '(') {
      final start = _scanPos;
      var depth = 0;
      while (_scanPos < _scanSrc.length) {
        final ch = _scanSrc[_scanPos];
        if (ch == '\\') {
          _scanPos += 2;
          continue;
        }
        if (ch == '(') depth++;
        if (ch == ')') {
          depth--;
          _scanPos++;
          if (depth == 0) break;
          continue;
        }
        _scanPos++;
      }
      return _scanSrc.substring(start, _scanPos.clamp(start, _scanSrc.length));
    }
    if (c == '<') {
      final start = _scanPos;
      final end = _scanSrc.indexOf('>', _scanPos);
      _scanPos = end == -1 ? _scanSrc.length : end + 1;
      return _scanSrc.substring(start, _scanPos);
    }
    if (_isDigit(c) || c == '-' || c == '+') {
      final start = _scanPos;
      while (_scanPos < _scanSrc.length &&
          (_isDigit(_scanSrc[_scanPos]) || _scanSrc[_scanPos] == '.')) {
        _scanPos++;
      }
      final token = _scanSrc.substring(start, _scanPos);
      final value = int.tryParse(token) ?? double.tryParse(token);
      // Indirect reference look-ahead: `<int> <int> R`.
      if (value is int) {
        final afterFirst = _scanPos;
        _skipScanWhitespace();
        final secondStart = _scanPos;
        while (_scanPos < _scanSrc.length && _isDigit(_scanSrc[_scanPos])) {
          _scanPos++;
        }
        if (_scanPos > secondStart) {
          _skipScanWhitespace();
          if (_scanPos < _scanSrc.length && _scanSrc[_scanPos] == 'R') {
            _scanPos++;
            return value;
          }
        }
        _scanPos = afterFirst;
      }
      return value;
    }
    if (_isLetter(c)) {
      final start = _scanPos;
      while (_scanPos < _scanSrc.length && _isLetter(_scanSrc[_scanPos])) {
        _scanPos++;
      }
      final word = _scanSrc.substring(start, _scanPos);
      if (word == 'true') return true;
      if (word == 'false') return false;
      if (word == 'null') return null;
      return word;
    }
    // Unknown character (e.g. stray '>>' handled by caller): advance.
    _scanPos++;
    return null;
  }

  dynamic _normalizeList(List<dynamic> elements) {
    if (elements.every((e) => e is int)) {
      return elements.whereType<int>().toList();
    }
    return elements;
  }

  void _skipScanWhitespace() {
    while (_scanPos < _scanSrc.length) {
      final c = _scanSrc[_scanPos];
      if (c == '%') {
        while (_scanPos < _scanSrc.length &&
            _scanSrc[_scanPos] != '\n' &&
            _scanSrc[_scanPos] != '\r') {
          _scanPos++;
        }
        continue;
      }
      if (c == ' ' ||
          c == '\t' ||
          c == '\n' ||
          c == '\r' ||
          c == '\f' ||
          c.codeUnitAt(0) == 0) {
        _scanPos++;
        continue;
      }
      break;
    }
  }

  static bool _isNameDelimiter(String c) =>
      c == ' ' ||
      c == '\t' ||
      c == '\n' ||
      c == '\r' ||
      c == '\f' ||
      c.codeUnitAt(0) == 0 ||
      c == '(' ||
      c == ')' ||
      c == '<' ||
      c == '>' ||
      c == '[' ||
      c == ']' ||
      c == '{' ||
      c == '}' ||
      c == '/' ||
      c == '%';

  static bool _isDigit(String c) {
    final u = c.codeUnitAt(0);
    return u >= 0x30 && u <= 0x39;
  }

  static bool _isLetter(String c) {
    final u = c.codeUnitAt(0);
    return (u >= 0x41 && u <= 0x5A) || (u >= 0x61 && u <= 0x7A);
  }

  /// Resolves a parsed value that may itself be a dictionary or an
  /// indirect reference to a dictionary object.
  Map<String, dynamic>? _resolveDictValue(dynamic value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) return Map<String, dynamic>.from(value);
    if (value is int) {
      final obj = _objects[value];
      if (obj == null) return null;
      return _parseDict(obj.dict);
    }
    return null;
  }

  /// Merges an inherited `/Resources` (or similar dict) with a nearer
  /// one; nearer keys win. Values that are indirect references are
  /// resolved when possible so inheritance composes across refs.
  dynamic _mergeResources(dynamic ancestor, dynamic own) {
    if (own == null) return ancestor;
    if (ancestor == null) return own;
    final a = _resolveDictValue(ancestor);
    final o = _resolveDictValue(own);
    if (a != null && o != null) {
      return <String, dynamic>{...a, ...o};
    }
    return own;
  }

  /// The `/XObject` dictionary for [resources], resolving indirect
  /// `/Resources` and `/XObject` values. Keys are decoded PDF names
  /// (`/img_1`) and values are object numbers where indirect.
  Map<String, dynamic>? _xObjectMap(dynamic resources) {
    final resolved = _resolveDictValue(resources);
    if (resolved == null) return null;
    return _resolveDictValue(resolved['/XObject']);
  }

  int? _refIn(String span, String key) {
    final pattern = key.isEmpty
        ? RegExp(r'(\d+)\s+(\d+)\s+R')
        : RegExp('$key\\s+(\\d+)\\s+(\\d+)\\s+R');
    final m = pattern.firstMatch(span);
    if (m != null) return int.parse(m.group(1)!);
    return null;
  }

  bool _hasType(String dict, String type) {
    if (type == 'Page') {
      return RegExp(r'/Type\s*/Page(?![\w])').hasMatch(dict);
    }
    if (type == 'Pages') {
      return RegExp(r'/Type\s*/Pages(?![\w])').hasMatch(dict);
    }
    return RegExp(r'/Type\s*/$type(?![\w])').hasMatch(dict);
  }

  // --- Stream filter decoding (ordered chains) ---

  /// Decodes a stream's bytes through its parsed `/Filter` entry.
  /// Returns `null` (after logging) when a filter is unsupported or
  /// decoding fails, so callers skip the stream instead of treating
  /// compressed bytes as plaintext/pixels.
  Uint8List? _decodeStreamBytes(Uint8List streamBytes, String dict) {
    final parsed = _parseDict(dict);
    return _applyFilters(
      streamBytes,
      _filtersFromParsed(parsed, dict),
      parsed,
      isImage: false,
    );
  }

  /// Ordered `/Filter` names (with leading `/`) from a parsed
  /// dictionary: a single name, an array of names, or (fallback) a
  /// regex scan of the raw dictionary text.
  List<String> _filtersFromParsed(Map<String, dynamic> parsed, String rawDict) {
    final value = parsed['/Filter'] ?? parsed['/F'];
    final filters = <String>[];
    if (value is String) {
      if (value.startsWith('/')) filters.add(value);
    } else if (value is List) {
      for (final element in value) {
        if (element is String) {
          filters.add(element.startsWith('/') ? element : '/$element');
        }
      }
    } else if (value is int) {
      // Indirect filter specification: the referenced object holds a
      // name or an array of names.
      final obj = _objects[value];
      if (obj != null) {
        for (final nameMatch in RegExp(
          r'/([^\s\(\)<>\[\]\{\}/%]+)',
        ).allMatches(obj.dict)) {
          filters.add('/${_decodePdfName(nameMatch.group(1)!)}');
        }
      }
    }
    if (filters.isNotEmpty) return filters;

    final match = RegExp(
      r'/Filter\s*(\[[^\]]*\]|/[^\s<>\[\]]+)',
    ).firstMatch(rawDict);
    if (match != null) {
      for (final nameMatch in RegExp(
        r'/([^\s\(\)<>\[\]\{\}/%]+)',
      ).allMatches(match.group(1)!)) {
        filters.add('/${_decodePdfName(nameMatch.group(1)!)}');
      }
    }
    return filters;
  }

  Map<String, dynamic> _decodeParmsFor(Map<String, dynamic> parsed, int index) {
    final value =
        parsed['/DecodeParms'] ?? parsed['/DP'] ?? parsed['/DecodeParams'];
    List<dynamic> parms;
    if (value is Map) {
      parms = [value];
    } else if (value is List) {
      parms = value;
    } else if (value is int) {
      final resolved = _resolveDictValue(value);
      parms = resolved == null ? const [] : [resolved];
    } else {
      parms = const [];
    }
    if (index >= parms.length) return const {};
    return _resolveDictValue(parms[index]) ?? const {};
  }

  static String _canonicalFilter(String name) {
    switch (name) {
      case 'Fl':
        return 'FlateDecode';
      case 'A85':
        return 'ASCII85Decode';
      case 'AHx':
        return 'ASCIIHexDecode';
      case 'RL':
        return 'RunLengthDecode';
      case 'LZW':
        return 'LZWDecode';
      case 'DCT':
        return 'DCTDecode';
      case 'CCF':
        return 'CCITTFaxDecode';
      default:
        return name;
    }
  }

  /// Applies [filters] in order. `DCTDecode` passes bytes through only
  /// for images (JPEG is self-describing); in a text stream it is an
  /// unsupported filter. Any failure returns `null`.
  ///
  /// Decoded output is capped at every stage: content streams at
  /// [PdfExtractor.maxDecodedContentStreamBytes], image streams at
  /// [PdfExtractor.maxDecodedImageStreamBytes] — or, for images with
  /// declared dimensions, at the size those dimensions imply. A stream
  /// that would inflate past its cap is skipped (with a logged warning)
  /// rather than materialized, bounding memory against decompression
  /// bombs in untrusted PDFs.
  Uint8List? _applyFilters(
    Uint8List bytes,
    List<String> filters,
    Map<String, dynamic> parsed, {
    required bool isImage,
  }) {
    final hardCap = isImage
        ? PdfExtractor.maxDecodedImageStreamBytes
        : PdfExtractor.maxDecodedContentStreamBytes;
    final context = isImage ? 'image stream' : 'content stream';
    var current = bytes;
    for (var i = 0; i < filters.length; i++) {
      final raw = filters[i].startsWith('/')
          ? filters[i].substring(1)
          : filters[i];
      final filter = _canonicalFilter(raw);
      try {
        switch (filter) {
          case 'FlateDecode':
            final parms = _decodeParmsFor(parsed, i);
            var cap = hardCap;
            if (isImage) {
              final expected = _expectedImageBytes(parsed);
              if (expected != null) {
                cap = expected;
                final predictor = _intValue(parms['/Predictor']) ?? 1;
                if (predictor >= 10) {
                  // PNG predictors prepend one filter byte per row to
                  // the inflated data before it is stripped again.
                  cap += _intValue(parsed['/Height']) ?? 0;
                }
                if (cap > hardCap) cap = hardCap;
              }
            }
            current = _inflateZlibCapped(current, cap);
            final predicted = _applyDecodeParms(current, parms, parsed);
            if (predicted == null) return null;
            current = predicted;
          case 'ASCII85Decode':
            current = _ascii85Decode(current, hardCap);
          case 'ASCIIHexDecode':
            current = _asciiHexDecode(current, hardCap);
          case 'RunLengthDecode':
            current = _runLengthDecode(current, hardCap);
          case 'LZWDecode':
            final parms = _decodeParmsFor(parsed, i);
            final earlyChange = _intValue(parms['/EarlyChange']) ?? 1;
            current = _lzwDecode(current, earlyChange, hardCap);
          case 'DCTDecode':
            if (!isImage) {
              PdfExtractor._logger.w(
                'Unsupported PDF filter DCTDecode in $context; skipping stream',
              );
              return null;
            }
          // JPEG bytes are used directly as the decoded image.
          default:
            PdfExtractor._logger.w(
              'Unsupported PDF filter $filter in $context; skipping stream',
            );
            return null;
        }
      } on _DecodedStreamTooLargeException catch (e) {
        PdfExtractor._logger.w(
          'Skipping $context: decoded stream exceeds size cap ($e)',
        );
        return null;
      } catch (e, st) {
        PdfExtractor._logger.w(
          'PDF filter $filter decoding failed in $context: $e',
          e,
          st,
        );
        return null;
      }
    }
    if (current.length > hardCap) {
      PdfExtractor._logger.w(
        'Skipping $context: decoded stream of ${current.length} bytes '
        'exceeds size cap ($hardCap)',
      );
      return null;
    }
    if (isImage &&
        filters.any(
          (f) =>
              _canonicalFilter(f.startsWith('/') ? f.substring(1) : f) ==
              'FlateDecode',
        )) {
      // FlateDecode yields raw pixels, whose size the declared image
      // dimensions determine exactly; anything larger is malformed.
      final expected = _expectedImageBytes(parsed);
      if (expected != null && current.length > expected) {
        PdfExtractor._logger.w(
          'Skipping $context: decoded ${current.length} bytes exceeds '
          'the $expected bytes implied by its declared dimensions',
        );
        return null;
      }
    }
    return current;
  }

  /// Inflates a zlib stream incrementally (via the native
  /// `RawZLibFilter`), aborting as soon as the output exceeds
  /// [maxBytes] instead of materializing the whole expansion. Throws
  /// [_DecodedStreamTooLargeException] past the cap and propagates the
  /// native decoder's errors for corrupt input. The compressed input
  /// is fed in slices and the accumulated output checked before each
  /// chunk is retained, so retained bytes never exceed [maxBytes]
  /// (one transient native chunk may be produced and discarded).
  static Uint8List _inflateZlibCapped(Uint8List bytes, int maxBytes) {
    if (bytes.isEmpty) return Uint8List(0);
    final filter = RawZLibFilter.inflateFilter();
    final builder = BytesBuilder(copy: false);
    var total = 0;

    void drain({required bool end}) {
      while (true) {
        final chunk = end
            ? filter.processed(end: true)
            : filter.processed(flush: false);
        if (chunk == null) break;
        total += chunk.length;
        if (total > maxBytes) {
          throw _DecodedStreamTooLargeException(
            'inflated output exceeds cap of $maxBytes bytes',
          );
        }
        builder.add(chunk);
      }
    }

    const sliceBytes = 8192;
    var offset = 0;
    while (offset < bytes.length) {
      final end = offset + sliceBytes > bytes.length
          ? bytes.length
          : offset + sliceBytes;
      filter.process(bytes, offset, end);
      drain(end: false);
      offset = end;
    }
    drain(end: true);
    return builder.takeBytes();
  }

  /// Raw pixel size implied by an image dictionary's `/Width`,
  /// `/Height`, `/BitsPerComponent` and `/ColorSpace`, or `null` when
  /// any of them is missing or the color space's component count is
  /// not a simple built-in one.
  static int? _expectedImageBytes(Map<String, dynamic> parsed) {
    final width = _intValue(parsed['/Width']);
    final height = _intValue(parsed['/Height']);
    final bitsPerComponent = _intValue(parsed['/BitsPerComponent']);
    if (width == null ||
        height == null ||
        bitsPerComponent == null ||
        width <= 0 ||
        height <= 0 ||
        bitsPerComponent <= 0) {
      return null;
    }
    final components = _colorSpaceComponents(parsed);
    if (components == null) return null;
    final rowBytes = (width * components * bitsPerComponent + 7) ~/ 8;
    return rowBytes * height;
  }

  static int? _colorSpaceComponents(Map<String, dynamic> parsed) {
    var name = _nameValue(parsed['/ColorSpace']);
    if (name == null && parsed['/ColorSpace'] is List) {
      final cs = parsed['/ColorSpace'] as List;
      if (cs.isNotEmpty) name = _nameValue(cs.first);
    }
    switch (name) {
      case 'DeviceRGB':
      case 'RGB':
        return 3;
      case 'DeviceCMYK':
      case 'CMYK':
        return 4;
      case 'DeviceGray':
      case 'Gray':
      case 'G':
      case 'Indexed':
      case 'I':
        return 1;
      default:
        return null;
    }
  }

  /// Applies a Flate `/DecodeParms` predictor (PNG row filters and the
  /// TIFF horizontal differencing predictor), or returns the data
  /// unchanged for Predictor 1. Unsupported predictors return `null`.
  Uint8List? _applyDecodeParms(
    Uint8List data,
    Map<String, dynamic> parms,
    Map<String, dynamic> parsed,
  ) {
    final predictor = _intValue(parms['/Predictor']) ?? 1;
    if (predictor == 1) return data;

    final columns =
        _intValue(parms['/Columns']) ?? _intValue(parsed['/Width']) ?? 1;
    final bitsPerComponent =
        _intValue(parms['/BitsPerComponent']) ??
        _intValue(parsed['/BitsPerComponent']) ??
        8;
    var colors = _intValue(parms['/Colors']);
    if (colors == null) {
      final cs = _nameValue(parsed['/ColorSpace']);
      colors = switch (cs) {
        'DeviceRGB' || 'RGB' => 3,
        'DeviceCMYK' || 'CMYK' => 4,
        _ => 1,
      };
    }
    if (columns <= 0 || colors <= 0 || bitsPerComponent <= 0) {
      PdfExtractor._logger.w(
        'Invalid DecodeParms (columns=$columns colors=$colors bitsPerComponent=$bitsPerComponent); skipping stream',
      );
      return null;
    }

    if (predictor == 2) {
      // TIFF predictor 2 is defined on components; only the 8-bit
      // (byte-wise) form is handled here.
      if (bitsPerComponent != 8) {
        PdfExtractor._logger.w(
          'Unsupported TIFF predictor with BitsPerComponent=$bitsPerComponent; skipping stream',
        );
        return null;
      }
      final rowSize = columns * colors;
      final out = Uint8List.fromList(data);
      for (
        var rowStart = 0;
        rowStart + rowSize <= out.length;
        rowStart += rowSize
      ) {
        for (var i = colors; i < rowSize; i++) {
          out[rowStart + i] =
              (out[rowStart + i] + out[rowStart + i - colors]) & 0xFF;
        }
      }
      return out;
    }

    if (predictor >= 10 && predictor <= 15) {
      final rowSize = (columns * colors * bitsPerComponent + 7) ~/ 8;
      final bpp = (colors * bitsPerComponent + 7) ~/ 8;
      final out = <int>[];
      var prevRow = List<int>.filled(rowSize, 0);
      var pos = 0;
      while (pos < data.length) {
        final filterByte = data[pos++];
        if (filterByte > 4) {
          PdfExtractor._logger.w(
            'Invalid PNG predictor row filter $filterByte; skipping stream',
          );
          return null;
        }
        final available = (data.length - pos).clamp(0, rowSize);
        final row = List<int>.filled(rowSize, 0);
        for (var i = 0; i < available; i++) {
          row[i] = data[pos + i];
        }
        pos += available;
        for (var i = 0; i < available; i++) {
          final left = i >= bpp ? row[i - bpp] : 0;
          final up = prevRow[i];
          final upLeft = i >= bpp ? prevRow[i - bpp] : 0;
          final predictorByte = switch (filterByte) {
            0 => 0,
            1 => left,
            2 => up,
            3 => (left + up) >> 1,
            _ => _paeth(left, up, upLeft),
          };
          row[i] = (row[i] + predictorByte) & 0xFF;
        }
        out.addAll(row.sublist(0, available));
        prevRow = row;
        if (available < rowSize) break;
      }
      return Uint8List.fromList(out);
    }

    PdfExtractor._logger.w(
      'Unsupported DecodeParms Predictor=$predictor; skipping stream',
    );
    return null;
  }

  static int _paeth(int left, int up, int upLeft) {
    final p = left + up - upLeft;
    final pa = (p - left).abs();
    final pb = (p - up).abs();
    final pc = (p - upLeft).abs();
    if (pa <= pb && pa <= pc) return left;
    if (pb <= pc) return up;
    return upLeft;
  }

  Uint8List _ascii85Decode(Uint8List bytes, int maxOutputBytes) {
    // PDF ASCII85: whitespace ignored, 'z' is a zero group, `<~`/`~>`
    // wrapper tolerated, and a trailing partial group carries
    // (group length - 1) bytes.
    final out = <int>[];
    var tuple = <int>[];

    void flushTuple() {
      if (tuple.isEmpty) return;
      final full = List<int>.from(tuple);
      while (full.length < 5) {
        full.add(84); // pad with 'u'
      }
      var value = 0;
      for (final t in full) {
        value = value * 85 + t;
      }
      final decoded = [
        (value >> 24) & 0xFF,
        (value >> 16) & 0xFF,
        (value >> 8) & 0xFF,
        value & 0xFF,
      ];
      out.addAll(
        tuple.length == 5 ? decoded : decoded.sublist(0, tuple.length - 1),
      );
      if (out.length > maxOutputBytes) {
        throw _DecodedStreamTooLargeException(
          'ASCII85 output exceeds cap of $maxOutputBytes bytes',
        );
      }
      tuple = [];
    }

    var i = 0;
    if (bytes.length >= 2 && bytes[0] == 0x3C && bytes[1] == 0x7E) {
      i = 2; // skip '<~'
    }
    for (; i < bytes.length; i++) {
      final b = bytes[i];
      if (b == 0x7E) break; // '~' ends the stream in ascii85
      if (b == 0x20 ||
          b == 0x0A ||
          b == 0x0D ||
          b == 0x09 ||
          b == 0x0C ||
          b == 0x00) {
        continue;
      }
      if (b == 0x7A && tuple.isEmpty) {
        out.addAll([0, 0, 0, 0]); // 'z' => 4 zero bytes
        if (out.length > maxOutputBytes) {
          throw _DecodedStreamTooLargeException(
            'ASCII85 output exceeds cap of $maxOutputBytes bytes',
          );
        }
        continue;
      }
      if (b < 0x21 || b > 0x75) continue;
      tuple.add(b - 0x21);
      if (tuple.length == 5) flushTuple();
    }
    flushTuple();
    return Uint8List.fromList(out);
  }

  Uint8List _asciiHexDecode(Uint8List bytes, int maxOutputBytes) {
    final out = <int>[];
    var nibble = -1;
    for (final b in bytes) {
      if (b == 0x3E) break; // '>' is the EOD marker
      final value = _hexDigitValue(b);
      if (value == null) continue;
      if (nibble < 0) {
        nibble = value;
      } else {
        out.add((nibble << 4) | value);
        nibble = -1;
        if (out.length > maxOutputBytes) {
          throw _DecodedStreamTooLargeException(
            'ASCIIHex output exceeds cap of $maxOutputBytes bytes',
          );
        }
      }
    }
    if (nibble >= 0) out.add(nibble << 4);
    return Uint8List.fromList(out);
  }

  static int? _hexDigitValue(int b) {
    if (b >= 0x30 && b <= 0x39) return b - 0x30;
    if (b >= 0x41 && b <= 0x46) return b - 0x41 + 10;
    if (b >= 0x61 && b <= 0x66) return b - 0x61 + 10;
    return null;
  }

  Uint8List _runLengthDecode(Uint8List bytes, int maxOutputBytes) {
    final out = <int>[];
    var i = 0;
    while (i < bytes.length) {
      final lengthByte = bytes[i++];
      if (lengthByte == 128) break; // EOD
      if (lengthByte < 128) {
        final count = lengthByte + 1;
        final end = (i + count).clamp(0, bytes.length);
        if (out.length + (end - i) > maxOutputBytes) {
          throw _DecodedStreamTooLargeException(
            'RunLength output exceeds cap of $maxOutputBytes bytes',
          );
        }
        out.addAll(bytes.sublist(i, end));
        i = end;
      } else {
        if (i >= bytes.length) break;
        final count = 257 - lengthByte;
        if (out.length + count > maxOutputBytes) {
          throw _DecodedStreamTooLargeException(
            'RunLength output exceeds cap of $maxOutputBytes bytes',
          );
        }
        final value = bytes[i++];
        for (var j = 0; j < count; j++) {
          out.add(value);
        }
      }
    }
    return Uint8List.fromList(out);
  }

  /// PDF `LZWDecode`: MSB-first codes starting at 9 bits, with the
  /// 256 clear-table and 257 end-of-data markers. [earlyChange] is the
  /// `/EarlyChange` decode parameter (1 by default): the code width
  /// grows one entry earlier than with 0.
  Uint8List _lzwDecode(Uint8List bytes, int earlyChange, int maxOutputBytes) {
    var bytePos = 0;
    var bitBuffer = 0;
    var bitCount = 0;

    int? readCode(int bits) {
      while (bitCount < bits) {
        if (bytePos >= bytes.length) return null;
        bitBuffer = (bitBuffer << 8) | bytes[bytePos++];
        bitCount += 8;
      }
      bitCount -= bits;
      final code = (bitBuffer >> bitCount) & ((1 << bits) - 1);
      bitBuffer &= (1 << bitCount) - 1;
      return code;
    }

    List<List<int>?> table = List<List<int>?>.filled(4096, null);
    for (var i = 0; i < 256; i++) {
      table[i] = [i];
    }
    var nextCode = 258;
    var bits = 9;
    List<int>? prev;

    void resetTable() {
      table = List<List<int>?>.filled(4096, null);
      for (var i = 0; i < 256; i++) {
        table[i] = [i];
      }
      nextCode = 258;
      bits = 9;
      prev = null;
    }

    final out = <int>[];
    while (true) {
      final code = readCode(bits);
      if (code == null || code == 257) break; // EOD / truncated
      if (code == 256) {
        resetTable();
        continue;
      }
      final List<int> entry;
      final existing = code < table.length ? table[code] : null;
      if (existing != null) {
        entry = existing;
      } else if (code == nextCode && prev != null) {
        entry = [...prev!, prev![0]];
      } else {
        throw FormatException('Invalid LZW code $code');
      }
      if (out.length + entry.length > maxOutputBytes) {
        throw _DecodedStreamTooLargeException(
          'LZW output exceeds cap of $maxOutputBytes bytes',
        );
      }
      out.addAll(entry);
      if (prev != null && nextCode < 4096) {
        table[nextCode++] = [...prev!, entry[0]];
        if (bits < 12) {
          final threshold = (1 << bits) - (earlyChange == 1 ? 1 : 0);
          if (nextCode >= threshold) bits++;
        }
      }
      prev = entry;
    }
    return Uint8List.fromList(out);
  }
}

/// A single PDF object: its dictionary body and (if it is a stream) the
/// decompressed-or-raw stream bytes.
class _PdfObject {
  final int num;
  final String dict;
  final Uint8List? streamBytes;

  _PdfObject(this.num, String body)
    : dict = _extractDict(body),
      streamBytes = _extractStream(body);

  static String _extractDict(String body) {
    final idx = body.indexOf('stream');
    if (idx == -1) return body;
    return body.substring(0, idx);
  }

  static Uint8List? _extractStream(String body) {
    final idx = body.indexOf('stream');
    if (idx == -1) return null;
    var dataStart = idx + 'stream'.length;
    // Skip the single EOL required after the `stream` keyword.
    if (dataStart < body.length &&
        (body[dataStart] == '\r' || body[dataStart] == '\n')) {
      dataStart++;
      if (dataStart < body.length &&
          body[dataStart - 1] == '\r' &&
          body[dataStart] == '\n') {
        dataStart++;
      }
    }
    // A direct /Length is authoritative: it keeps trailing EOLs and
    // any 'endstream'-like bytes inside binary streams out of the data.
    final lengthMatch = RegExp(
      r'/Length\s+(\d+)(?!\s+\d+\s+R)',
    ).firstMatch(body.substring(0, idx));
    final declaredLength = lengthMatch == null
        ? null
        : int.tryParse(lengthMatch.group(1)!);
    if (declaredLength != null &&
        declaredLength >= 0 &&
        dataStart + declaredLength <= body.length) {
      final streamStr = body.substring(dataStart, dataStart + declaredLength);
      return Uint8List.fromList(streamStr.codeUnits);
    }
    final end = body.indexOf('endstream', dataStart);
    if (end == -1) return null;
    final streamStr = body.substring(dataStart, end);
    return Uint8List.fromList(streamStr.codeUnits);
  }
}

String _decodeByte(int code) {
  if (code < 0x80) return String.fromCharCode(code);
  if (code >= 0xA0) return String.fromCharCode(code);
  const winAnsi = {
    0x80: '€',
    0x82: '‚',
    0x83: 'ƒ',
    0x84: '„',
    0x85: '…',
    0x86: '†',
    0x87: '‡',
    0x88: 'ˆ',
    0x89: '‰',
    0x8A: 'Š',
    0x8B: '‹',
    0x8C: 'Œ',
    0x8E: 'Ž',
    0x91: '‘',
    0x92: '’',
    0x93: '“',
    0x94: '”',
    0x95: '•',
    0x96: '–',
    0x97: '—',
    0x98: '˜',
    0x99: '™',
    0x9A: 'š',
    0x9B: '›',
    0x9C: 'œ',
    0x9E: 'ž',
    0x9F: 'Ÿ',
  };
  return winAnsi[code] ?? String.fromCharCode(code);
}

/// Offset of the `%PDF-` header within the first
/// [PdfExtractor._headerSearchWindowBytes] bytes, or -1 when absent.
int _findPdfHeaderOffset(Uint8List bytes) {
  final limit = bytes.length < PdfExtractor._headerSearchWindowBytes
      ? bytes.length
      : PdfExtractor._headerSearchWindowBytes;
  for (var i = 0; i + 5 <= limit; i++) {
    if (bytes[i] == 0x25 && // %
        bytes[i + 1] == 0x50 && // P
        bytes[i + 2] == 0x44 && // D
        bytes[i + 3] == 0x46 && // F
        bytes[i + 4] == 0x2D) {
      // -
      return i;
    }
  }
  return -1;
}

/// Internal signal that a stream's decoded output exceeded its size
/// cap; caught in `_applyFilters`, which logs and skips the stream.
class _DecodedStreamTooLargeException implements Exception {
  final String message;
  const _DecodedStreamTooLargeException(this.message);
  @override
  String toString() => message;
}

class PdfParseException implements Exception {
  final String message;
  const PdfParseException(this.message);
  @override
  String toString() => 'PdfParseException: $message';
}
