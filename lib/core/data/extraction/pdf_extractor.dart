import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';

/// Page-level extraction metadata for a single PDF page.
class PdfPageText {
  final int pageNumber;
  final String text;
  final int charCount;

  /// True when the page contained CID/Type0 text that could not be mapped
  /// to Unicode (no usable `/ToUnicode` CMap). Such text is dropped rather
  /// than persisted as NUL-laden garbage.
  final bool hasUnmappedCidText;

  const PdfPageText({
    required this.pageNumber,
    required this.text,
    required this.charCount,
    this.hasUnmappedCidText = false,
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

  /// True when some CID/Type0 text in the document had no `/ToUnicode`
  /// mapping and was dropped instead of being reported as garbage text.
  /// When *no* mappable text remains at all, extraction fails with
  /// `no_text_found` instead of returning success.
  final bool hasUnmappedCidText;

  const PdfExtractionResult({
    required this.text,
    this.pageCount,
    required this.extractionMethod,
    this.pages,
    this.images,
    this.hasUnmappedCidText = false,
  });
}

/// A PDF text extractor that parses the PDF object structure properly instead
/// of scanning raw bytes with a regex.
///
/// It resolves the document catalog, walks the page tree, decompresses
/// content streams (FlateDecode via `archive`), and extracts text from the
/// text-showing operators (`Tj` / `TJ`). Per-page boundaries are tracked and
/// only one page's decompressed content is held in memory at a time (chunked
/// reading) so large documents do not need to be fully decoded up-front.
///
/// Scanned/image-only PDFs cannot yield text here (no OCR engine is bundled),
/// so extraction reports `no_text_found` as a [Result.failure] rather than
/// crashing or silently returning garbage.
class PdfExtractor {
  static final Logger _logger = const Logger('PdfExtractor');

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
      final header = String.fromCharCodes(
        bytes.sublist(0, bytes.length.clamp(0, 8)),
      );
      if (!header.startsWith('%PDF')) {
        _logger.w('Input is not a PDF document (missing %PDF header)');
        return Result.failure('extraction_failed: not a PDF document');
      }

      final parser = _PdfParser(bytes);
      final parsed = parser.parse();

      if (parsed.text.trim().isEmpty) {
        if (parsed.hasUnmappedCidText) {
          _logger.w(
            'PDF contained CID/Type0 text without a usable /ToUnicode '
            'mapping; refusing to report undecoded garbage as text',
          );
          return Result.failure(
            'no_text_found: CID/Type0 text has no /ToUnicode mapping '
            'and cannot be decoded; OCR not available',
          );
        }
        _logger.w(
          'No extractable text found in PDF (likely scanned/image-only)',
        );
        return Result.failure(
          'no_text_found: no extractable text; OCR not available',
        );
      }

      if (parsed.hasUnmappedCidText) {
        _logger.w(
          'Some CID/Type0 text had no /ToUnicode mapping and was dropped; '
          'the remaining text was extracted normally',
        );
      }

      return Result.success(
        PdfExtractionResult(
          text: parsed.text,
          pageCount: parsed.pageCount,
          extractionMethod: 'pdf_text_extracted',
          pages: parsed.pages,
          images: parsed.images,
          hasUnmappedCidText: parsed.hasUnmappedCidText,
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
  final bool hasUnmappedCidText;

  _ParsedPdf(
    this.text,
    this.pageCount,
    this.pages,
    this.images,
    this.hasUnmappedCidText,
  );
}

/// Token kinds of the PDF object grammar produced by [_PdfLexer].
enum _PdfTokenType {
  number,
  name,
  literalString,
  hexString,
  keyword,
  dictStart,
  dictEnd,
  arrayStart,
  arrayEnd,
  eof,
}

/// One lexical token of a PDF object, with its raw source span.
class _PdfToken {
  final _PdfTokenType type;

  /// Raw source slice: names keep their leading `/`, strings keep their
  /// delimiters (and escapes), keywords keep their exact spelling.
  final String text;

  /// Offset of the token's first character in the lexer source.
  final int start;

  /// Offset just past the token's last character.
  final int end;

  const _PdfToken(this.type, this.text, this.start, this.end);

  /// True for literal `(...)` and hex `<...>` strings.
  bool get isString =>
      type == _PdfTokenType.literalString || type == _PdfTokenType.hexString;
}

/// A single, lenient PDF lexer (#1857).
///
/// This is the one place in the extractor that walks PDF syntax: names,
/// literal strings (balanced parentheses and escapes), hex strings,
/// numbers, dictionary/array delimiters and keywords are recognised as
/// tokens here instead of by per-use regexes or `indexOf` scans. It never
/// throws on malformed input - unterminated strings and stray delimiters
/// simply run to the end of the source - so callers decide how to recover.
class _PdfLexer {
  final String src;
  int _pos;
  final List<_PdfToken> _lookahead = [];

  _PdfLexer(this.src, {int start = 0}) : _pos = start;

  /// Returns the token [ahead] positions after the next one without
  /// consuming it.
  _PdfToken peek([int ahead = 0]) {
    while (_lookahead.length <= ahead) {
      _lookahead.add(_scan());
    }
    return _lookahead[ahead];
  }

  /// Consumes and returns the next token.
  _PdfToken next() {
    if (_lookahead.isNotEmpty) return _lookahead.removeAt(0);
    return _scan();
  }

  /// Skips an inline image (`BI ... ID <binary data> EI`) after a `BI`
  /// keyword. The binary data after `ID` is not PDF syntax, so it is
  /// scanned for a whitespace-delimited `EI` keyword instead of lexed.
  void skipInlineImage() {
    _lookahead.clear();
    while (true) {
      final token = next();
      if (token.type == _PdfTokenType.eof) return;
      if (token.type == _PdfTokenType.keyword && token.text == 'ID') break;
    }
    var i = _pos;
    if (i < src.length && _isWhitespace(src[i])) i++;
    while (i + 1 < src.length) {
      if (src[i] == 'E' &&
          src[i + 1] == 'I' &&
          (i == 0 || _isWhitespace(src[i - 1])) &&
          (i + 2 >= src.length || _isWhitespace(src[i + 2]))) {
        _pos = i + 2;
        return;
      }
      i++;
    }
    _pos = src.length;
  }

  static bool _isWhitespace(String c) {
    final u = c.codeUnitAt(0);
    return u == 0x20 ||
        u == 0x0A ||
        u == 0x0D ||
        u == 0x09 ||
        u == 0x0C ||
        u == 0;
  }

  static bool _isDelimiter(String c) =>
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

  static bool _isRegular(String c) => !_isWhitespace(c) && !_isDelimiter(c);

  static bool _isDigit(String c) {
    final u = c.codeUnitAt(0);
    return u >= 0x30 && u <= 0x39;
  }

  void _skipWhitespaceAndComments() {
    while (_pos < src.length) {
      final c = src[_pos];
      if (_isWhitespace(c)) {
        _pos++;
        continue;
      }
      if (c == '%') {
        while (_pos < src.length && src[_pos] != '\n' && src[_pos] != '\r') {
          _pos++;
        }
        continue;
      }
      break;
    }
  }

  _PdfToken _scan() {
    _skipWhitespaceAndComments();
    final start = _pos;
    if (_pos >= src.length) {
      return _PdfToken(_PdfTokenType.eof, '', start, start);
    }
    final c = src[_pos];
    if (c == '<') {
      if (_pos + 1 < src.length && src[_pos + 1] == '<') {
        _pos += 2;
        return _PdfToken(_PdfTokenType.dictStart, '<<', start, _pos);
      }
      _pos++;
      while (_pos < src.length && src[_pos] != '>') {
        _pos++;
      }
      if (_pos < src.length) _pos++;
      return _PdfToken(
        _PdfTokenType.hexString,
        src.substring(start, _pos),
        start,
        _pos,
      );
    }
    if (c == '>') {
      if (_pos + 1 < src.length && src[_pos + 1] == '>') {
        _pos += 2;
        return _PdfToken(_PdfTokenType.dictEnd, '>>', start, _pos);
      }
      _pos++;
      return _PdfToken(_PdfTokenType.keyword, '>', start, _pos);
    }
    if (c == '[') {
      _pos++;
      return _PdfToken(_PdfTokenType.arrayStart, '[', start, _pos);
    }
    if (c == ']') {
      _pos++;
      return _PdfToken(_PdfTokenType.arrayEnd, ']', start, _pos);
    }
    if (c == '(') {
      _pos++;
      var depth = 1;
      while (_pos < src.length) {
        final ch = src[_pos];
        if (ch == '\\') {
          _pos += 2;
          continue;
        }
        if (ch == '(') depth++;
        if (ch == ')') {
          depth--;
          _pos++;
          if (depth == 0) break;
          continue;
        }
        _pos++;
      }
      if (_pos > src.length) _pos = src.length;
      return _PdfToken(
        _PdfTokenType.literalString,
        src.substring(start, _pos),
        start,
        _pos,
      );
    }
    if (c == '/') {
      _pos++;
      while (_pos < src.length && _isRegular(src[_pos])) {
        _pos++;
      }
      return _PdfToken(
        _PdfTokenType.name,
        src.substring(start, _pos),
        start,
        _pos,
      );
    }
    if (_isDigit(c) || c == '-' || c == '+' || c == '.') {
      _pos++;
      while (_pos < src.length && (_isDigit(src[_pos]) || src[_pos] == '.')) {
        _pos++;
      }
      return _PdfToken(
        _PdfTokenType.number,
        src.substring(start, _pos),
        start,
        _pos,
      );
    }
    if (_isRegular(c)) {
      _pos++;
      while (_pos < src.length && _isRegular(src[_pos])) {
        _pos++;
      }
      return _PdfToken(
        _PdfTokenType.keyword,
        src.substring(start, _pos),
        start,
        _pos,
      );
    }
    // A lone structural delimiter (`)`, `{`, `}`, ...): one-char keyword.
    _pos++;
    return _PdfToken(_PdfTokenType.keyword, c, start, _pos);
  }
}

/// Line-aware text sink for content-stream text extraction (#1854).
///
/// PDF generators split one visual line across many `Tj`/`TJ` fragments,
/// so fragments are concatenated as they are drawn; a line break is only
/// emitted when the content stream actually moves the text position to a
/// new line (`Td`/`TD`/`T*`/`Tm`/`'`/`"` or a new text object).
class _TextAccumulator {
  final StringBuffer _buffer;
  bool _atLineStart = true;
  String _lastChar = '';

  _TextAccumulator(this._buffer);

  void write(String text) {
    if (text.isEmpty) return;
    _buffer.write(text);
    _atLineStart = false;
    _lastChar = text[text.length - 1];
  }

  void lineBreak() {
    if (_atLineStart) return;
    _buffer.writeln();
    _atLineStart = true;
    _lastChar = '\n';
  }

  void space() {
    if (_atLineStart || _lastChar == ' ' || _lastChar == '\n') return;
    _buffer.write(' ');
    _lastChar = ' ';
  }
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

  /// Resolved font decoding information by font object number (#817).
  /// `null` values are cached misses (missing/unresolvable font objects).
  final Map<int, _FontInfo?> _fontInfoCache = {};

  /// Set while extracting a page when CID/Type0 text could not be mapped
  /// through a `/ToUnicode` CMap (#817); reset per page by `_collectPages`.
  bool _hasUnmappedCidText = false;

  /// Total number of codes a `/ToUnicode` `bfrange` may expand into
  /// across one document (#2317). Bounds the work a malformed huge
  /// range can force on the isolate; exceeding ranges are truncated.
  static const int _maxBfrangeExpansions = 65536;
  int _bfrangeBudgetRemaining = _maxBfrangeExpansions;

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
      pageTexts.any((page) => page.hasUnmappedCidText),
    );
  }

  void _indexObjects() {
    final re = RegExp(r'(\d+)\s+(\d+)\s+obj');
    for (final m in re.allMatches(_src)) {
      final num = int.parse(m.group(1)!);
      final start = m.end;
      final end = _src.indexOf('endobj', start);
      if (end == -1) continue;
      final body = _src.substring(start, end);
      _objects[num] = _PdfObject(num, body);
    }
    _indexObjectStreams();
  }

  /// Indexes objects packed inside `/Type /ObjStm` streams (#2315). Such
  /// objects have no literal `N 0 obj` header, so PDFs 1.5+ whose catalog
  /// or page tree lives in an object stream (objects generated with
  /// `qpdf --object-streams=generate`) previously failed outright with
  /// `Catalog object $n is missing`. Each ObjStm is decoded with the
  /// regular stream decoder; its `/First` bytes hold `/N` whitespace
  /// separated `num offset` pairs, and each embedded body runs from
  /// `/First + offset` to the next object's offset (or end of stream).
  /// Literal objects always win: embedded entries never overwrite an
  /// object that was already indexed.
  void _indexObjectStreams() {
    final objStms = _objects.values
        .where((obj) => _hasType(obj.dict, 'ObjStm'))
        .toList();
    if (objStms.isEmpty) return;
    for (final objStm in objStms) {
      final streamBytes = objStm.streamBytes;
      if (streamBytes == null) {
        PdfExtractor._logger.w(
          'Object stream ${objStm.num} has no stream data; '
          'its embedded objects are unavailable',
        );
        continue;
      }
      final decoded = _decodeStreamBytes(streamBytes, objStm.dict);
      if (decoded == null) {
        PdfExtractor._logger.w(
          'Object stream ${objStm.num} could not be decoded; '
          'its embedded objects are unavailable',
        );
        continue;
      }
      final parsed = _parseDict(objStm.dict);
      final count = _intValue(parsed['/N']) ?? _getInt(objStm.dict, '/N');
      final first =
          _intValue(parsed['/First']) ?? _getInt(objStm.dict, '/First');
      if (count == null ||
          first == null ||
          count <= 0 ||
          count > 100000 ||
          first < 0 ||
          first > decoded.length) {
        PdfExtractor._logger.w(
          'Object stream ${objStm.num} has invalid /N or /First '
          '(/N=$count, /First=$first); skipping it',
        );
        continue;
      }
      final decodedStr = String.fromCharCodes(decoded);
      final tokens = decodedStr
          .substring(0, first)
          .split(RegExp(r'\s+'))
          .where((token) => token.isNotEmpty)
          .toList();
      if (tokens.length < count * 2) {
        PdfExtractor._logger.w(
          'Object stream ${objStm.num} header holds ${tokens.length} '
          'tokens for $count declared objects; skipping it',
        );
        continue;
      }
      final nums = <int>[];
      final offsets = <int>[];
      var headerOk = true;
      for (var i = 0; i < count; i++) {
        final num = int.tryParse(tokens[i * 2]);
        final offset = int.tryParse(tokens[i * 2 + 1]);
        if (num == null || offset == null || offset < 0) {
          PdfExtractor._logger.w(
            'Object stream ${objStm.num} header entry $i '
            '(${tokens[i * 2]} ${tokens[i * 2 + 1]}) is not a numeric '
            'object/offset pair; skipping that entry',
          );
          headerOk = false;
          break;
        }
        nums.add(num);
        offsets.add(offset);
      }
      if (!headerOk) continue;
      for (var i = 0; i < count; i++) {
        final num = nums[i];
        if (_objects.containsKey(num)) continue;
        final start = first + offsets[i];
        final end = i + 1 < count ? first + offsets[i + 1] : decoded.length;
        if (start < first || start > end || end > decoded.length) {
          PdfExtractor._logger.w(
            'Object stream ${objStm.num} entry for object $num has an '
            'out-of-range span ($start..$end); skipping it',
          );
          continue;
        }
        final body = decodedStr.substring(start, end).trim();
        if (body.isEmpty) continue;
        _objects[num] = _PdfObject(num, body);
      }
    }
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
    // Cross-reference streams carry /Root in their own dictionary
    // instead of a classic trailer (#2315).
    for (final obj in _objects.values) {
      if (_hasType(obj.dict, 'XRef')) {
        final xrefRoot = _refIn(obj.dict, '/Root');
        if (xrefRoot != null) return xrefRoot;
      }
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
    final kids = _resolveKidsRefs(pagesNode['/Kids']);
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
        _hasUnmappedCidText = false;
        final text = _extractPageText(kidObj, effectiveResources);
        out.add(
          PdfPageText(
            pageNumber: pageNumber,
            text: text,
            charCount: text.length,
            hasUnmappedCidText: _hasUnmappedCidText,
          ),
        );
        imagesOut.addAll(_extractPageImages(effectiveResources, pageNumber));
      } else if (_hasType(kidObj.dict, 'Pages')) {
        final childNode = _parseDict(kidObj.dict);
        _collectPages(childNode, out, imagesOut, depth + 1, currentInherited);
      }
    }
  }

  /// Resolves a `/Pages` node's `/Kids` value to the object numbers of its
  /// child page-tree nodes. `/Kids` may be a direct array of references or
  /// an indirect reference to an array object (which may itself chain to
  /// further array objects), mirroring `_resolveContentRefs` (#2316).
  /// Without this, `/Kids 7 0 R` collapses to the int `7` and the whole
  /// page tree was silently abandoned. Missing or cyclic references are
  /// logged and skipped.
  List<int> _resolveKidsRefs(dynamic kids) {
    final result = <int>[];
    final expanding = <int>{};

    void expandArrayRef(int ref, int depth) {
      if (depth > 10) {
        PdfExtractor._logger.w(
          'Page-tree /Kids resolution too deep at object $ref '
          '(possible cycle); stopping that branch',
        );
        return;
      }
      final obj = _objects[ref];
      if (obj == null) {
        PdfExtractor._logger.w(
          'Page-tree /Kids references missing object $ref; skipping it',
        );
        return;
      }
      if (!expanding.add(ref)) {
        PdfExtractor._logger.w(
          'Cyclic page-tree /Kids reference at object $ref; '
          'stopping that branch',
        );
        return;
      }
      try {
        final parsed = _parseTopLevelValue(obj.dict);
        if (parsed is List) {
          for (final element in parsed) {
            if (element is int) {
              result.add(element);
            } else if (element is List) {
              for (final nested in element) {
                if (nested is int) result.add(nested);
              }
            } else {
              PdfExtractor._logger.w(
                'Indirect /Kids array object $ref contains a '
                'non-reference element; skipping it',
              );
            }
          }
        } else if (parsed is int) {
          expandArrayRef(parsed, depth + 1);
        } else {
          PdfExtractor._logger.w(
            'Referenced /Kids object $ref is neither an array of '
            'references nor a further reference; skipping it',
          );
        }
      } finally {
        expanding.remove(ref);
      }
    }

    if (kids == null) {
      PdfExtractor._logger.w(
        'Pages node has no /Kids entry; no pages collected from it',
      );
      return result;
    }
    if (kids is int) {
      expandArrayRef(kids, 0);
    } else if (kids is List) {
      for (final element in kids) {
        if (element is int) {
          result.add(element);
        } else if (element is List) {
          for (final nested in element) {
            if (nested is int) result.add(nested);
          }
        } else {
          PdfExtractor._logger.w(
            'Page /Kids array contains a non-reference element; '
            'skipping it',
          );
        }
      }
    } else {
      PdfExtractor._logger.w(
        'Page /Kids has an unsupported value; no pages collected from it',
      );
    }
    return result;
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
        if (image != null) out.add(image);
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
    final contentRefs = _resolveContentRefs(pageDict['/Contents']);

    final buffer = StringBuffer();
    final out = _TextAccumulator(buffer);
    for (final ref in contentRefs) {
      final contentObj = _objects[ref];
      if (contentObj == null) {
        PdfExtractor._logger.w(
          'Page /Contents references missing object $ref; '
          'skipping that stream',
        );
        continue;
      }
      final streamBytes = contentObj.streamBytes;
      if (streamBytes == null) {
        PdfExtractor._logger.w(
          'Content object $ref has no stream data; skipping that stream',
        );
        continue;
      }
      final decoded = _decodeStreamBytes(streamBytes, contentObj.dict);
      if (decoded == null) {
        PdfExtractor._logger.w(
          'Could not decode content stream object $ref; '
          'skipping that stream',
        );
        continue;
      }
      _appendTextFromContent(
        String.fromCharCodes(decoded),
        resources,
        <int>{},
        0,
        out,
      );
    }
    // NULs are never legitimate extracted text; unmapped CID bytes would
    // otherwise survive as NUL-laden garbage reported as success (#817).
    return buffer.toString().replaceAll('\x00', '').trim();
  }

  /// Resolves a page `/Contents` value to the object numbers of its content
  /// streams. `/Contents` may be a single reference, a direct array of
  /// references, or a reference to an indirect array object (which may in
  /// turn reference further arrays, #816). Missing or cyclic references
  /// are logged and skipped rather than silently losing the page.
  List<int> _resolveContentRefs(dynamic contents) {
    final result = <int>[];
    final expanding = <int>{};

    void expandRef(int ref, int depth) {
      if (depth > 10) {
        PdfExtractor._logger.w(
          'Page /Contents resolution too deep at object $ref '
          '(possible cycle); stopping that branch',
        );
        return;
      }
      final obj = _objects[ref];
      if (obj == null) {
        PdfExtractor._logger.w(
          'Page /Contents references missing object $ref; skipping it',
        );
        return;
      }
      if (obj.streamBytes != null) {
        result.add(ref);
        return;
      }
      if (!expanding.add(ref)) {
        PdfExtractor._logger.w(
          'Cyclic page /Contents reference at object $ref; '
          'stopping that branch',
        );
        return;
      }
      try {
        final parsed = _parseTopLevelValue(obj.dict);
        if (parsed is List) {
          for (final element in parsed) {
            if (element is int) {
              expandRef(element, depth + 1);
            } else {
              PdfExtractor._logger.w(
                'Indirect /Contents array object $ref contains a '
                'non-reference element; skipping it',
              );
            }
          }
        } else if (parsed is int) {
          expandRef(parsed, depth + 1);
        } else {
          PdfExtractor._logger.w(
            'Referenced /Contents object $ref is neither a stream nor '
            'an array of references; skipping it',
          );
        }
      } finally {
        expanding.remove(ref);
      }
    }

    void expandValue(dynamic value, int depth) {
      if (value is int) {
        expandRef(value, depth);
      } else if (value is List) {
        for (final element in value) {
          expandValue(element, depth + 1);
        }
      } else if (value != null) {
        PdfExtractor._logger.w(
          'Page /Contents has an unsupported value; '
          'no content streams resolved from it',
        );
      }
    }

    if (contents == null) {
      PdfExtractor._logger.w(
        'Page has no /Contents entry; no text to extract from it',
      );
      return result;
    }
    expandValue(contents, 0);
    return result;
  }

  /// Gap (in thousandths of a text-space unit, the unit of `TJ` numbers)
  /// that two fragments must jump before a space is inferred between them
  /// (#1854). Small kerning adjustments stay inside the word.
  static const num _tjWordGap = 100;

  /// Streams decoded content through the PDF lexer in operator order,
  /// following `/Name Do` into Form XObjects so text painted only inside a
  /// form is extracted. Tracks the active font (`Tf`) so strings can be
  /// decoded through the font's `/ToUnicode` CMap / `/Encoding` instead of
  /// byte-by-byte (#817), and only breaks lines on real text-position moves
  /// instead of after every show operator (#1854).
  void _appendTextFromContent(
    String content,
    dynamic resources,
    Set<int> visitedForms,
    int depth,
    _TextAccumulator out,
  ) {
    if (depth > 20) {
      PdfExtractor._logger.w(
        'Form XObject nesting too deep while extracting text; stopping',
      );
      return;
    }
    _FontInfo? activeFont;
    final operands = <Object>[];
    final lexer = _PdfLexer(content);

    _PdfToken? lastOperand() {
      if (operands.isEmpty) return null;
      final last = operands.last;
      return last is _PdfToken ? last : null;
    }

    void show(_PdfToken? token) {
      if (token == null || !token.isString) return;
      final decoded = _decodeStringToken(token.text, activeFont);
      if (decoded.isEmpty) return;
      out.write(decoded);
    }

    while (true) {
      final token = lexer.next();
      if (token.type == _PdfTokenType.eof) break;
      if (token.type == _PdfTokenType.arrayStart) {
        operands.add(_readArrayOperand(lexer));
        continue;
      }
      if (token.type != _PdfTokenType.keyword) {
        operands.add(token);
        continue;
      }
      switch (token.text) {
        case 'Tj':
          show(lastOperand());
        case 'TJ':
          final last = operands.isEmpty ? null : operands.last;
          if (last is List<_PdfToken>) {
            for (final element in last) {
              if (element.isString) {
                show(element);
              } else if (element.type == _PdfTokenType.number) {
                final adjustment = num.tryParse(element.text);
                if (adjustment != null && adjustment <= -_tjWordGap) {
                  out.space();
                }
              }
            }
          }
        case "'":
          out.lineBreak();
          show(lastOperand());
        case '"':
          out.lineBreak();
          show(lastOperand());
        case 'Tf':
          if (operands.length >= 2) {
            final name = operands[operands.length - 2];
            if (name is _PdfToken && name.type == _PdfTokenType.name) {
              activeFont = _fontForName(
                _decodePdfName(name.text.substring(1)),
                resources,
              );
            }
          }
        case 'Do':
          final name = lastOperand();
          if (name != null && name.type == _PdfTokenType.name) {
            _appendFormText(
              _decodePdfName(name.text.substring(1)),
              resources,
              visitedForms,
              depth,
              out,
            );
          }
        case 'Td':
        case 'TD':
          final ty = _operandNumber(operands, 1);
          final tx = _operandNumber(operands, 2);
          if (ty != null && ty != 0) {
            out.lineBreak();
          } else if (tx != null && tx > 0) {
            out.space();
          }
        case 'T*':
        case 'Tm':
        case 'BT':
          out.lineBreak();
        case 'BI':
          lexer.skipInlineImage();
      }
      operands.clear();
    }
  }

  /// Collects the tokens of one `[ ... ]` array operand.
  List<_PdfToken> _readArrayOperand(_PdfLexer lexer) {
    final tokens = <_PdfToken>[];
    var depth = 1;
    while (true) {
      final token = lexer.next();
      if (token.type == _PdfTokenType.eof) break;
      if (token.type == _PdfTokenType.arrayStart) depth++;
      if (token.type == _PdfTokenType.arrayEnd) {
        depth--;
        if (depth == 0) break;
      }
      tokens.add(token);
    }
    return tokens;
  }

  /// The numeric operand [fromEnd] positions from the end of [operands],
  /// or `null` when it is missing or not a number.
  static num? _operandNumber(List<Object> operands, int fromEnd) {
    if (operands.length < fromEnd) return null;
    final value = operands[operands.length - fromEnd];
    return value is _PdfToken && value.type == _PdfTokenType.number
        ? num.tryParse(value.text)
        : null;
  }

  void _appendFormText(
    String name,
    dynamic resources,
    Set<int> visitedForms,
    int depth,
    _TextAccumulator out,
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
        out,
      );
    } finally {
      visitedForms.remove(ref);
    }
  }

  String _decodeStringToken(String token, _FontInfo? font) {
    return _decodeStringBytes(_stringTokenBytes(token), font);
  }

  /// Raw bytes of a PDF string token: literal-string bytes with escapes
  /// resolved, or hex-string bytes. Keeping bytes (not pre-decoded
  /// characters) lets CID/Type0 fonts map 2-byte codes through their
  /// `/ToUnicode` CMap instead of decoding byte-by-byte into garbage.
  List<int> _stringTokenBytes(String token) {
    final trimmed = token.trim();
    if (trimmed.startsWith('(') && trimmed.endsWith(')')) {
      return _literalStringBytes(trimmed.substring(1, trimmed.length - 1));
    } else if (trimmed.startsWith('<') && trimmed.endsWith('>')) {
      return _hexStringTokenBytes(trimmed.substring(1, trimmed.length - 1));
    }
    return const <int>[];
  }

  List<int> _literalStringBytes(String s) {
    final bytes = <int>[];
    var i = 0;
    while (i < s.length) {
      final c = s[i];
      if (c == '\\' && i + 1 < s.length) {
        final n = s[i + 1];
        if (n == 'n') {
          bytes.add(0x0A);
        } else if (n == 'r') {
          bytes.add(0x0D);
        } else if (n == 't') {
          bytes.add(0x09);
        } else if (n == 'b') {
          bytes.add(0x08);
        } else if (n == 'f') {
          bytes.add(0x0C);
        } else if (n == '(') {
          bytes.add(0x28);
        } else if (n == ')') {
          bytes.add(0x29);
        } else if (n == '\\') {
          bytes.add(0x5C);
        } else if (n == '/') {
          bytes.add(0x2F);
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
          bytes.add(code & 0xFF);
          i = j;
          continue;
        } else {
          bytes.add(n.codeUnitAt(0) & 0xFF);
        }
        i += 2;
        continue;
      } else {
        bytes.add(c.codeUnitAt(0) & 0xFF);
      }
      i++;
    }
    return bytes;
  }

  List<int> _hexStringTokenBytes(String s) {
    final clean = s.replaceAll(RegExp(r'\s'), '');
    final bytes = <int>[];
    for (var i = 0; i < clean.length - 1; i += 2) {
      final byte = int.tryParse(clean.substring(i, i + 2), radix: 16);
      if (byte != null) bytes.add(byte);
    }
    return bytes;
  }

  /// Decodes string [bytes] under [font]. Without font information this is
  /// the legacy WinAnsi-ish per-byte decoding (NUL bytes dropped). With a
  /// `/ToUnicode` CMap, codes are mapped through it; unmapped codes of a
  /// composite (Type0/CID) font are dropped and flagged via
  /// [_hasUnmappedCidText] instead of leaking byte-wise garbage (#817).
  String _decodeStringBytes(List<int> bytes, _FontInfo? font) {
    if (font == null) return _decodeBytesLegacy(bytes);

    if (font.cmapByLength.isNotEmpty) {
      final lengths = <int>{
        ...font.codeLengths,
        ...font.cmapByLength.keys,
      }.toList()..sort((a, b) => b.compareTo(a));
      final buf = StringBuffer();
      var i = 0;
      while (i < bytes.length) {
        String? mapped;
        var used = 0;
        for (final length in lengths) {
          if (length <= 0 || i + length > bytes.length) continue;
          var code = 0;
          for (var k = 0; k < length; k++) {
            code = (code << 8) | bytes[i + k];
          }
          final candidate = font.cmapByLength[length]?[code];
          if (candidate != null) {
            mapped = candidate;
            used = length;
            break;
          }
        }
        if (mapped != null) {
          buf.write(mapped);
          i += used;
          continue;
        }
        if (font.isComposite) {
          _hasUnmappedCidText = true;
          final skip = lengths.isEmpty ? 2 : lengths.first;
          i += (i + skip <= bytes.length) ? skip : (bytes.length - i);
          continue;
        }
        final diff = font.differences[bytes[i]];
        buf.write(diff ?? _decodeByteOrEmpty(bytes[i]));
        i++;
      }
      return buf.toString();
    }

    if (font.isComposite) {
      // Type0/CID text without any mapping: the bytes are 2-byte codes,
      // not text. Drop them and flag the page instead of reporting the
      // byte-wise decoding (full of NULs) as successful extraction.
      if (bytes.isNotEmpty) _hasUnmappedCidText = true;
      return '';
    }

    final buf = StringBuffer();
    for (final byte in bytes) {
      final diff = font.differences[byte];
      buf.write(diff ?? _decodeByteOrEmpty(byte));
    }
    return buf.toString();
  }

  String _decodeBytesLegacy(List<int> bytes) {
    final buf = StringBuffer();
    for (final byte in bytes) {
      buf.write(_decodeByteOrEmpty(byte));
    }
    return buf.toString();
  }

  static String _decodeByteOrEmpty(int byte) {
    if (byte == 0) return '';
    return _decodeByte(byte);
  }

  // --- Font / ToUnicode handling (#817) ---

  _FontInfo? _fontForName(String name, dynamic resources) {
    final resolvedResources = _resolveDictValue(resources);
    final fontMap = resolvedResources == null
        ? null
        : _resolveDictValue(resolvedResources['/Font']);
    if (fontMap == null) {
      PdfExtractor._logger.w(
        'No /Font dictionary in resources while resolving font /$name; '
        'using legacy byte decoding',
      );
      return null;
    }
    final value = fontMap['/$name'];
    if (value == null) {
      PdfExtractor._logger.w(
        'Font /$name not found in /Resources /Font; '
        'using legacy byte decoding',
      );
      return null;
    }
    if (value is int) {
      if (_fontInfoCache.containsKey(value)) return _fontInfoCache[value];
      final obj = _objects[value];
      if (obj == null) {
        PdfExtractor._logger.w(
          'Font object $value for /$name is missing; '
          'using legacy byte decoding',
        );
        _fontInfoCache[value] = null;
        return null;
      }
      final info = _buildFontInfo(_parseDict(obj.dict));
      _fontInfoCache[value] = info;
      return info;
    }
    if (value is Map) {
      return _buildFontInfo(Map<String, dynamic>.from(value));
    }
    PdfExtractor._logger.w(
      'Font /$name has an unsupported /Font entry; '
      'using legacy byte decoding',
    );
    return null;
  }

  _FontInfo _buildFontInfo(Map<String, dynamic> dict) {
    final subtype = _nameValue(dict['/Subtype']);
    final descendantDicts = <Map<String, dynamic>>[];
    final descendants = dict['/DescendantFonts'];
    if (descendants is List) {
      for (final element in descendants) {
        final resolved = _resolveDictValue(element);
        if (resolved != null) descendantDicts.add(resolved);
      }
    } else if (descendants is int) {
      final resolved = _resolveDictValue(descendants);
      if (resolved != null) descendantDicts.add(resolved);
    }

    var cmap = _cmapFromToUnicodeValue(dict['/ToUnicode']);
    if (cmap == null) {
      for (final descendant in descendantDicts) {
        cmap = _cmapFromToUnicodeValue(descendant['/ToUnicode']);
        if (cmap != null) break;
      }
    }

    return _FontInfo(
      isComposite:
          subtype == 'Type0' ||
          subtype == 'CIDFontType0' ||
          subtype == 'CIDFontType2' ||
          descendantDicts.isNotEmpty,
      cmapByLength: cmap?.byLength ?? const <int, Map<int, String>>{},
      codeLengths: cmap?.lengths ?? const <int>{},
      differences: _encodingDifferences(dict['/Encoding']),
    );
  }

  _ToUnicodeCMap? _cmapFromToUnicodeValue(dynamic value) {
    if (value is! int) return null;
    final obj = _objects[value];
    if (obj == null) {
      PdfExtractor._logger.w(
        'Missing /ToUnicode CMap object $value; CID text cannot be mapped',
      );
      return null;
    }
    final streamBytes = obj.streamBytes;
    if (streamBytes == null) {
      PdfExtractor._logger.w(
        '/ToUnicode object $value has no stream data; '
        'CID text cannot be mapped',
      );
      return null;
    }
    final decoded = _decodeStreamBytes(streamBytes, obj.dict);
    if (decoded == null) return null;
    return _parseToUnicodeCMap(String.fromCharCodes(decoded));
  }

  Map<int, String> _encodingDifferences(dynamic encoding) {
    Map<String, dynamic>? dict;
    if (encoding is int) {
      dict = _resolveDictValue(encoding);
    } else if (encoding is Map) {
      dict = Map<String, dynamic>.from(encoding);
    }
    if (dict == null) return const <int, String>{};
    return _parseDifferences(dict['/Differences']);
  }

  Map<int, String> _parseDifferences(dynamic value) {
    final result = <int, String>{};
    if (value is! List) return result;
    int? code;
    for (final element in value) {
      if (element is int) {
        code = element;
      } else if (element is num) {
        code = element.toInt();
      } else if (element is String && element.startsWith('/') && code != null) {
        final unicode = _glyphNameToUnicode(element.substring(1));
        if (unicode.isNotEmpty) result[code] = unicode;
        code++;
      }
    }
    return result;
  }

  static String _glyphNameToUnicode(String name) {
    if (name.startsWith('uni') && name.length > 3) {
      final rest = name.substring(3);
      if (rest.length >= 4 &&
          rest.length % 4 == 0 &&
          int.tryParse(rest, radix: 16) != null) {
        final units = <int>[];
        for (var i = 0; i < rest.length; i += 4) {
          units.add(int.parse(rest.substring(i, i + 4), radix: 16));
        }
        return String.fromCharCodes(units);
      }
    }
    if (name.startsWith('u') && name.length > 1) {
      final rest = name.substring(1);
      final code = (rest.length >= 4 && rest.length <= 6)
          ? int.tryParse(rest, radix: 16)
          : null;
      if (code != null && code >= 0 && code <= 0x10FFFF) {
        return String.fromCharCode(code);
      }
    }
    if (name.length == 1) return name;
    const glyphNames = <String, String>{
      'space': ' ',
      'hyphen': '-',
      'period': '.',
      'comma': ',',
      'colon': ':',
      'semicolon': ';',
      'exclam': '!',
      'question': '?',
      'parenleft': '(',
      'parenright': ')',
      'bracketleft': '[',
      'bracketright': ']',
      'braceleft': '{',
      'braceright': '}',
      'slash': '/',
      'backslash': '\\',
      'underscore': '_',
      'quoteleft': '\u2018',
      'quoteright': '\u2019',
      'quotedblleft': '\u201C',
      'quotedblright': '\u201D',
      'emdash': '\u2014',
      'endash': '\u2013',
      'bullet': '\u2022',
      'fi': 'fi',
      'fl': 'fl',
    };
    return glyphNames[name] ?? '';
  }

  _ToUnicodeCMap _parseToUnicodeCMap(String text) {
    final byLength = <int, Map<int, String>>{};
    final lengths = <int>{};

    int srcCode(String hex) =>
        int.tryParse(hex.replaceAll(RegExp(r'\s'), ''), radix: 16) ?? 0;

    int srcLength(String hex) {
      final clean = hex.replaceAll(RegExp(r'\s'), '');
      return (clean.length + 1) ~/ 2;
    }

    String hexFor(int code, String template) {
      final clean = template.replaceAll(RegExp(r'\s'), '');
      return code.toRadixString(16).padLeft(clean.length, '0');
    }

    void put(String srcHex, String unicode) {
      final clean = srcHex.replaceAll(RegExp(r'\s'), '');
      if (clean.isEmpty) return;
      final code = int.tryParse(clean, radix: 16);
      if (code == null) return;
      final length = (clean.length + 1) ~/ 2;
      lengths.add(length);
      (byLength[length] ??= <int, String>{})[code] = unicode;
    }

    for (final m in RegExp(
      r'begincodespacerange([\s\S]*?)endcodespacerange',
    ).allMatches(text)) {
      final tokens = _cmapSectionTokens(
        m.group(1)!,
      ).whereType<String>().toList();
      for (var i = 0; i + 1 < tokens.length; i += 2) {
        lengths.add(srcLength(tokens[i]));
      }
    }

    for (final m in RegExp(
      r'beginbfchar([\s\S]*?)endbfchar',
    ).allMatches(text)) {
      final tokens = _cmapSectionTokens(m.group(1)!);
      var i = 0;
      while (i + 1 < tokens.length) {
        final src = tokens[i];
        final dst = tokens[i + 1];
        if (src is String) {
          if (dst is String) {
            put(src, _cmapDstToString(dst));
          } else if (dst is List<String>) {
            put(src, dst.map(_cmapDstToString).join());
          }
        }
        i += 2;
      }
    }

    for (final m in RegExp(
      r'beginbfrange([\s\S]*?)endbfrange',
    ).allMatches(text)) {
      final tokens = _cmapSectionTokens(m.group(1)!);
      var i = 0;
      while (i + 2 < tokens.length) {
        final src1 = tokens[i];
        final src2 = tokens[i + 1];
        final dst = tokens[i + 2];
        if (src1 is String && src2 is String) {
          final first = srcCode(src1);
          final last = srcCode(src2);
          if (dst is String) {
            final units = _cmapDstUnits(dst);
            if (units.isNotEmpty) {
              // Cap total bfrange expansion (#2317): a malformed range
              // such as `<00000000> <FFFFFFFF> <0041>` would otherwise
              // iterate ~4.3B times on the main isolate. Expansion is
              // truncated deterministically once the budget is spent;
              // unexpanded codes simply stay unmapped and are dropped
              // (and flagged) by the caller like any other unmapped CID.
              final span = last - first + 1;
              final expandCount = span <= _bfrangeBudgetRemaining
                  ? span
                  : _bfrangeBudgetRemaining;
              if (expandCount < span) {
                PdfExtractor._logger.w(
                  'ToUnicode bfrange <$src1>..<$src2> spans $span codes; '
                  'expanding only the first $expandCount within the '
                  'bfrange budget (truncated)',
                );
              }
              for (var k = 0; k < expandCount; k++) {
                final code = first + k;
                final copy = List<int>.from(units);
                copy[copy.length - 1] = units.last + k;
                put(hexFor(code, src1), String.fromCharCodes(copy));
              }
              _bfrangeBudgetRemaining -= expandCount;
            }
          } else if (dst is List<String>) {
            for (var k = 0; k < dst.length && first + k <= last; k++) {
              put(hexFor(first + k, src1), _cmapDstToString(dst[k]));
            }
          }
        }
        i += 3;
      }
    }

    return _ToUnicodeCMap(byLength, lengths);
  }

  List<Object> _cmapSectionTokens(String section) {
    final tokens = <Object>[];
    for (final m in RegExp(r'<([^>]*)>|\[([^\]]*)\]').allMatches(section)) {
      final hex = m.group(1);
      if (hex != null) {
        tokens.add(hex.replaceAll(RegExp(r'\s'), ''));
      } else {
        final inner = m.group(2)!;
        final array = <String>[];
        for (final hm in RegExp(r'<([^>]*)>').allMatches(inner)) {
          array.add(hm.group(1)!.replaceAll(RegExp(r'\s'), ''));
        }
        tokens.add(array);
      }
    }
    return tokens;
  }

  List<int> _cmapDstUnits(String hex) {
    final bytes = _hexCleanToBytes(hex);
    if (bytes.isEmpty) return const <int>[];
    if (bytes.length == 1) return <int>[bytes[0]];
    final units = <int>[];
    for (var i = 0; i + 1 < bytes.length; i += 2) {
      units.add((bytes[i] << 8) | bytes[i + 1]);
    }
    return units;
  }

  String _cmapDstToString(String hex) =>
      String.fromCharCodes(_cmapDstUnits(hex));

  static List<int> _hexCleanToBytes(String cleanHex) {
    final clean = cleanHex.replaceAll(RegExp(r'\s'), '');
    final bytes = <int>[];
    for (var i = 0; i + 1 < clean.length; i += 2) {
      final byte = int.tryParse(clean.substring(i, i + 2), radix: 16);
      if (byte != null) bytes.add(byte);
    }
    return bytes;
  }

  // --- Dictionary / reference helpers ---

  /// Maximum nesting depth the recursive-descent value parser follows
  /// (#1517). Deeper input fails as a parse error instead of overflowing
  /// the stack.
  static const int _maxValueDepth = 256;

  /// Parses a PDF value (dictionary, array, number, name, string, boolean
  /// or `null`) from [body], collapsing `n g R` indirect references to the
  /// referenced object number. Values may be nested dictionaries, arrays,
  /// names (`/Foo`), numbers, strings, booleans or `null`. Arrays of only
  /// references/numbers stay `List<int>` for the page-tree callers that
  /// rely on that shape.
  dynamic _parseTopLevelValue(String body) {
    return _parsePdfValue(_PdfLexer(body), 0);
  }

  Map<String, dynamic> _parseDict(String body) {
    final value = _parseTopLevelValue(body);
    if (value is Map<String, dynamic>) return value;
    if (value is Map) return Map<String, dynamic>.from(value);
    return <String, dynamic>{};
  }

  Map<String, dynamic> _parsePdfDictValue(_PdfLexer lexer, int depth) {
    // The opening '<<' has already been consumed.
    final result = <String, dynamic>{};
    while (true) {
      final token = lexer.next();
      if (token.type == _PdfTokenType.eof ||
          token.type == _PdfTokenType.dictEnd) {
        break;
      }
      if (token.type != _PdfTokenType.name) {
        // Malformed entry: skipping the token guarantees progress.
        continue;
      }
      result['/${_decodePdfName(token.text.substring(1))}'] = _parsePdfValue(
        lexer,
        depth + 1,
      );
    }
    return result;
  }

  dynamic _parsePdfValue(_PdfLexer lexer, int depth) {
    if (depth > _maxValueDepth) {
      throw PdfParseException(
        'PDF value nesting exceeds $_maxValueDepth levels',
      );
    }
    final token = lexer.peek();
    if (token.type == _PdfTokenType.eof ||
        token.type == _PdfTokenType.dictEnd ||
        token.type == _PdfTokenType.arrayEnd) {
      return null;
    }
    lexer.next();

    if (token.type == _PdfTokenType.dictStart) {
      return _parsePdfDictValue(lexer, depth);
    }
    if (token.type == _PdfTokenType.arrayStart) {
      final elements = <dynamic>[];
      while (true) {
        final next = lexer.peek();
        if (next.type == _PdfTokenType.eof) break;
        if (next.type == _PdfTokenType.arrayEnd) {
          lexer.next();
          break;
        }
        if (next.type == _PdfTokenType.dictEnd) {
          lexer.next(); // Stray '>>': skip it to guarantee progress.
          continue;
        }
        elements.add(_parsePdfValue(lexer, depth + 1));
      }
      return _normalizeList(elements);
    }
    if (token.type == _PdfTokenType.name) {
      return '/${_decodePdfName(token.text.substring(1))}';
    }
    if (token.isString) return token.text;
    if (token.type == _PdfTokenType.number) {
      final value = int.tryParse(token.text) ?? double.tryParse(token.text);
      // Indirect reference look-ahead: `<int> <int> R`.
      if (value is int) {
        final second = lexer.peek();
        if (second.type == _PdfTokenType.number &&
            _isUnsignedInteger(second.text)) {
          final third = lexer.peek(1);
          if (third.type == _PdfTokenType.keyword && third.text == 'R') {
            lexer.next();
            lexer.next();
          }
        }
      }
      return value;
    }
    // Keyword: booleans and null carry values, everything else is a word.
    if (token.text == 'true') return true;
    if (token.text == 'false') return false;
    if (token.text == 'null') return null;
    return token.text;
  }

  static bool _isUnsignedInteger(String text) {
    if (text.isEmpty) return false;
    for (final unit in text.codeUnits) {
      if (unit < 0x30 || unit > 0x39) return false;
    }
    return true;
  }

  dynamic _normalizeList(List<dynamic> elements) {
    if (elements.every((e) => e is int)) {
      return elements.whereType<int>().toList();
    }
    return elements;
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
    // NOTE: a raw string would not interpolate $type (the pattern would
    // literally contain "$type"); use a regular string here (#2315).
    return RegExp('/Type\\s*/${RegExp.escape(type)}(?![\\w])').hasMatch(dict);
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
  Uint8List? _applyFilters(
    Uint8List bytes,
    List<String> filters,
    Map<String, dynamic> parsed, {
    required bool isImage,
  }) {
    var current = bytes;
    for (var i = 0; i < filters.length; i++) {
      final raw = filters[i].startsWith('/')
          ? filters[i].substring(1)
          : filters[i];
      final filter = _canonicalFilter(raw);
      final context = isImage ? 'image stream' : 'content stream';
      try {
        switch (filter) {
          case 'FlateDecode':
            current = Uint8List.fromList(
              const ZLibDecoder().decodeBytes(current),
            );
            final predicted = _applyDecodeParms(
              current,
              _decodeParmsFor(parsed, i),
              parsed,
            );
            if (predicted == null) return null;
            current = predicted;
          case 'ASCII85Decode':
            current = _ascii85Decode(current);
          case 'ASCIIHexDecode':
            current = _asciiHexDecode(current);
          case 'RunLengthDecode':
            current = _runLengthDecode(current);
          case 'LZWDecode':
            final parms = _decodeParmsFor(parsed, i);
            final earlyChange = _intValue(parms['/EarlyChange']) ?? 1;
            current = _lzwDecode(current, earlyChange);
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
      } catch (e, st) {
        PdfExtractor._logger.w(
          'PDF filter $filter decoding failed in $context: $e',
          e,
          st,
        );
        return null;
      }
    }
    return current;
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

  Uint8List _ascii85Decode(Uint8List bytes) {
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
        continue;
      }
      if (b < 0x21 || b > 0x75) continue;
      tuple.add(b - 0x21);
      if (tuple.length == 5) flushTuple();
    }
    flushTuple();
    return Uint8List.fromList(out);
  }

  Uint8List _asciiHexDecode(Uint8List bytes) {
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

  Uint8List _runLengthDecode(Uint8List bytes) {
    final out = <int>[];
    var i = 0;
    while (i < bytes.length) {
      final lengthByte = bytes[i++];
      if (lengthByte == 128) break; // EOD
      if (lengthByte < 128) {
        final count = lengthByte + 1;
        final end = (i + count).clamp(0, bytes.length);
        out.addAll(bytes.sublist(i, end));
        i = end;
      } else {
        if (i >= bytes.length) break;
        final count = 257 - lengthByte;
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
  Uint8List _lzwDecode(Uint8List bytes, int earlyChange) {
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

/// Decoding information resolved for one font: whether it is a composite
/// (Type0/CID) font whose codes need a `/ToUnicode` CMap, the CMap itself
/// keyed by code length in bytes, the CMap codespace lengths, and any
/// simple-font `/Encoding /Differences` mapping (#817).
class _FontInfo {
  final bool isComposite;
  final Map<int, Map<int, String>> cmapByLength;
  final Set<int> codeLengths;
  final Map<int, String> differences;

  const _FontInfo({
    required this.isComposite,
    required this.cmapByLength,
    required this.codeLengths,
    required this.differences,
  });
}

/// A parsed `/ToUnicode` CMap: Unicode strings by code length (bytes),
/// plus every codespace length declared in the CMap.
class _ToUnicodeCMap {
  final Map<int, Map<int, String>> byLength;
  final Set<int> lengths;

  const _ToUnicodeCMap(this.byLength, this.lengths);
}

/// A single PDF object: its dictionary body and (if it is a stream) the
/// decompressed-or-raw stream bytes.
class _PdfObject {
  final int num;
  final String dict;
  final Uint8List? streamBytes;

  _PdfObject._(this.num, this.dict, this.streamBytes);

  /// Splits an indexed object body into its dictionary/value part and,
  /// when the body really is a stream object, its payload (#1857).
  ///
  /// The body is lexed: the dictionary is the balanced `<< ... >>` value,
  /// so a `stream` substring inside a string or name cannot truncate it,
  /// and a payload is only read when the `stream` keyword follows that
  /// closing `>>`. The payload length comes from a direct `/Length` entry;
  /// otherwise the `endstream` token delimits it.
  factory _PdfObject(int num, String body) {
    final lexer = _PdfLexer(body);
    final first = lexer.peek();
    if (first.type != _PdfTokenType.dictStart) {
      // Non-dictionary object (array, number, name, ...): the whole body
      // is the value and there cannot be a stream.
      return _PdfObject._(num, body, null);
    }
    lexer.next();
    var depth = 1;
    _PdfToken? close;
    _PdfToken? streamKeyword;
    while (true) {
      final token = lexer.next();
      if (token.type == _PdfTokenType.eof) break;
      if (token.type == _PdfTokenType.dictStart) depth++;
      if (token.type == _PdfTokenType.dictEnd) {
        depth--;
        if (depth == 0) {
          close = token;
          break;
        }
      }
      // Tolerate a dictionary missing its closing '>>': the stream
      // keyword itself then terminates the dictionary part.
      if (depth == 1 &&
          token.type == _PdfTokenType.keyword &&
          token.text == 'stream') {
        streamKeyword = token;
        break;
      }
    }
    final dictEnd = close?.end ?? streamKeyword?.start ?? body.length;
    final dict = body.substring(first.start, dictEnd);
    if (close != null) {
      final after = lexer.peek();
      if (after.type == _PdfTokenType.keyword && after.text == 'stream') {
        lexer.next();
        streamKeyword = after;
      }
    }
    final streamBytes = streamKeyword == null
        ? null
        : _readStreamPayload(body, streamKeyword.end, dict);
    return _PdfObject._(num, dict, streamBytes);
  }

  /// Reads the stream payload starting at [keywordEnd] (just past the
  /// `stream` keyword) for an object whose dictionary is [dict].
  static Uint8List? _readStreamPayload(
    String body,
    int keywordEnd,
    String dict,
  ) {
    var dataStart = keywordEnd;
    // Skip the EOL that follows the `stream` keyword.
    if (dataStart < body.length &&
        (body[dataStart] == '\r' || body[dataStart] == '\n')) {
      dataStart++;
      if (dataStart < body.length &&
          body[dataStart - 1] == '\r' &&
          body[dataStart] == '\n') {
        dataStart++;
      }
    }
    // A direct /Length is authoritative: it keeps trailing EOLs and any
    // 'endstream'-like bytes inside binary payloads out of the data.
    final declaredLength = _directLength(dict);
    if (declaredLength != null &&
        declaredLength >= 0 &&
        dataStart + declaredLength <= body.length) {
      return Uint8List.fromList(
        body.substring(dataStart, dataStart + declaredLength).codeUnits,
      );
    }
    // Token-scan fallback: the payload ends at the `endstream` keyword.
    final lexer = _PdfLexer(body, start: dataStart);
    while (true) {
      final token = lexer.next();
      if (token.type == _PdfTokenType.eof) return null;
      if (token.type == _PdfTokenType.keyword && token.text == 'endstream') {
        return Uint8List.fromList(
          body.substring(dataStart, token.start).codeUnits,
        );
      }
    }
  }

  /// The value of a direct `/Length` entry in [dict], or `null` when it is
  /// missing, not an integer, or an indirect reference.
  static int? _directLength(String dict) {
    final lexer = _PdfLexer(dict);
    var depth = 0;
    while (true) {
      final token = lexer.next();
      if (token.type == _PdfTokenType.eof) return null;
      if (token.type == _PdfTokenType.dictStart) {
        depth++;
        continue;
      }
      if (token.type == _PdfTokenType.dictEnd) {
        depth--;
        continue;
      }
      if (depth != 1 ||
          token.type != _PdfTokenType.name ||
          token.text != '/Length') {
        continue;
      }
      final value = lexer.peek();
      if (value.type != _PdfTokenType.number) return null;
      final length = int.tryParse(value.text);
      if (length == null) return null;
      // `/Length 10 0 R` is an indirect reference: fall back to the
      // `endstream` token scan.
      if (lexer.peek(1).type == _PdfTokenType.number &&
          lexer.peek(2).type == _PdfTokenType.keyword &&
          lexer.peek(2).text == 'R') {
        return null;
      }
      return length;
    }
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

class PdfParseException implements Exception {
  final String message;
  const PdfParseException(this.message);
  @override
  String toString() => 'PdfParseException: $message';
}
