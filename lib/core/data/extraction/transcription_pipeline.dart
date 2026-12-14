import 'dart:io' show Directory, File, InternetAddress;
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:studyking/core/data/extraction/asr_engine.dart';
import 'package:studyking/core/data/extraction/audio_chunker.dart';
import 'package:studyking/core/data/extraction/transcription_extractor.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/utils/logger.dart';

/// Resolves a hostname to its addresses. Injectable so SSRF tests can
/// script public/private DNS answers without touching the network.
typedef AudioHostResolver = Future<List<InternetAddress>> Function(String host);

class TranscriptionPipeline {
  final TranscriptionExtractor _extractor;
  final AsrEngine? _asrEngine;
  final LlmService? _llmService;
  final http.Client _httpClient;
  final AudioHostResolver _hostResolver;
  static final Logger _logger = const Logger('TranscriptionPipeline');

  static const _maxRedirects = 5;
  static const _dnsTimeout = Duration(seconds: 5);

  static const _chunkDurationSeconds = 30;
  static const _maxAsrFileSizeBytesDefault = 25 * 1024 * 1024;

  /// File size (bytes) above which ASR is chunk-decoded rather than sent whole.
  /// Configurable so the chunked path can be exercised in tests without
  /// allocating 25+ MB buffers.
  final int maxFileSizeBytes;

  TranscriptionPipeline({
    required TranscriptionExtractor extractor,
    AsrEngine? asrEngine,
    LlmService? llmService,
    http.Client? httpClient,
    AudioHostResolver? hostResolver,
    int? maxFileSizeBytes,
  })  : _extractor = extractor,
        _asrEngine = asrEngine,
        _llmService = llmService,
        _httpClient = httpClient ?? http.Client(),
        _hostResolver = hostResolver ?? InternetAddress.lookup,
        maxFileSizeBytes = maxFileSizeBytes ?? _maxAsrFileSizeBytesDefault;

  Future<TranscriptionResult> transcribe({
    required String rawContent,
    String? sourceUrl,
  }) async {
    // An empty sourceUrl (upload screen submits '' when URL input is off)
    // must not shadow a file:// rawContent: treat '' as absent, exactly
    // like null (#1082).
    final effectiveSourceUrl =
        (sourceUrl != null && sourceUrl.isNotEmpty) ? sourceUrl : null;
    final effectiveUrl = effectiveSourceUrl ?? rawContent;

    if (effectiveUrl.contains('youtube.com') || effectiveUrl.contains('youtu.be')) {
      return _transcribeYouTube(effectiveUrl);
    }

    if (effectiveUrl.startsWith('file://')) {
      return _transcribeFile(effectiveUrl.substring(7));
    }

    if (effectiveUrl.startsWith('http://') || effectiveUrl.startsWith('https://')) {
      return _transcribeUrl(effectiveUrl);
    }

    return _extractor.transcribeAudio(
      rawContent: rawContent,
      sourceUrl: effectiveSourceUrl,
    );
  }

  Future<TranscriptionResult> _transcribeYouTube(String url) async {
    _logger.d('Pipeline: processing YouTube URL');

    final transcriptResult = await _extractor.transcribeVideo(
      rawContent: url,
      sourceUrl: null,
    );
    if (transcriptResult.text.isNotEmpty) {
      return transcriptResult;
    }

    // The extractor's YouTube path already handles caption-less videos
    // (`youtube_no_transcript`), and an LLM cannot transcribe a video
    // from a URL alone — so there is no LLM fallback to apply here.
    // Re-calling the extractor with identical arguments would only
    // duplicate the failed network round trip.
    if (_llmService != null) {
      _logger.d(
        'Pipeline: YouTube transcript unavailable; LLM cannot transcribe video from URL alone',
      );
    }

    return transcriptResult;
  }

  Future<TranscriptionResult> _transcribeFile(String filePath) async {
    _logger.d('Pipeline: processing file $filePath');

    final file = File(filePath);
    if (!file.existsSync()) {
      _logger.w('Pipeline: file not found: $filePath');
      return const TranscriptionResult(
        text: '',
        extractionMethod: 'file_not_found',
      );
    }
    final fileSizeBytes = await file.length();

    if (_asrEngine != null && _asrEngine.isAvailable) {
      if (fileSizeBytes > maxFileSizeBytes) {
        _logger.d(
          'Pipeline: file size ${_mb(fileSizeBytes)} > ${_mb(maxFileSizeBytes)}, '
          'using frame-aware chunked ASR',
        );
        final chunkResult =
            await _transcribeFileChunked(filePath, fileSizeBytes);
        if (chunkResult.text.isNotEmpty) return chunkResult;
        // Unsupported format / failed chunks are specific, actionable
        // errors — preserve them rather than masking as a generic
        // size-limit failure.
        if (chunkResult.extractionMethod == 'asr_unsupported_format' ||
            chunkResult.isError) {
          return chunkResult;
        }
        // Over-sized and chunking could not recover (all chunks empty): fail
        // loud instead of re-sending the whole file (which would only hit the
        // API size limit again) or base64-encoding the entire recording for
        // an LLM that cannot hear audio.
        return _largeFileFailure(fileSizeBytes);
      }

      final asrResult = await _asrEngine.transcribeFile(filePath: filePath);
      if (asrResult.text.isNotEmpty) {
        _logger.d('Pipeline: ASR transcription successful for $filePath');
        return asrResult;
      }
      _logger.w(
        'Pipeline: ASR returned empty for $filePath, falling back to LLM',
      );
      // Small file: fall through to the extractor LLM path below.
    } else if (fileSizeBytes > maxFileSizeBytes) {
      // No ASR configured and the recording is too large to safely send to an
      // LLM (base64 inflates it ~33%). Fail loud with guidance.
      return _largeFileFailure(fileSizeBytes);
    }

    return _extractor.transcribeAudio(
      rawContent: 'file://$filePath',
      sourceUrl: null,
    );
  }

  TranscriptionResult _largeFileFailure(int fileSizeBytes) {
    final est = _estimateDurationSeconds(fileSizeBytes);
    final estStr = est > 0
        ? ' (estimated ${_formatDuration(est)})'
        : '';
    return TranscriptionResult(
      text: '',
      extractionMethod: 'asr_file_too_large',
      errorMessage: 'Audio file exceeds the ${_mb(maxFileSizeBytes)} '
          'safe chunked-transcription limit.$estStr '
          'Split the recording into shorter segments (under '
          '${_mb(maxFileSizeBytes)} each) or configure an ASR key in Settings.',
    );
  }

  double _estimateDurationSeconds(int bytes) {
    // Heuristic: assume a 128 kbps MP3 stream (a typical lecture recording).
    const bitsPerSecond = 128000;
    return (bytes * 8) / bitsPerSecond;
  }

  String _formatDuration(double seconds) {
    final s = seconds.round();
    final h = s ~/ 3600;
    final m = (s % 3600) ~/ 60;
    if (h > 0) return '${h}h ${m}m';
    return '${m}m';
  }

  String _mb(int bytes) =>
      '${(bytes / (1024 * 1024)).toStringAsFixed(1)}MB';

  Future<TranscriptionResult> _transcribeFileChunked(
    String filePath,
    int fileSizeBytes,
  ) async {
    final file = File(filePath);
    if (!file.existsSync()) {
      return const TranscriptionResult(
        text: '',
        extractionMethod: 'chunked_file_not_found',
      );
    }

    // Frame-aware splitting: each output chunk is a self-contained, decodable
    // audio file (a run of whole MP3 frames, or a complete WAV), never an
    // arbitrary byte slice that loses codec framing.
    final bytes = await file.readAsBytes();
    final chunker = AudioChunker(targetSeconds: _chunkDurationSeconds);
    final chunkResult = chunker.chunk(bytes);

    if (!chunkResult.isSuccess || chunkResult.chunks.isEmpty) {
      _logger.w(
        'Pipeline: chunker could not split audio — ${chunkResult.errorMessage}',
      );
      return TranscriptionResult(
        text: '',
        extractionMethod: 'asr_unsupported_format',
        errorMessage: chunkResult.errorMessage ??
            'Unable to chunk audio for transcription.',
      );
    }

    final tempDir = Directory.systemTemp;
    final chunkDir = Directory(
      '${tempDir.path}/transcription_chunks_${DateTime.now().millisecondsSinceEpoch}',
    );
    await chunkDir.create(recursive: true);

    final baseName = p.basenameWithoutExtension(filePath);
    final ext = p.extension(filePath);
    final chunkPaths = <String>[];

    try {
      final segments = <TranscriptionSegment>[];
      var totalOffset = 0.0;
      var index = 0;
      var failedChunks = 0;
      final failureMessages = <String>[];
      for (final chunk in chunkResult.chunks) {
        final chunkPath = '${chunkDir.path}/${baseName}_chunk_$index$ext';
        final chunkFile = File(chunkPath);
        await chunkFile.writeAsBytes(chunk.bytes);
        chunkPaths.add(chunkPath);

        final asrResult = await _asrEngine!.transcribeFile(filePath: chunkPath);
        if (asrResult.isError) {
          // An error (e.g. Whisper HTTP 429) is not silence: count it so the
          // final result is flagged instead of reported as clean success,
          // while keeping other chunks' segments.
          failedChunks++;
          failureMessages.add(asrResult.errorMessage ?? 'unknown ASR error');
          _logger.w(
            'Pipeline: ASR chunk $index failed: ${asrResult.errorMessage}',
          );
        } else if (asrResult.text.isNotEmpty) {
          if (asrResult.segments != null) {
            for (final seg in asrResult.segments!) {
              segments.add(TranscriptionSegment(
                text: seg.text,
                startSeconds: seg.startSeconds + totalOffset,
                endSeconds: seg.endSeconds + totalOffset,
                confidence: seg.confidence,
              ));
            }
          } else {
            segments.add(TranscriptionSegment(
              text: asrResult.text,
              startSeconds: totalOffset,
              endSeconds: totalOffset + chunk.durationSeconds,
              confidence: asrResult.confidence ?? 0.0,
            ));
          }
        }
        // Each chunk occupies its own slice of the timeline even when it
        // yields no text (silence, noise, a transient failure), so the offset
        // advances by the chunk's real duration — otherwise every later
        // segment shifts earlier.
        totalOffset += chunk.durationSeconds;
        index++;
      }

      if (segments.isEmpty) {
        if (failedChunks > 0) {
          return TranscriptionResult(
            text: '',
            extractionMethod: 'chunked_asr_failed',
            errorMessage:
                'ASR failed for all ${chunkResult.chunks.length} chunk(s): '
                '${failureMessages.join('; ')}',
          );
        }
        return const TranscriptionResult(
          text: '',
          extractionMethod: 'chunked_asr_empty',
        );
      }

      final fullText = segments.map((s) => s.text).join(' ');
      final avgConfidence = segments.fold<double>(
            0.0,
            (sum, s) => sum + s.confidence,
          ) /
          segments.length;

      return TranscriptionResult(
        text: fullText,
        durationSeconds: totalOffset.toInt(),
        extractionMethod:
            failedChunks > 0 ? 'chunked_asr_partial' : 'chunked_asr',
        errorMessage: failedChunks > 0
            ? '$failedChunks of ${chunkResult.chunks.length} chunk(s) '
                'failed ASR transcription: ${failureMessages.join('; ')}'
            : null,
        confidence: avgConfidence,
        segments: segments,
      );
    } catch (e, st) {
      _logger.w('Pipeline: chunked ASR failed', e, st);
      return TranscriptionResult(
        text: '',
        extractionMethod: 'chunked_asr_failed',
        errorMessage: 'Chunked ASR transcription failed: $e',
      );
    } finally {
      for (final chunkPath in chunkPaths) {
        final chunkFile = File(chunkPath);
        if (chunkFile.existsSync()) {
          await chunkFile.delete();
        }
      }
      if (chunkDir.existsSync()) {
        await chunkDir.delete();
      }
    }
  }

  Future<TranscriptionResult> _transcribeUrl(String url) async {
    _logger.d('Pipeline: processing URL $url');

    if (_asrEngine != null && _asrEngine.isAvailable) {
      final downloadedPath = await _downloadToTempFile(url);
      if (downloadedPath == null) {
        _logger.w('Pipeline: failed to download URL $url');
      } else {
        try {
          final fileSizeBytes = await File(downloadedPath).length();
          if (fileSizeBytes > maxFileSizeBytes) {
            _logger.d(
              'Pipeline: downloaded file ${_mb(fileSizeBytes)} > limit, '
              'chunking',
            );
            final chunkResult =
                await _transcribeFileChunked(downloadedPath, fileSizeBytes);
            if (chunkResult.text.isNotEmpty) return chunkResult;
            if (chunkResult.extractionMethod == 'asr_unsupported_format' ||
                chunkResult.isError) {
              return chunkResult;
            }
            return _largeFileFailure(fileSizeBytes);
          }
          final asrResult =
              await _asrEngine.transcribeFile(filePath: downloadedPath);
          if (asrResult.text.isNotEmpty) {
            _logger.d('Pipeline: ASR transcription successful for URL');
            return asrResult;
          }
          _logger.w('Pipeline: ASR returned empty for downloaded URL file');
        } finally {
          final tempFile = File(downloadedPath);
          if (tempFile.existsSync()) {
            await tempFile.delete();
          }
        }
      }
    }

    if (_llmService != null) {
      return _extractor.transcribeAudio(rawContent: url, sourceUrl: null);
    }

    return const TranscriptionResult(
      text: '',
      extractionMethod: 'pipeline_no_handler',
    );
  }

  /// Streams the audio at [url] to a temp file, aborting as soon as the
  /// accumulated bytes exceed [maxFileSizeBytes]. Returns `null` when the
  /// download fails or the ceiling is breached, so an oversized payload is
  /// rejected before/while downloading — never buffered fully in memory and
  /// only then compared. Mirrors the bounded pattern in
  /// `WebScraper.fetchPageContent`.
  Future<String?> _downloadToTempFile(String url) async {
    File? file;
    var currentUrl = url;
    try {
      // SSRF guard (#1084): automatic redirects are disabled and every
      // hop (including the first URL) is re-validated before any request
      // to it is sent, so a public URL cannot bounce us to a private host.
      for (var hop = 0; hop <= _maxRedirects; hop++) {
        final uri = Uri.tryParse(currentUrl);
        if (uri == null || !await _isAllowedAudioUrl(uri)) {
          _logger.w('Pipeline: blocked audio URL with disallowed host '
              '${uri?.host ?? '(unparsable)'}');
          return null;
        }

        final request = http.Request('GET', uri)
          ..followRedirects = false
          ..maxRedirects = 0;
        final response = await _httpClient.send(request);

        if (_isRedirectStatus(response.statusCode)) {
          final location = response.headers['location'];
          await _discardStream(response);
          if (location == null || location.isEmpty || hop == _maxRedirects) {
            _logger.w('Pipeline: rejected audio URL redirect '
                '(too many hops or missing location) from ${uri.host}');
            return null;
          }
          currentUrl = uri.resolve(location).toString();
          continue;
        }

        if (response.statusCode != 200) {
          await _discardStream(response);
          _logger.w('Pipeline: failed to download URL, status ${response.statusCode}');
          return null;
        }
        if ((response.contentLength ?? 0) > maxFileSizeBytes) {
          await _discardStream(response);
          _logger.w('Pipeline: download exceeds the ${_mb(maxFileSizeBytes)} '
              'ceiling (content-length); aborting before buffering $currentUrl');
          return null;
        }

        final contentType = response.headers['content-type'] ?? '';
        if (!_isMediaContentType(contentType, uri)) {
          await _discardStream(response);
          _logger.w('Pipeline: rejected non-media content-type '
              '"${contentType.split(';').first.trim()}" from ${uri.host}');
          return null;
        }
        final ext = _extensionFromContentType(contentType, currentUrl);

        final tempDir = Directory.systemTemp;
        final fileName =
            'downloaded_audio_${DateTime.now().millisecondsSinceEpoch}$ext';
        final filePath = '${tempDir.path}/$fileName';
        file = File(filePath);
        final sink = file.openWrite();
        try {
          var total = 0;
          await for (final chunk in response.stream) {
            total += chunk.length;
            if (total > maxFileSizeBytes) {
              _logger.w('Pipeline: download exceeds the ${_mb(maxFileSizeBytes)} '
                  'ceiling while streaming; aborting $currentUrl');
              await sink.close();
              file = null;
              await File(filePath).delete();
              return null;
            }
            sink.add(chunk);
          }
          await sink.close();
        } catch (e) {
          await sink.close();
          rethrow;
        }

        _logger.d('Pipeline: downloaded URL to $filePath');
        file = null;
        return filePath;
      }
      return null;
    } catch (e) {
      _logger.w('Pipeline: failed to download URL', e);
      if (file != null && file.existsSync()) {
        await file.delete();
      }
      return null;
    }
  }

  /// SSRF guard for audio URL downloads (#1084). Only public HTTPS URLs
  /// are fetched: plaintext, userinfo, loopback/private/link-local/
  /// reserved hosts (literal or resolved) are rejected before any
  /// request is sent. Stricter than `isAllowedEndpoint`, which permits
  /// any HTTPS host (including `https://127.0.0.1`) because LLM
  /// endpoints are operator-configured, whereas audio URLs are
  /// user-supplied content whose bytes are uploaded to an ASR provider.
  Future<bool> _isAllowedAudioUrl(Uri uri) async {
    if (uri.scheme != 'https' ||
        !uri.hasAuthority ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty) {
      return false;
    }
    final host = uri.host.toLowerCase();
    final bareHost =
        host.endsWith('.') ? host.substring(0, host.length - 1) : host;
    if (_isBlockedHostLiteral(bareHost)) return false;
    // IP literals were fully validated above; hostnames still need DNS.
    if (_parseIpv4(bareHost) != null || bareHost.contains(':')) return true;
    try {
      final addresses = await _hostResolver(bareHost).timeout(_dnsTimeout);
      if (addresses.isEmpty) return false;
      // Validate every resolved address: one private answer poisons
      // the whole hostname (DNS rebinding / round-robin guard).
      return !addresses.any(_isBlockedAddress);
    } catch (e, st) {
      _logger.w(
        'Pipeline: DNS resolution failed for audio URL host $bareHost',
        e,
        st,
      );
      return false;
    }
  }

  bool _isBlockedHostLiteral(String host) {
    if (host.isEmpty ||
        host == 'localhost' ||
        host.endsWith('.localhost') ||
        host.endsWith('.local') ||
        host.endsWith('.internal')) {
      return true;
    }
    if (host.contains(':')) {
      final address = InternetAddress.tryParse(host);
      return address == null || _isBlockedAddress(address);
    }
    final ipv4 = _parseIpv4(host);
    if (ipv4 != null) return _isBlockedIpv4(ipv4);
    // Non-canonical numeric IPv4 forms (127.1, 2130706433, 0x7f000001,
    // 0177.0.0.1) must never reach a resolver that might reinterpret
    // them as a loopback/private address.
    if (RegExp(r'^[0-9.]+$').hasMatch(host) ||
        RegExp(r'^0x[0-9a-f]+$').hasMatch(host) ||
        host.split('.').any((part) => part.startsWith('0x'))) {
      return true;
    }
    // Single-label names (intranet hosts) are internal by definition.
    return !host.contains('.');
  }

  /// Strict canonical dotted-quad parse; leading zeros are rejected so
  /// octal reinterpretations cannot slip through.
  List<int>? _parseIpv4(String host) {
    final parts = host.split('.');
    if (parts.length != 4) return null;
    final octets = <int>[];
    for (final part in parts) {
      if (!RegExp(r'^(0|[1-9][0-9]{0,2})$').hasMatch(part)) return null;
      final value = int.parse(part);
      if (value > 255) return null;
      octets.add(value);
    }
    return octets;
  }

  bool _isBlockedIpv4(List<int> b) {
    final a = b[0];
    final second = b[1];
    return a == 0 || // 0.0.0.0/8 "this host on this network"
        a == 10 || // private
        a == 127 || // loopback
        (a == 172 && second >= 16 && second <= 31) || // private
        (a == 192 && second == 168) || // private
        (a == 192 && second == 0 && b[2] == 0) || // 192.0.0.0/24
        (a == 192 && second == 0 && b[2] == 2) || // TEST-NET-1
        (a == 198 && second == 51 && b[2] == 100) || // TEST-NET-2
        (a == 203 && second == 0 && b[2] == 113) || // TEST-NET-3
        (a == 198 && (second == 18 || second == 19)) || // benchmarking
        (a == 169 && second == 254) || // link-local (cloud metadata)
        (a == 100 && second >= 64 && second <= 127) || // CGNAT shared
        a >= 224; // multicast + reserved + broadcast
  }

  bool _isBlockedAddress(InternetAddress address) {
    if (address.isLoopback || address.isLinkLocal || address.isMulticast) {
      return true;
    }
    final raw = address.rawAddress;
    if (raw.length == 4) return _isBlockedIpv4(raw);
    if (raw.length != 16) return true;
    if (raw.every((byte) => byte == 0)) return true; // :: unspecified
    final first12Zero = raw.take(12).every((byte) => byte == 0);
    final mapped = raw.take(10).every((byte) => byte == 0) &&
        raw[10] == 0xff &&
        raw[11] == 0xff;
    // ::ffff:a.b.c.d and ::a.b.c.d embed an IPv4 address to re-check.
    if (mapped || first12Zero) {
      return _isBlockedIpv4(raw.sublist(12));
    }
    return (raw[0] == 0xfe && (raw[1] & 0xc0) == 0x80) || // fe80::/10
        (raw[0] & 0xfe) == 0xfc || // fc00::/7 unique-local
        raw[0] == 0xff || // multicast
        (raw[0] == 0x20 &&
            raw[1] == 0x01 &&
            raw[2] == 0x0d &&
            raw[3] == 0xb8); // 2001:db8::/32 documentation
  }

  bool _isRedirectStatus(int statusCode) =>
      statusCode == 301 ||
      statusCode == 302 ||
      statusCode == 303 ||
      statusCode == 307 ||
      statusCode == 308;

  bool _isMediaContentType(String contentType, Uri uri) {
    final mediaType = contentType.split(';').first.trim().toLowerCase();
    if (mediaType.isEmpty) {
      final ext = p.extension(uri.path).toLowerCase();
      return ['.mp3', '.wav', '.ogg', '.m4a', '.webm', '.mp4', '.flac', '.aac', '.opus']
          .contains(ext);
    }
    return mediaType.startsWith('audio/') ||
        mediaType.startsWith('video/') ||
        mediaType == 'application/octet-stream' ||
        mediaType == 'binary/octet-stream';
  }

  Future<void> _discardStream(http.StreamedResponse response) async {
    await response.stream.listen(null).cancel();
  }

  String _extensionFromContentType(String contentType, String url) {
    if (contentType.contains('audio/mpeg') || contentType.contains('audio/mp3')) {
      return '.mp3';
    }
    if (contentType.contains('audio/wav') || contentType.contains('audio/x-wav')) {
      return '.wav';
    }
    if (contentType.contains('audio/ogg')) {
      return '.ogg';
    }
    if (contentType.contains('audio/mp4') || contentType.contains('audio/m4a')) {
      return '.m4a';
    }
    if (contentType.contains('audio/webm')) {
      return '.webm';
    }

    final urlPath = Uri.tryParse(url)?.path ?? '';
    final urlExt = p.extension(urlPath).toLowerCase();
    if (['.mp3', '.wav', '.ogg', '.m4a', '.webm', '.mp4'].contains(urlExt)) {
      return urlExt;
    }

    return '.mp3';
  }

  void dispose() {
    _httpClient.close();
  }
}
