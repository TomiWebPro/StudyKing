import 'dart:async' show TimeoutException;
import 'dart:io' show Directory, File;
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:studyking/core/constants/timeouts.dart';
import 'package:studyking/core/data/extraction/asr_engine.dart';
import 'package:studyking/core/data/extraction/audio_chunker.dart';
import 'package:studyking/core/data/extraction/transcription_extractor.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/utils/logger.dart';

/// Outcome of `TranscriptionPipeline._downloadToTempFile`.
///
/// Distinguishes the too-large and timeout cases from a generic failure so
/// [TranscriptionPipeline._transcribeUrl] can surface an explicit size or
/// timeout error instead of silently falling through to the text-LLM
/// extractor (which cannot hear audio) or `pipeline_no_handler`.
class _DownloadResult {
  final String? filePath;

  /// Declared/observed download size when the download ceiling was breached.
  final int? tooLargeSizeBytes;

  /// True when the send or the byte stream exceeded the download timeout.
  final bool timedOut;

  const _DownloadResult._({
    this.filePath,
    this.tooLargeSizeBytes,
    this.timedOut = false,
  });

  const _DownloadResult.success(String path) : this._(filePath: path);

  const _DownloadResult.tooLarge(int sizeBytes)
      : this._(tooLargeSizeBytes: sizeBytes);

  const _DownloadResult.timeout() : this._(timedOut: true);

  const _DownloadResult.failed() : this._();

  bool get isSuccess => filePath != null;
}

class TranscriptionPipeline {
  final TranscriptionExtractor _extractor;
  final AsrEngine? _asrEngine;
  final LlmService? _llmService;
  final http.Client _httpClient;
  static final Logger _logger = const Logger('TranscriptionPipeline');

  static const _chunkDurationSeconds = 30;
  static const _maxAsrFileSizeBytesDefault = 25 * 1024 * 1024;

  /// Default ceiling (bytes) for downloading an audio URL to a temp file.
  ///
  /// Deliberately much larger than [maxFileSizeBytes]: files between the two
  /// ceilings are downloaded and then chunk-transcribed, so the chunked URL
  /// path is reachable. The ceiling bounds disk use for multi-hour lecture
  /// recordings (~200 MB at 128 kbps is roughly 3.5 hours of audio).
  static const _maxDownloadBytesDefault = 200 * 1024 * 1024;

  /// File size (bytes) above which ASR is chunk-decoded rather than sent whole.
  /// Configurable so the chunked path can be exercised in tests without
  /// allocating 25+ MB buffers.
  final int maxFileSizeBytes;

  /// Download ceiling (bytes) for audio URLs; see [_maxDownloadBytesDefault].
  /// Configurable so the too-large and chunked URL paths can be exercised in
  /// tests without allocating hundreds of MB.
  final int maxDownloadBytes;

  /// Ceiling (bytes) for attempting an unsplittable container (MP4/M4A/WebM)
  /// whole against ASR. Such containers cannot be chunked without a
  /// demuxer, but the ASR backend can decode them; a self-hosted server
  /// without the cloud 25 MB limit then still yields a transcript. Bounded so
  /// a hopeless multi-hundred-MB upload is not attempted.
  final int maxWholeFileAttemptBytes;

  static const _maxWholeFileAttemptBytesDefault = 100 * 1024 * 1024;

  /// Timeout applied to the download send and to idle gaps in the byte
  /// stream, mirroring `WebScraper`'s use of [Timeouts.apiCall].
  final Duration downloadTimeout;

  /// ISO-639-1 language hint (e.g. `en`) forwarded to the ASR engine so each
  /// chunk is decoded in the student's language instead of auto-detecting
  /// per 30 s chunk (which can mix languages inside one lecture).
  final String? localeName;

  TranscriptionPipeline({
    required TranscriptionExtractor extractor,
    AsrEngine? asrEngine,
    LlmService? llmService,
    http.Client? httpClient,
    int? maxFileSizeBytes,
    int? maxDownloadBytes,
    int? maxWholeFileAttemptBytes,
    Duration? downloadTimeout,
    this.localeName,
  })  : _extractor = extractor,
        _asrEngine = asrEngine,
        _llmService = llmService,
        _httpClient = httpClient ?? http.Client(),
        maxFileSizeBytes = maxFileSizeBytes ?? _maxAsrFileSizeBytesDefault,
        maxDownloadBytes = maxDownloadBytes ?? _maxDownloadBytesDefault,
        maxWholeFileAttemptBytes =
            maxWholeFileAttemptBytes ?? _maxWholeFileAttemptBytesDefault,
        downloadTimeout = downloadTimeout ?? Timeouts.apiCall;

  Future<TranscriptionResult> transcribe({
    required String rawContent,
    String? sourceUrl,
  }) async {
    final effectiveUrl = sourceUrl ?? rawContent;

    if (effectiveUrl.contains('youtube.com') || effectiveUrl.contains('youtu.be')) {
      return _transcribeYouTube(effectiveUrl);
    }

    if (effectiveUrl.startsWith('file://')) {
      return _transcribeFile(effectiveUrl.substring(7));
    }

    if (effectiveUrl.startsWith('http://') || effectiveUrl.startsWith('https://')) {
      return _transcribeUrl(effectiveUrl);
    }

    return _extractor.transcribeAudio(rawContent: rawContent, sourceUrl: sourceUrl);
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

      final asrResult = await _asrEngine.transcribeFile(
        filePath: filePath,
        language: localeName,
      );
      if (asrResult.text.isNotEmpty) {
        _logger.d('Pipeline: ASR transcription successful for $filePath');
        return asrResult;
      }
      if (asrResult.isError) {
        // Preserve the ASR failure (e.g. Whisper 429) instead of masking it
        // as an empty result behind an LLM fallback.
        _logger.w(
          'Pipeline: ASR failed for $filePath: ${asrResult.errorMessage}',
        );
        return asrResult;
      }
      _logger.w(
        'Pipeline: ASR returned empty for $filePath, falling back to LLM',
      );
      // Go straight to the LLM-only file path: the extractor holds the same
      // ASR engine instance in production, so routing through
      // `transcribeAudio('file://...')` would re-run the identical ASR call
      // a second time (double cost/latency) before reaching the LLM.
      return _extractor.transcribeFileWithLlm(filePath);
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

  /// Explicit failure for an audio URL whose size exceeds the download
  /// ceiling ([maxDownloadBytes]). Returned directly instead of falling
  /// through to the text-LLM extractor, which cannot hear audio.
  TranscriptionResult _downloadTooLargeFailure(int sizeBytes) {
    return TranscriptionResult(
      text: '',
      extractionMethod: 'audio_url_too_large',
      errorMessage: 'Audio URL is too large to download for transcription '
          '(${_mb(sizeBytes)} exceeds the ${_mb(maxDownloadBytes)} '
          'download limit). Download a shorter segment of the recording or '
          'trim it before importing.',
    );
  }

  /// Explicit failure for a stalled audio URL download.
  TranscriptionResult _downloadTimeoutFailure() {
    return TranscriptionResult(
      text: '',
      extractionMethod: 'audio_download_timeout',
      errorMessage: 'Timed out downloading audio from the URL. The server '
          'may be slow or unavailable; try again, or download the file '
          'locally and import it instead.',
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
      // MP4/M4A and WebM (and a malformed Ogg) cannot be split without a
      // demuxer, but the ASR backend can decode them whole. Attempt that
      // once within a raised ceiling instead of failing outright, so a
      // self-hosted server without the cloud size limit still transcribes
      // the recording.
      final container = AudioChunker.detectContainer(bytes);
      if (container == AudioContainer.mp4 ||
          container == AudioContainer.webm ||
          container == AudioContainer.ogg) {
        return _transcribeWholeFile(
          filePath: filePath,
          fileSizeBytes: fileSizeBytes,
          chunkError: chunkResult.errorMessage,
        );
      }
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

        final asrResult = await _asrEngine!.transcribeFile(
          filePath: chunkPath,
          language: localeName,
        );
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

  /// Sends an unsplittable container (MP4/M4A/WebM) whole to the ASR backend.
  ///
  /// The chunker cannot cut these without a demuxer, but the backend can
  /// decode them; this is the only path to a transcript for such recordings.
  /// It is bounded by [maxWholeFileAttemptBytes] and always returns a
  /// specific, actionable error when the attempt fails too.
  Future<TranscriptionResult> _transcribeWholeFile({
    required String filePath,
    required int fileSizeBytes,
    String? chunkError,
  }) async {
    final guidance = chunkError ?? 'Audio container cannot be split.';
    if (fileSizeBytes > maxWholeFileAttemptBytes) {
      return TranscriptionResult(
        text: '',
        extractionMethod: 'asr_unsupported_format',
        errorMessage: '$guidance The recording is ${_mb(fileSizeBytes)}, '
            'above the ${_mb(maxWholeFileAttemptBytes)} whole-file ASR '
            'attempt limit.',
      );
    }

    _logger.d(
      'Pipeline: attempting whole-file ASR for unsplittable container '
      '(${_mb(fileSizeBytes)})',
    );
    final whole = await _asrEngine!.transcribeFile(
      filePath: filePath,
      language: localeName,
    );
    if (whole.text.isNotEmpty) return whole;

    return TranscriptionResult(
      text: '',
      extractionMethod: 'asr_container_unsupported',
      errorMessage: '$guidance Sending the file whole to ASR also failed '
          '(${whole.errorMessage ?? whole.extractionMethod}). Convert the '
          'recording to MP3 or WAV, or split it into shorter segments.',
    );
  }

  Future<TranscriptionResult> _transcribeUrl(String url) async {
    _logger.d('Pipeline: processing URL $url');

    if (_asrEngine != null && _asrEngine.isAvailable) {
      final download = await _downloadToTempFile(url);
      if (download.timedOut) {
        _logger.w('Pipeline: download timed out for URL $url');
        return _downloadTimeoutFailure();
      }
      if (download.tooLargeSizeBytes != null) {
        _logger.w(
          'Pipeline: audio URL $url exceeds the download limit '
          '(${_mb(download.tooLargeSizeBytes!)})',
        );
        return _downloadTooLargeFailure(download.tooLargeSizeBytes!);
      }
      final downloadedPath = download.filePath;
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
          final asrResult = await _asrEngine.transcribeFile(
            filePath: downloadedPath,
            language: localeName,
          );
          if (asrResult.text.isNotEmpty) {
            _logger.d('Pipeline: ASR transcription successful for URL');
            return asrResult;
          }
          if (asrResult.isError) {
            // Preserve the ASR failure instead of masking it as empty
            // behind the LLM/no-handler fall-through below.
            _logger.w(
              'Pipeline: ASR failed for downloaded URL file: '
              '${asrResult.errorMessage}',
            );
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
  /// accumulated bytes exceed [maxDownloadBytes] — a ceiling deliberately
  /// separate from (and larger than) [maxFileSizeBytes], so oversized audio
  /// URLs actually reach the chunked-transcription branch in [_transcribeUrl]
  /// instead of being rejected at the download stage. An oversized payload
  /// is rejected before/while downloading — never buffered fully in memory
  /// and only then compared. The send and idle gaps in the byte stream are
  /// bounded by [downloadTimeout], mirroring `WebScraper.fetchPageContent`.
  Future<_DownloadResult> _downloadToTempFile(String url) async {
    File? file;
    try {
      final request = http.Request('GET', Uri.parse(url));
      final response =
          await _httpClient.send(request).timeout(downloadTimeout);
      if (response.statusCode != 200) {
        await response.stream.listen(null).cancel();
        _logger.w('Pipeline: failed to download URL, status ${response.statusCode}');
        return const _DownloadResult.failed();
      }
      if ((response.contentLength ?? 0) > maxDownloadBytes) {
        await response.stream.listen(null).cancel();
        _logger.w('Pipeline: download exceeds the ${_mb(maxDownloadBytes)} '
            'ceiling (content-length); aborting before buffering $url');
        return _DownloadResult.tooLarge(response.contentLength!);
      }

      final contentType = response.headers['content-type'] ?? '';
      final ext = _extensionFromContentType(contentType, url);

      final tempDir = Directory.systemTemp;
      final fileName =
          'downloaded_audio_${DateTime.now().millisecondsSinceEpoch}$ext';
      final filePath = '${tempDir.path}/$fileName';
      file = File(filePath);
      final sink = file.openWrite();
      try {
        var total = 0;
        await for (final chunk in response.stream.timeout(downloadTimeout)) {
          total += chunk.length;
          if (total > maxDownloadBytes) {
            _logger.w('Pipeline: download exceeds the ${_mb(maxDownloadBytes)} '
                'ceiling while streaming; aborting $url');
            await sink.close();
            file = null;
            await File(filePath).delete();
            return _DownloadResult.tooLarge(total);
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
      return _DownloadResult.success(filePath);
    } on TimeoutException catch (e) {
      _logger.w('Pipeline: download timed out', e);
      if (file != null && file.existsSync()) {
        await file.delete();
      }
      return const _DownloadResult.timeout();
    } catch (e) {
      _logger.w('Pipeline: failed to download URL', e);
      if (file != null && file.existsSync()) {
        await file.delete();
      }
      return const _DownloadResult.failed();
    }
  }

  /// MIME type (lowercase, parameters stripped) → media container extension.
  ///
  /// Covers every audio type Whisper accepts plus the video containers the
  /// upload picker allows, so downloaded bytes are never mislabelled as
  /// `.mp3` just because their Content-Type was not in a short list.
  static const Map<String, String> _contentTypeExtensions = {
    'audio/mpeg': '.mp3',
    'audio/mp3': '.mp3',
    'audio/mpeg3': '.mp3',
    'audio/x-mpeg': '.mp3',
    'audio/mpga': '.mp3',
    'audio/wav': '.wav',
    'audio/x-wav': '.wav',
    'audio/wave': '.wav',
    'audio/vnd.wave': '.wav',
    'audio/ogg': '.ogg',
    'audio/oga': '.ogg',
    'audio/opus': '.ogg',
    'application/ogg': '.ogg',
    'video/ogg': '.ogg',
    'audio/mp4': '.m4a',
    'audio/m4a': '.m4a',
    'audio/x-m4a': '.m4a',
    'audio/aac': '.aac',
    'audio/aacp': '.aac',
    'audio/flac': '.flac',
    'audio/x-flac': '.flac',
    'audio/webm': '.webm',
    'video/mp4': '.mp4',
    'video/webm': '.webm',
    'video/quicktime': '.mov',
    'video/mpeg': '.mpg',
    'video/x-matroska': '.mkv',
    'audio/x-matroska': '.mka',
  };

  String _extensionFromContentType(String contentType, String url) {
    // Strip parameters (`audio/mpeg; charset=...`) and case before lookup so
    // every declared type maps to the extension of its real container.
    final mimeType = contentType.split(';').first.trim().toLowerCase();
    final mapped = _contentTypeExtensions[mimeType];
    if (mapped != null) return mapped;

    final urlPath = Uri.tryParse(url)?.path ?? '';
    final urlExt = p.extension(urlPath).toLowerCase();
    if ([
      '.mp3',
      '.wav',
      '.ogg',
      '.oga',
      '.m4a',
      '.webm',
      '.mp4',
      '.aac',
      '.flac',
      '.mov',
    ].contains(urlExt)) {
      return urlExt;
    }

    return '.mp3';
  }

  void dispose() {
    _httpClient.close();
  }
}
