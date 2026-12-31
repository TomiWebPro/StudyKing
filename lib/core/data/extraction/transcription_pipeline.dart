import 'dart:async' show TimeoutException;
import 'dart:io' show Directory, File, InternetAddress;
import 'dart:math' show min;
import 'dart:typed_data' show Uint8List;
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:studyking/core/constants/timeouts.dart';
import 'package:studyking/core/data/extraction/asr_engine.dart';
import 'package:studyking/core/data/extraction/audio_chunker.dart';
import 'package:studyking/core/data/extraction/transcription_extractor.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/data/extraction/youtube_url.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/utils/bounded_body_stream.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/number_format_utils.dart';
import 'package:studyking/core/utils/secret_redaction.dart';
import 'package:studyking/core/utils/ssrf_guard.dart';
import 'package:studyking/core/utils/string_extensions.dart';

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

  /// Underlying error for a network/stream failure, for logs only.
  final String? technicalDetail;

  const _DownloadResult._({
    this.filePath,
    this.tooLargeSizeBytes,
    this.timedOut = false,
    this.statusCode,
    this.technicalDetail,
  });

  const _DownloadResult.success(String path) : this._(filePath: path);

  const _DownloadResult.tooLarge(int sizeBytes)
    : this._(tooLargeSizeBytes: sizeBytes);

  const _DownloadResult.timeout() : this._(timedOut: true);

  const _DownloadResult.failed({int? statusCode, String? technicalDetail})
    : this._(statusCode: statusCode, technicalDetail: technicalDetail);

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

  /// Bounded header prefix sniffed to detect an unsupported container before
  /// an oversized file is read into memory (#934).
  static const _sniffPrefixBytes = 64 * 1024;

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

  /// Total wall-clock deadline for the audio body download. The per-chunk
  /// [downloadTimeout] restarts on every chunk, so it never bounds a
  /// slow-drip server; this deadline does (#3478).
  final Duration downloadDeadline;

  /// DNS resolver used by [SsrfGuard] before an audio URL request is sent.
  final PublicHostResolver _hostResolver;

  TranscriptionPipeline({
    required TranscriptionExtractor extractor,
    AsrEngine? asrEngine,
    LlmService? llmService,
    http.Client? httpClient,
    PublicHostResolver? hostResolver,
    int? maxFileSizeBytes,
    int? maxDownloadBytes,
    int? maxWholeFileAttemptBytes,
    Duration? downloadTimeout,
    this.localeName,
    Duration? downloadDeadline,
  })  : _extractor = extractor,
        _asrEngine = asrEngine,
        _llmService = llmService,
        _httpClient = httpClient ?? http.Client(),
        _ownsClient = httpClient == null,
        maxFileSizeBytes = maxFileSizeBytes ?? _maxAsrFileSizeBytesDefault,
        maxDownloadBytes = maxDownloadBytes ?? _maxDownloadBytesDefault,
        maxWholeFileAttemptBytes =
            maxWholeFileAttemptBytes ?? _maxWholeFileAttemptBytesDefault,
        downloadTimeout = downloadTimeout ?? Timeouts.apiCall,
        downloadDeadline = downloadDeadline ?? Timeouts.thirtyMinutes,
        _hostResolver =
            hostResolver ?? ((host) => InternetAddress.lookup(host));

  Future<Result<TranscriptionResult>> transcribe({
    required String rawContent,
    String? sourceUrl,
  }) async {
    return Result.capture(() async {
      // An empty sourceUrl must not shadow a file:// rawContent (#1082).
      final effectiveUrl = (sourceUrl != null && sourceUrl.isNotEmpty)
          ? sourceUrl
          : rawContent;

      if (isYouTubeUrl(effectiveUrl)) {
        return _transcribeYouTube(effectiveUrl);
      }

      if (effectiveUrl.startsWith('file://')) {
        return _transcribeFile(effectiveUrl.substring(7));
      }

      if (effectiveUrl.startsWith('http://') ||
          effectiveUrl.startsWith('https://')) {
        return _transcribeUrl(effectiveUrl);
      }

      return _extractor.transcribeAudio(
        rawContent: rawContent,
        sourceUrl: sourceUrl,
      );
    }, context: 'TranscriptionPipeline.transcribe');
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

    // An invalid URL is its own distinct failure: never try ASR on it and
    // never claim ASR is missing when it may be configured (#1101).
    if (transcriptResult.extractionMethod == 'youtube_invalid_url') {
      return transcriptResult;
    }

    if (_llmService != null) {
      _logger.d(
        'Pipeline: YouTube transcript unavailable; LLM cannot transcribe video from URL alone',
      );
    }

    // A configured ASR engine cannot transcribe a YouTube URL here (the
    // audio stream is not fetched), so return the distinct
    // captions-required outcome instead of the generic no-captions failure
    // (#1101). Without an engine, keep the extractor's honest typed failure
    // (`youtubeNoCaptions` / `youtubeFetchFailed`).
    if (_asrEngine?.isAvailable == true) {
      return const TranscriptionResult(
        text: '',
        extractionMethod: 'youtube_captions_required',
        failure: TranscriptionFailure(TranscriptionErrorCode.youtubeNoCaptions),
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

    // Prefer a video-capable model for visual material. Whisper alone
    // can still recover speech if native video input is unavailable.
    final video = const {
      '.mp4',
      '.webm',
    }.contains(p.extension(filePath).toLowerCase());
    final triedVideo =
        video &&
        fileSizeBytes <= maxFileSizeBytes &&
        _llmService?.config.provider == LlmProvider.openRouter;
    if (triedVideo) {
      final result = await _extractor.transcribeFileWithLlm(filePath);
      if (result.text.isNotEmpty || _asrEngine?.isAvailable != true) {
        return result;
      }
    }

    if (_asrEngine != null && _asrEngine.isAvailable) {
      if (fileSizeBytes > maxFileSizeBytes) {
        _logger.d(
          'Pipeline: file size ${_mb(fileSizeBytes)} > ${_mb(maxFileSizeBytes)}, '
          'using frame-aware chunked ASR',
        );
        final chunkResult = await _transcribeFileChunked(
          filePath,
          fileSizeBytes,
        );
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
        return await _largeFileFailure(fileSizeBytes, filePath: filePath);
      }

      final asrResult = await _asrEngine.transcribeFile(
        filePath: filePath,
        language: localeName,
      );
      // #1634: an ASR error (e.g. HTTP 429) is not an empty transcript —
      // return it as-is instead of re-running ASR in the extractor and
      // paying for an LLM pass over the recording.
      if (asrResult.isError) {
        _logger.w(
          'Pipeline: ASR failed for $filePath: '
          '${asrResult.failure?.debugDescription}',
        );
        return asrResult;
      }
      if (asrResult.text.isNotEmpty) {
        _logger.d('Pipeline: ASR transcription successful for $filePath');
        return asrResult;
      }
      if (triedVideo) return asrResult;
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
      return await _largeFileFailure(fileSizeBytes, filePath: filePath);
    }

    return _extractor.transcribeAudio(
      rawContent: 'file://$filePath',
      sourceUrl: null,
    );
  }

  Future<TranscriptionResult> _largeFileFailure(
    int fileSizeBytes, {
    String? filePath,
  }) async {
    // #2153: read the leading header so a WAV estimate uses its real byte
    // rate instead of the format-blind 128 kbps MP3 heuristic. The estimate
    // travels as a typed numeric param; presentation owns formatting.
    final est = filePath != null
        ? await _estimateDurationForFile(filePath, fileSizeBytes)
        : AudioChunker.estimateDuration(Uint8List(0), fileSizeBytes);
    return TranscriptionResult(
      text: '',
      extractionMethod: 'asr_file_too_large',
      failure: TranscriptionFailure(
        TranscriptionErrorCode.fileTooLarge,
        params: {
          'fileSizeBytes': fileSizeBytes,
          'maxFileSizeBytes': maxFileSizeBytes,
          'estimatedDurationSeconds': est,
        },
      ),
    );
  }

  /// Explicit failure for an audio URL whose size exceeds the download
  /// ceiling ([maxDownloadBytes]). Returned directly instead of falling
  /// through to the text-LLM extractor, which cannot hear audio.
  TranscriptionResult _downloadTooLargeFailure(int sizeBytes) {
    return TranscriptionResult(
      text: '',
      extractionMethod: 'audio_url_too_large',
      failure: TranscriptionFailure(
        TranscriptionErrorCode.downloadTooLarge,
        params: {'sizeBytes': sizeBytes, 'maxDownloadBytes': maxDownloadBytes},
      ),
    );
  }

  /// Explicit failure for a stalled audio URL download.
  TranscriptionResult _downloadTimeoutFailure() {
    return TranscriptionResult(
      text: '',
      extractionMethod: 'audio_download_timeout',
      failure: TranscriptionFailure(TranscriptionErrorCode.downloadTimeout),
    );
  }

  /// Explicit failure for an audio URL download that failed after the ASR
  /// path was selected. Without this the caller would fall through to
  /// `pipeline_no_handler`, which reads as "unsupported input" and hides a
  /// network/HTTP cause the user can act on.
  TranscriptionResult _downloadFailedFailure(_DownloadResult download) {
    return TranscriptionResult(
      text: '',
      extractionMethod: 'audio_download_failed',
      failure: TranscriptionFailure(
        TranscriptionErrorCode.downloadFailed,
        params: {'statusCode': download.statusCode},
        technicalDetail: download.technicalDetail,
      ),
    );
  }

  /// Duration estimate for a file of [fileSizeBytes], reading the leading
  /// header so WAV files use their real byte rate instead of the MP3
  /// heuristic. Falls back to [AudioChunker.estimateDuration]'s default when
  /// the header cannot be read.
  Future<double> _estimateDurationForFile(
    String filePath,
    int fileSizeBytes,
  ) async {
    try {
      final raf = await File(filePath).open();
      try {
        final header = await raf.read(_headerProbeBytes);
        return AudioChunker.estimateDuration(header, fileSizeBytes);
      } finally {
        await raf.close();
      }
    } catch (e, st) {
      _logger.w(
        'Pipeline: failed to read audio header for duration estimate',
        e,
        st,
      );
      return AudioChunker.estimateDuration(Uint8List(0), fileSizeBytes);
    }
  }

  /// How many leading bytes are read to recognise a container header (#2153).
  static const _headerProbeBytes = 64 * 1024;

  String _mb(int bytes) =>
      '${formatDecimal(bytes / (1024 * 1024), localeName ?? 'en', minFractionDigits: 1, maxFractionDigits: 1)}MB';

  /// Detects the audio container from a bounded prefix of [file] (plus, for
  /// an ID3v2-tagged MP3 whose tag pushes the first frame out of the prefix,
  /// a second bounded slice at the first-frame offset derived from the
  /// header) without reading the whole file (#934).
  Future<AudioContainer> _sniffContainer(File file, int fileSizeBytes) async {
    final raf = await file.open();
    try {
      final prefixLength = min(fileSizeBytes, _sniffPrefixBytes);
      final prefix = Uint8List.fromList(await raf.read(prefixLength));
      final container = AudioChunker.detectContainer(prefix);
      if (container != AudioContainer.unknown) return container;

      // ID3v2: 10-byte header + synchsafe tag size, then the first frame.
      // If the first frame does not lie completely inside the sniffed prefix
      // (#4185), seek to the frame offset from the header and sniff a bounded
      // slice there instead of falsely rejecting a large-tagged MP3 as
      // unsupported.
      if (prefix.length >= 10 &&
          prefix[0] == 0x49 && // 'I'
          prefix[1] == 0x44 && // 'D'
          prefix[2] == 0x33) {
        // '3'
        var tagSize = 0;
        for (var i = 0; i < 4; i++) {
          tagSize = (tagSize << 7) | (prefix[6 + i] & 0x7F);
        }
        // Flag 0x10 adds a 10-byte footer after the tag body (#2152).
        final frameOffset =
            10 + tagSize + ((prefix[5] & 0x10) != 0 ? 10 : 0);
        if (frameOffset < fileSizeBytes) {
          await raf.setPosition(frameOffset);
          final sliceLength =
              min(fileSizeBytes - frameOffset, _sniffPrefixBytes);
          final slice = Uint8List.fromList(await raf.read(sliceLength));
          return AudioChunker.detectContainer(slice);
        }
      }
      return AudioContainer.unknown;
    } catch (e, st) {
      _logger.w(
        'Pipeline: failed to sniff audio header for '
        '${redactPath(file.path)}',
        e,
        st,
      );
      return AudioContainer.unknown;
    } finally {
      await raf.close();
    }
  }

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

    // Fail fast on an unsupported container from a bounded header prefix
    // (#934): an oversized file (already known to exceed
    // [maxFileSizeBytes]) must not be streamed into ASR chunk after chunk
    // just to be rejected as `asr_unsupported_format`, as an unsupported MP4
    // previously was.
    final container = await _sniffContainer(file, fileSizeBytes);
    if (container == AudioContainer.unknown) {
      _logger.w(
        'Pipeline: rejecting unsupported oversized audio from header '
        'without reading the whole ${_mb(fileSizeBytes)} file: '
        '${redactPath(filePath)}',
      );
      return const TranscriptionResult(
        text: '',
        extractionMethod: 'asr_unsupported_format',
        failure: TranscriptionFailure(
          TranscriptionErrorCode.audioChunkFailed,
          params: {'chunkerCode': AudioChunkErrorCode.unsupportedFormat},
        ),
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
      final failedChunkCodes = <TranscriptionErrorCode>{};

      final summary = await chunker.forEachChunk(file.openRead(), (
        chunk,
      ) async {
        final chunkPath = '${chunkDir.path}/${baseName}_chunk_$index$ext';
        final chunkFile = File(chunkPath);
        try {
          await chunkFile.writeAsBytes(chunk.bytes);

          final asrResult = await _asrEngine!.transcribeFile(
            filePath: chunkPath,
            language: localeName,
          );
          if (asrResult.isError) {
            // An error (e.g. Whisper HTTP 429) is not silence: count it so the
            // final result is flagged instead of reported as clean success,
            // while keeping other chunks' segments.
            failedChunks++;
            failedChunkCodes.add(asrResult.failure!.code);
            _logger.w(
              'Pipeline: ASR chunk $index failed: '
              '${asrResult.failure?.debugDescription}',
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
          // Cleanup is best-effort: it must never replace the ASR result
          // with a filesystem exception (#1852).
          try {
            if (chunkFile.existsSync()) {
              await chunkFile.delete();
            }
          } catch (e) {
            _logger.w(
              'Pipeline: failed to delete chunk file ${redactPath(chunkPath)}',
              e,
            );
          }
        }
        // Each chunk occupies its own slice of the timeline even when it
        // yields no text (silence, noise, a transient failure), so the offset
        // advances by the chunk's real duration — otherwise every later
        // segment shifts earlier.
        totalOffset += chunk.durationSeconds;
        index++;
      });

      if (index == 0) {
        // `forEachChunk` returns a success summary only after emitting at
        // least one chunk, so zero chunks always carries a failure; `!` keeps
        // a future contract violation loud instead of reporting a wrong cause.
        final chunkFailure = summary.failure!;
        _logger.w(
          'Pipeline: chunker could not split audio — '
          '${chunkFailure.debugDescription}',
        );
        // MP4/M4A, WebM and Ogg cannot be split by the streaming chunker
        // (no demuxer), but the ASR backend can decode them whole. Attempt
        // that once within a raised ceiling instead of failing outright, so
        // a self-hosted server without the cloud size limit still
        // transcribes the recording (#2473).
        final container = await _detectContainerFromFile(file);
        if (container == AudioContainer.mp4 ||
            container == AudioContainer.webm ||
            container == AudioContainer.ogg) {
          return await _transcribeWholeFile(
            filePath: filePath,
            fileSizeBytes: fileSizeBytes,
            chunkFailure: chunkFailure,
          );
        }
        return TranscriptionResult(
          text: '',
          extractionMethod: 'asr_unsupported_format',
          failure: TranscriptionFailure(
            TranscriptionErrorCode.audioChunkFailed,
            params: {'chunkerCode': chunkFailure.code, ...chunkFailure.params},
          ),
        );
      }

      if (segments.isEmpty) {
        if (failedChunks > 0) {
          return TranscriptionResult(
            text: '',
            extractionMethod: 'chunked_asr_failed',
            failure: TranscriptionFailure(
              TranscriptionErrorCode.chunkedAsrFailed,
              params: {
                'failedChunks': failedChunks,
                'totalChunks': index,
                'chunkFailureCodes': failedChunkCodes.toList(),
              },
            ),
          );
        }
        // #1640: every chunk transcribed successfully but yielded no speech.
        // Carry an honest typed failure so callers return this as-is instead
        // of masking it as a file-size-limit failure.
        return const TranscriptionResult(
          text: '',
          extractionMethod: 'chunked_asr_empty',
          failure: TranscriptionFailure(TranscriptionErrorCode.chunkedAsrEmpty),
        );
      }

      final fullText = segments.map((s) => s.text).join(' ');
      // Segments whose ASR backend reported no confidence (null) must not
      // dilute the average as if they were 0.0 (or inflate it as 1.0).
      final confidences = segments
          .map((s) => s.confidence)
          .whereType<double>()
          .toList();
      final avgConfidence = confidences.isEmpty
          ? null
          : confidences.reduce((a, b) => a + b) / confidences.length;

      return TranscriptionResult(
        text: fullText,
        durationSeconds: totalOffset.toInt(),
        extractionMethod: failedChunks > 0
            ? 'chunked_asr_partial'
            : 'chunked_asr',
        failure: failedChunks > 0
            ? TranscriptionFailure(
                TranscriptionErrorCode.chunkedAsrPartial,
                params: {
                  'failedChunks': failedChunks,
                  'totalChunks': index,
                  'chunkFailureCodes': failedChunkCodes.toList(),
                },
              )
            : null,
        confidence: avgConfidence,
        segments: segments,
      );
    } catch (e, st) {
      _logger.w('Pipeline: chunked ASR failed', e, st);
      return TranscriptionResult(
        text: '',
        extractionMethod: 'chunked_asr_failed',
        failure: TranscriptionFailure(
          TranscriptionErrorCode.chunkedAsrException,
          technicalDetail: '$e',
        ),
      );
    } finally {
      // Cleanup is best-effort: a failed delete (e.g. a partially written
      // chunk that never made it into the chunk list, or a locked file) must
      // never replace the computed transcription result with a filesystem
      // exception (#1852).
      try {
        if (chunkDir.existsSync()) {
          await chunkDir.delete(recursive: true);
        }
      } catch (e) {
        _logger.w(
          'Pipeline: failed to delete chunk directory '
          '${redactPath(chunkDir.path)}',
          e,
        );
      }
    }
  }

  /// Sends an unsplittable container (MP4/M4A/WebM) whole to the ASR backend.
  ///
  /// The chunker cannot cut these without a demuxer, but the backend can
  /// decode them; this is the only path to a transcript for such recordings.
  /// It is bounded by [maxWholeFileAttemptBytes] and always returns a
  /// specific, actionable error when the attempt fails too.
  /// Classifies [file]'s container from its head only, so an oversized
  /// recording is never materialized just to decide the fallback path.
  static Future<AudioContainer> _detectContainerFromFile(File file) async {
    const headLimit = 64 * 1024;
    final raf = await file.open();
    try {
      final length = await raf.length();
      final head = await raf.read(length < headLimit ? length : headLimit);
      return AudioChunker.detectContainer(head);
    } finally {
      await raf.close();
    }
  }

  /// Sends an unsplittable container (MP4/M4A, WebM, Ogg) whole to the ASR
  /// backend.
  ///
  /// The streaming chunker cannot cut these without a demuxer, but the
  /// backend can decode them; this is the only path to a transcript for such
  /// recordings. It is bounded by [maxWholeFileAttemptBytes] and returns the
  /// actionable format failure when the whole-file attempt fails too.
  Future<TranscriptionResult> _transcribeWholeFile({
    required String filePath,
    required int fileSizeBytes,
    required AudioChunkFailure chunkFailure,
  }) async {
    if (fileSizeBytes > maxWholeFileAttemptBytes) {
      return TranscriptionResult(
        text: '',
        extractionMethod: 'asr_unsupported_format',
        failure: TranscriptionFailure(
          TranscriptionErrorCode.fileTooLarge,
          params: {'maxFileSizeBytes': maxWholeFileAttemptBytes},
          technicalDetail:
              'whole-file ASR attempt: ${chunkFailure.debugDescription}',
        ),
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
      failure: TranscriptionFailure(
        TranscriptionErrorCode.audioChunkFailed,
        params: {'chunkerCode': chunkFailure.code, ...chunkFailure.params},
        technicalDetail: 'whole-file ASR also failed: '
            '${whole.failure?.debugDescription ?? whole.extractionMethod}',
      ),
    );
  }

  Future<TranscriptionResult> _transcribeUrl(String url) async {
    _logger.d('Pipeline: processing URL $url');

    if (_asrEngine?.isAvailable == true || _llmService != null) {
      final download = await _downloadToTempFile(url);
      if (download.timedOut) return _downloadTimeoutFailure();
      if (download.tooLargeSizeBytes != null) {
        return _downloadTooLargeFailure(download.tooLargeSizeBytes!);
      }
      final path = download.filePath;
      if (path == null) return _downloadFailedFailure(download);
      try {
        return await _transcribeFile(path);
      } finally {
        final file = File(path);
        if (file.existsSync()) await file.delete();
      }
    }

    // A text LLM can neither fetch nor hear a URL, so it is never used as a
    // URL handler (#1633, #2324): without a successful ASR download there is
    // no transcript to obtain here.
    final hasAsr = _asrEngine != null && _asrEngine.isAvailable;
    _logger.w(
      'Pipeline: no transcript for URL (ASR ${hasAsr ? 'failed' : 'not configured'})',
    );
    // Carry a typed failure so the presentation boundary can explain the
    // empty result instead of it reading as a silent success; the data layer
    // never builds user-facing prose (see TranscriptionFailure).
    return TranscriptionResult(
      text: '',
      extractionMethod: 'pipeline_no_handler',
      failure: hasAsr
          ? const TranscriptionFailure(TranscriptionErrorCode.downloadFailed)
          : const TranscriptionFailure(TranscriptionErrorCode.asrNotConfigured),
    );
  }

  /// Streams the audio at [url] to a temp file, aborting as soon as the
  /// accumulated bytes exceed [maxDownloadBytes] — a ceiling deliberately
  /// separate from (and larger than) [maxFileSizeBytes], so oversized audio
  /// URLs actually reach the chunked-transcription branch in [_transcribeUrl]
  /// instead of being rejected at the download stage. An oversized payload
  /// is rejected before/while downloading — never buffered fully in memory
  /// and only then compared. The send and idle gaps in the byte stream are
  /// bounded by [downloadTimeout] and the whole body read by
  /// [downloadDeadline], mirroring `WebScraper.fetchPageContent`.
  Future<_DownloadResult> _downloadToTempFile(String url) async {
    File? file;
    try {
      // SSRF guard (#1084): the shared guard validates the URL and every
      // redirect hop before a request is sent, so a public URL cannot bounce
      // the download to a private host. Plaintext http is rejected.
      final guarded = await SsrfGuard.fetchFollowingRedirects(
        uri: Uri.parse(url),
        client: _httpClient,
        allowedSchemes: const {'https'},
        hostResolver: _hostResolver,
        timeout: downloadTimeout,
      );
      if (guarded.isFailure) {
        if (guarded.errorKind == ResultErrorKind.timeout) {
          _logger.w('Pipeline: audio URL request timed out: ${guarded.error}');
          return const _DownloadResult.timeout();
        }
        _logger.w('Pipeline: blocked audio URL: ${guarded.error}');
        return _DownloadResult.failed(technicalDetail: guarded.error);
      }
      final response = guarded.data!.response;
      if (response.statusCode != 200) {
        await response.stream.listen(null).cancel();
        _logger.w(
          'Pipeline: failed to download URL, status ${response.statusCode}',
        );
        return _DownloadResult.failed(statusCode: response.statusCode);
      }
      if ((response.contentLength ?? 0) > maxDownloadBytes) {
        await response.stream.listen(null).cancel();
        _logger.w(
          'Pipeline: download exceeds the ${_mb(maxDownloadBytes)} '
          'ceiling (content-length); aborting before buffering $url',
        );
        return _DownloadResult.tooLarge(response.contentLength!);
      }

      final contentType = response.headers['content-type'] ?? '';
      if (!_isMediaContentType(contentType, guarded.data!.uri)) {
        await response.stream.listen(null).cancel();
        _logger.w(
          'Pipeline: rejected non-media content-type '
          '"${contentType.split(';').first.trim()}" from '
          '${guarded.data!.uri.host}',
        );
        return _DownloadResult.failed(
          statusCode: response.statusCode,
          technicalDetail: 'non-media content-type: $contentType',
        );
      }
      final ext = _extensionFromContentType(contentType, url);

      final tempDir = Directory.systemTemp;
      final fileName =
          'downloaded_audio_${DateTime.now().millisecondsSinceEpoch}$ext';
      final filePath = '${tempDir.path}/$fileName';
      file = File(filePath);
      final sink = file.openWrite();
      try {
        var total = 0;
        await for (final chunk in boundedBodyStream(
          response.stream,
          chunkTimeout: downloadTimeout,
          deadline: downloadDeadline,
        )) {
          total += chunk.length;
          if (total > maxDownloadBytes) {
            _logger.w(
              'Pipeline: download exceeds the ${_mb(maxDownloadBytes)} '
              'ceiling while streaming; aborting $url',
            );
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
      return _DownloadResult.failed(technicalDetail: e.toString());
    }
  }

  /// Whether [contentType] can be audio/video the ASR engine can decode.
  ///
  /// An absent content type falls back to the URL extension; generic binary
  /// types are accepted because plenty of CDNs serve audio as
  /// `application/octet-stream`.
  bool _isMediaContentType(String contentType, Uri uri) {
    final mediaType = contentType.split(';').first.normalized;
    if (mediaType.isEmpty) {
      final ext = p.extension(uri.path).toLowerCase();
      return const [
        '.mp3',
        '.wav',
        '.ogg',
        '.m4a',
        '.webm',
        '.mp4',
        '.flac',
        '.aac',
        '.opus',
      ].contains(ext);
    }
    return mediaType.startsWith('audio/') ||
        mediaType.startsWith('video/') ||
        mediaType == 'application/ogg' ||
        mediaType == 'application/octet-stream' ||
        mediaType == 'binary/octet-stream';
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
    final mimeType = contentType.split(';').first.normalized;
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

  /// Closes the internally created HTTP client, if any. An injected client
  /// remains owned (and closed) by its caller, and the shared extractor/ASR
  /// engine are owned by their providers.
  void dispose() {
    if (_ownsClient) _httpClient.close();
  }
}
