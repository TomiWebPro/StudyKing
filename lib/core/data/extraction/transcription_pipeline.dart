import 'dart:async' show TimeoutException;
import 'dart:io' show Directory, File;
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:studyking/core/constants/timeouts.dart';
import 'package:studyking/core/data/extraction/asr_engine.dart';
import 'package:studyking/core/data/extraction/audio_chunker.dart';
import 'package:studyking/core/data/extraction/transcription_extractor.dart';
import 'package:studyking/core/data/extraction/youtube_url.dart';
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

  /// HTTP status when the server answered with a non-200 response.
  final int? statusCode;

  /// Underlying error for a network/stream failure.
  final String? errorMessage;

  const _DownloadResult._({
    this.filePath,
    this.tooLargeSizeBytes,
    this.timedOut = false,
    this.statusCode,
    this.errorMessage,
  });

  const _DownloadResult.success(String path) : this._(filePath: path);

  const _DownloadResult.tooLarge(int sizeBytes)
      : this._(tooLargeSizeBytes: sizeBytes);

  const _DownloadResult.timeout() : this._(timedOut: true);

  const _DownloadResult.failed({int? statusCode, String? errorMessage})
      : this._(statusCode: statusCode, errorMessage: errorMessage);

  bool get isSuccess => filePath != null;
}

class TranscriptionPipeline {
  final TranscriptionExtractor _extractor;
  final AsrEngine? _asrEngine;
  final LlmService? _llmService;
  final http.Client _httpClient;

  /// Whether [_httpClient] was created internally (and must be closed by
  /// [dispose]) rather than injected by the caller.
  final bool _ownsClient;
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

  /// Timeout applied to the download send and to idle gaps in the byte
  /// stream, mirroring `WebScraper`'s use of [Timeouts.apiCall].
  final Duration downloadTimeout;

  TranscriptionPipeline({
    required TranscriptionExtractor extractor,
    AsrEngine? asrEngine,
    LlmService? llmService,
    http.Client? httpClient,
    int? maxFileSizeBytes,
    int? maxDownloadBytes,
    Duration? downloadTimeout,
  })  : _extractor = extractor,
        _asrEngine = asrEngine,
        _llmService = llmService,
        _httpClient = httpClient ?? http.Client(),
        _ownsClient = httpClient == null,
        maxFileSizeBytes = maxFileSizeBytes ?? _maxAsrFileSizeBytesDefault,
        maxDownloadBytes = maxDownloadBytes ?? _maxDownloadBytesDefault,
        downloadTimeout = downloadTimeout ?? Timeouts.apiCall;

  Future<TranscriptionResult> transcribe({
    required String rawContent,
    String? sourceUrl,
  }) async {
    final effectiveUrl = sourceUrl ?? rawContent;

    if (isYouTubeUrl(effectiveUrl)) {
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
        // Preserve the chunker/ASR's specific outcome (unsupported format,
        // all-empty or all-failed ASR): the chunker succeeded, so a generic
        // size-limit error would be false and unactionable.
        if (chunkResult.extractionMethod == 'asr_unsupported_format' ||
            chunkResult.isError) {
          return chunkResult;
        }
        // Over-sized and chunking could not recover: fail loud instead of
        // re-sending the whole file (which would only hit the API size limit
        // again) or base64-encoding the entire recording for an LLM that
        // cannot hear audio. Silent recordings never reach here — the
        // chunked path now reports them as `chunked_asr_empty` (#1640),
        // which the `isError` check above returns as-is.
        return _largeFileFailure(fileSizeBytes);
      }

      final asrResult = await _asrEngine.transcribeFile(filePath: filePath);
      // #1634: an ASR error (e.g. HTTP 429) is not an empty transcript —
      // return it as-is instead of re-running ASR in the extractor and
      // paying for an LLM pass over the recording.
      if (asrResult.isError) {
        _logger.w(
          'Pipeline: ASR failed for $filePath: ${asrResult.errorMessage}',
        );
        return asrResult;
      }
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

  /// Explicit failure for an audio URL download that failed after the ASR
  /// path was selected. Without this the caller would fall through to
  /// `pipeline_no_handler`, which reads as "unsupported input" and hides a
  /// network/HTTP cause the user can act on.
  TranscriptionResult _downloadFailedFailure(_DownloadResult download) {
    final detail = download.statusCode != null
        ? 'HTTP ${download.statusCode}'
        : download.errorMessage ?? 'network error';
    return TranscriptionResult(
      text: '',
      extractionMethod: 'audio_download_failed',
      errorMessage: 'Failed to download audio from the URL ($detail). '
          'Check the URL or your connection, or download the file locally '
          'and import it instead.',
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

    // Frame-aware splitting, streamed (#1388): each output chunk is a
    // self-contained, decodable audio file (a run of whole MP3 frames, or a
    // complete WAV), never an arbitrary byte slice that loses codec framing.
    // Chunks are produced, written, transcribed and deleted one at a time —
    // the whole recording and every chunk are never held in memory at once.
    final chunker = AudioChunker(targetSeconds: _chunkDurationSeconds);

    final tempDir = Directory.systemTemp;
    final chunkDir = Directory(
      '${tempDir.path}/transcription_chunks_${DateTime.now().millisecondsSinceEpoch}',
    );
    await chunkDir.create(recursive: true);

    final baseName = p.basenameWithoutExtension(filePath);
    final ext = p.extension(filePath);

    try {
      final segments = <TranscriptionSegment>[];
      var totalOffset = 0.0;
      var index = 0;
      var failedChunks = 0;
      final failureMessages = <String>[];

      final summary = await chunker.forEachChunk(file.openRead(), (
        chunk,
      ) async {
        final chunkPath = '${chunkDir.path}/${baseName}_chunk_$index$ext';
        final chunkFile = File(chunkPath);
        try {
          await chunkFile.writeAsBytes(chunk.bytes);

          final asrResult = await _asrEngine!.transcribeFile(
            filePath: chunkPath,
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
            // #1521: an empty segments list means "no segment detail", not
            // "no text" — fall back to one segment carrying the chunk text.
            final segs = asrResult.segments;
            if (segs != null && segs.isNotEmpty) {
              for (final seg in segs) {
                segments.add(
                  TranscriptionSegment(
                    text: seg.text,
                    startSeconds: seg.startSeconds + totalOffset,
                    endSeconds: seg.endSeconds + totalOffset,
                    confidence: seg.confidence,
                  ),
                );
              }
            } else {
              segments.add(
                TranscriptionSegment(
                  text: asrResult.text,
                  startSeconds: totalOffset,
                  endSeconds: totalOffset + chunk.durationSeconds,
                  confidence: asrResult.confidence,
                ),
              );
            }
          }
        } finally {
          // Drop each chunk file as soon as it is transcribed (#1388).
          if (chunkFile.existsSync()) {
            await chunkFile.delete();
          }
        }
        // Each chunk occupies its own slice of the timeline even when it
        // yields no text (silence, noise, a transient failure), so the offset
        // advances by the chunk's real duration — otherwise every later
        // segment shifts earlier.
        totalOffset += chunk.durationSeconds;
        index++;
      });

      if (summary.errorMessage != null && index == 0) {
        _logger.w(
          'Pipeline: chunker could not split audio — ${summary.errorMessage}',
        );
        return TranscriptionResult(
          text: '',
          extractionMethod: 'asr_unsupported_format',
          errorMessage:
              summary.errorMessage ??
              'Unable to chunk audio for transcription.',
        );
      }
      if (index == 0) {
        _logger.w('Pipeline: chunker produced no chunks');
        return const TranscriptionResult(
          text: '',
          extractionMethod: 'asr_unsupported_format',
          errorMessage: 'Unable to chunk audio for transcription.',
        );
      }

      if (segments.isEmpty) {
        if (failedChunks > 0) {
          return TranscriptionResult(
            text: '',
            extractionMethod: 'chunked_asr_failed',
            errorMessage:
                'ASR failed for all $index chunk(s): '
                '${failureMessages.join('; ')}',
          );
        }
        // #1640: every chunk transcribed successfully but yielded no speech.
        // Carry an honest errorMessage so callers return this as-is instead
        // of masking it as a file-size-limit failure.
        return const TranscriptionResult(
          text: '',
          extractionMethod: 'chunked_asr_empty',
          errorMessage:
              'No speech detected in the recording. '
              'The audio may be silent or contain no speech.',
        );
      }

      final fullText = segments.map((s) => s.text).join(' ');
      // Segments whose ASR backend reported no confidence (null) must not
      // dilute the average as if they were 0.0 (or inflate it as 1.0).
      final confidences =
          segments.map((s) => s.confidence).whereType<double>().toList();
      final avgConfidence = confidences.isEmpty
          ? null
          : confidences.reduce((a, b) => a + b) / confidences.length;

      return TranscriptionResult(
        text: fullText,
        durationSeconds: totalOffset.toInt(),
        extractionMethod: failedChunks > 0
            ? 'chunked_asr_partial'
            : 'chunked_asr',
        errorMessage: failedChunks > 0
            ? '$failedChunks of $index chunk(s) '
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
      if (chunkDir.existsSync()) {
        await chunkDir.delete();
      }
    }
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
        return _downloadFailedFailure(download);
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
          // #1634 (same rule as the local-file path): an ASR error is
          // returned as-is, not retried and handed to the LLM.
          if (asrResult.isError) {
            _logger.w(
              'Pipeline: ASR failed for downloaded URL file: '
              '${asrResult.errorMessage}',
            );
            return asrResult;
          }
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
        return _DownloadResult.failed(statusCode: response.statusCode);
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
      return _DownloadResult.failed(errorMessage: e.toString());
    }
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

  /// Closes the internally created HTTP client, if any. An injected client
  /// remains owned (and closed) by its caller, and the shared extractor/ASR
  /// engine are owned by their providers.
  void dispose() {
    if (_ownsClient) _httpClient.close();
  }
}
