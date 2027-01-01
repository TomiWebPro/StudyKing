import 'dart:convert';
import 'dart:io' show File;
import 'package:flutter/foundation.dart' show kIsWeb;

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:http/http.dart' as http;
import 'package:studyking/core/constants/app_constants.dart';
import 'package:studyking/core/data/extraction/asr_engine.dart';
import 'package:studyking/core/data/extraction/youtube_url.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/utils/bounded_body_stream.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class TranscriptionSegment {
  final String text;
  final double startSeconds;
  final double endSeconds;

  /// Model confidence in [0, 1], or null when the ASR backend did not
  /// report one (e.g. a Whisper-compatible server omitting `avg_logprob`).
  final double? confidence;

  const TranscriptionSegment({
    required this.text,
    required this.startSeconds,
    required this.endSeconds,
    this.confidence,
  });
}

/// Stable, machine-readable reasons a transcription can fail.
///
/// The data layer never builds user-facing prose: it returns a
/// [TranscriptionFailure] (code + parameters) and the presentation boundary
/// resolves it to a localized message.
enum TranscriptionErrorCode {
  // ASR engine.
  asrNotConfigured,
  audioFileNotFound,
  asrHttpError,
  asrException,

  // Extractor.
  youtubeNoCaptions,
  youtubeFetchFailed,
  llmNotConfigured,
  modelNotConfigured,
  llmFailed,
  llmMediaFormatUnsupported,
  emptyResult,
  extractorException,

  // Pipeline.
  fileNotFound,
  fileTooLarge,
  downloadTooLarge,
  downloadTimeout,
  downloadFailed,
  audioChunkFailed,
  chunkedAsrEmpty,
  chunkedAsrFailed,
  chunkedAsrPartial,
  chunkedAsrException,
}

/// A structured transcription failure: a stable [code], the typed [params]
/// referenced by a localized message, and [technicalDetail] for logs only.
class TranscriptionFailure {
  final TranscriptionErrorCode code;

  /// Values referenced by a localized message (byte sizes, limits, counts,
  /// the underlying chunker code, ...). Only primitive/enum values belong
  /// here; never English prose.
  final Map<String, Object?> params;

  /// Exception or HTTP text for logs and diagnostics. Never rendered to the
  /// user.
  final String? technicalDetail;

  const TranscriptionFailure(
    this.code, {
    this.params = const {},
    this.technicalDetail,
  });

  /// Compact, non-localized description for log lines.
  String get debugDescription => technicalDetail == null
      ? code.name
      : '${code.name}: $technicalDetail';

  @override
  bool operator ==(Object other) {
    if (other is! TranscriptionFailure || other.code != code) return false;
    if (other.params.length != params.length) return false;
    for (final entry in params.entries) {
      if (!other.params.containsKey(entry.key) ||
          other.params[entry.key] != entry.value) {
        return false;
      }
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
        code,
        Object.hashAllUnordered(
          params.entries.map((e) => Object.hash(e.key, e.value)),
        ),
      );

  @override
  String toString() => 'TranscriptionFailure($debugDescription)';
}

class TranscriptionResult {
  final String text;
  final int? durationSeconds;
  final String extractionMethod;
  final TranscriptionFailure? failure;
  final double? confidence;
  final List<TranscriptionSegment>? segments;

  const TranscriptionResult({
    required this.text,
    this.durationSeconds,
    required this.extractionMethod,
    this.failure,
    this.confidence,
    this.segments,
  });

  bool get isError => failure != null;
}

class TranscriptionExtractor {
  final LlmService? _llmService;
  final String _modelId;
  final http.Client _httpClient;
  final String _localeName;
  final AsrEngine? _asrEngine;

  /// Whether [_httpClient] was created internally (and must be closed by
  /// [dispose]) rather than injected by the caller.
  final bool _ownsClient;

  /// Timeout applied to the YouTube transcript/page HTTP GETs, mirroring
  /// `WebScraper`'s use of [Timeouts.apiCall] for the same pattern.
  final Duration httpTimeout;
  static final Logger _logger = const Logger('TranscriptionExtractor');

  /// Formats the chat-completions media API can consume: mp3/wav as
  /// `input_audio`, mp4/webm as `video_url`. Everything else must stay on
  /// the ASR path.
  static const _llmMediaFormats = {'mp3', 'wav', 'mp4', 'webm'};

  TranscriptionExtractor({
    LlmService? llmService,
    required String modelId,
    http.Client? httpClient,
    required String localeName,
    AsrEngine? asrEngine,
    Duration? httpTimeout,
  })  : _llmService = llmService,
        _modelId = modelId,
        _httpClient = httpClient ?? http.Client(),
        _ownsClient = httpClient == null,
        _localeName = localeName,
        _asrEngine = asrEngine,
        httpTimeout = httpTimeout ?? Timeouts.apiCall {
    if (modelId.isEmpty) {
      _logger.w('TranscriptionExtractor created with empty modelId - LLM transcription will fail');
    }
  }

  Future<TranscriptionResult> transcribeAudio({
    required String rawContent,
    required String? sourceUrl,
  }) async {
    // An empty sourceUrl must not shadow a file:// rawContent (#1082).
    final effectiveUrl =
        (sourceUrl != null && sourceUrl.isNotEmpty) ? sourceUrl : rawContent;

    if (effectiveUrl.startsWith('file://')) {
      return _transcribeFile(effectiveUrl.substring(7));
    }

    if (effectiveUrl.startsWith('http://') || effectiveUrl.startsWith('https://')) {
      return _transcribeUrl(effectiveUrl, isVideo: false);
    }

    if (_llmService != null && rawContent.trim().isNotEmpty) {
      return _transcribeWithLlm(rawContent);
    }

    return const TranscriptionResult(
      text: '',
      extractionMethod: 'audio_no_content',
    );
  }

  Future<TranscriptionResult> transcribeVideo({
    required String rawContent,
    required String? sourceUrl,
  }) async {
    // An empty sourceUrl must not shadow a file:// rawContent (#1082).
    final effectiveUrl =
        (sourceUrl != null && sourceUrl.isNotEmpty) ? sourceUrl : rawContent;

    if (isYouTubeUrl(effectiveUrl)) {
      return _transcribeYouTube(effectiveUrl);
    }

    if (effectiveUrl.startsWith('file://')) {
      return _transcribeFile(effectiveUrl.substring(7));
    }

    if (effectiveUrl.startsWith('http://') || effectiveUrl.startsWith('https://')) {
      return _transcribeUrl(effectiveUrl, isVideo: true);
    }

    if (_llmService != null && rawContent.trim().isNotEmpty) {
      return _transcribeWithLlm(rawContent);
    }

    return const TranscriptionResult(
      text: '',
      extractionMethod: 'video_no_content',
    );
  }

  Future<TranscriptionResult> _transcribeFile(String filePath) async {
    if (kIsWeb) {
      return const TranscriptionResult(
        text: '',
        extractionMethod: 'file_web_unsupported',
      );
    }
    try {
      if (_asrEngine != null && _asrEngine.isAvailable) {
        final asrResult = await _asrEngine.transcribeFile(
          filePath: filePath,
          language: _localeName,
        );
        // Preserve provider errors (#1634). Only empty successful
        // transcripts fall back to a native media model.
        if (asrResult.isError) {
          _logger.w(
            'ASR failed for $filePath: ${asrResult.failure?.debugDescription}',
          );
          return asrResult;
        }
        if (asrResult.text.isNotEmpty) {
          return asrResult;
        }
        _logger.w('ASR returned empty result for $filePath, falling back to LLM');
      }

      // No LLM configured: the outcome is file_no_llm regardless of the
      // file, so return before touching it — reading a large recording
      // would be wasted work, and a read error would dishonestly mask
      // this as file_read_error.
      if (_llmService == null) {
        return const TranscriptionResult(
          text: '',
          extractionMethod: 'file_no_llm',
        );
      }

      return await transcribeFileWithLlm(filePath);
    } catch (e) {
      _logger.w('Failed to read audio/video file', e);
      return const TranscriptionResult(
        text: '',
        extractionMethod: 'file_read_error',
      );
    }
  }

  /// Transcribes the audio/video file at [filePath] via the LLM only,
  /// without touching the ASR engine.
  ///
  /// `TranscriptionPipeline` calls this after its own ASR attempt returned
  /// empty: in production the pipeline and this extractor share the same
  /// ASR engine instance, so falling back through [transcribeAudio] would
  /// re-run the identical ASR call a second time before reaching the LLM.
  Future<TranscriptionResult> transcribeFileWithLlm(String filePath) async {
    if (kIsWeb) {
      return const TranscriptionResult(
        text: '',
        extractionMethod: 'file_web_unsupported',
      );
    }

    // No LLM configured: the outcome is file_no_llm regardless of the
    // file, so return before touching it — reading/base64-encoding a
    // large recording would be wasted work, and a read error would
    // dishonestly mask this as file_read_error.
    if (_llmService == null) {
      return const TranscriptionResult(
        text: '',
        extractionMethod: 'file_no_llm',
      );
    }

    try {
      final file = File(filePath);
      if (!file.existsSync()) {
        return const TranscriptionResult(
          text: '',
          extractionMethod: 'file_not_found',
        );
      }

      // Only mp3/wav (audio) and mp4/webm (video) can reach the
      // chat-completions media API: other containers (m4a/ogg/aac/flac/
      // opus) are valid for the ASR path, but the LLM fallback would only
      // fail after an expensive provider round-trip. Fail typed and
      // localized first, without reading the bytes.
      final format = filePath.split('.').last.toLowerCase();
      if (!_llmMediaFormats.contains(format)) {
        return TranscriptionResult(
          text: '',
          extractionMethod: 'transcription_llm_unsupported_format',
          failure: TranscriptionFailure(
            TranscriptionErrorCode.llmMediaFormatUnsupported,
            params: {'format': format},
          ),
        );
      }

      const limit = 25 * 1024 * 1024;
      final size = await file.length();
      if (size > limit) {
        return TranscriptionResult(
          text: '',
          extractionMethod: 'asr_file_too_large',
          failure: TranscriptionFailure(TranscriptionErrorCode.fileTooLarge,
              params: {'fileSizeBytes': size, 'maxFileSizeBytes': limit}),
        );
      }
      final bytes = await file.readAsBytes();
      final result = await _llmService.transcribeMedia(
        modelId: _modelId,
        format: filePath.split('.').last.toLowerCase(),
        bytes: bytes,
      );
      final text = result.data?.trim() ?? '';
      if (text.isEmpty) {
        return TranscriptionResult(
          text: '',
          extractionMethod: 'transcription_llm_failed',
          failure: TranscriptionFailure(
            result.isFailure ? TranscriptionErrorCode.llmFailed : TranscriptionErrorCode.emptyResult,
            technicalDetail: result.error,
          ),
        );
      }
      return TranscriptionResult(text: text, extractionMethod: 'transcribed_llm');
    } catch (e) {
      _logger.w('Failed to read audio/video file', e);
      return const TranscriptionResult(
        text: '',
        extractionMethod: 'file_read_error',
      );
    }
  }

  Future<TranscriptionResult> _transcribeUrl(
    String url, {
    bool isVideo = false,
  }) async {
    final prefix = isVideo ? 'video' : 'audio';

    if (_llmService != null) {
      // URL downloads require the guarded, bounded pipeline. A bare URL
      // in a chat prompt gives the model no recording to inspect.
      return TranscriptionResult(
        text: '',
        extractionMethod: '${prefix}_url_requires_download',
        failure: const TranscriptionFailure(TranscriptionErrorCode.downloadFailed),
      );
    }
    return TranscriptionResult(
      text: '',
      extractionMethod: '${prefix}_url_no_llm',
    );
  }

  Future<TranscriptionResult> _transcribeYouTube(String url) async {
    final youtubeResult = await _fetchYouTubeTranscript(url);
    if (youtubeResult.text.isNotEmpty) {
      return youtubeResult;
    }

    if (youtubeResult.extractionMethod == 'youtube_invalid_url' ||
        youtubeResult.extractionMethod == 'youtube_fetch_failed') {
      // An outage is not a content problem: surface it distinctly instead of
      // reporting "no captions".
      return youtubeResult;
    }
    if (_llmService != null) {
      _logger.w('Pipeline: YouTube has no captions; LLM cannot transcribe video from URL alone');
    }
    return youtubeResult;
  }

  Future<TranscriptionResult> _fetchYouTubeTranscript(String url) async {
    try {
      final videoId = _extractYoutubeVideoId(url);
      if (videoId == null) {
        return const TranscriptionResult(
          text: '',
          extractionMethod: 'youtube_invalid_url',
        );
      }

      // Attempt to fetch transcript via API
      switch (await _fetchTranscript(videoId)) {
        case _TranscriptFound(:final text):
          return TranscriptionResult(
            text: text,
            extractionMethod: 'youtube_transcript_fetched',
          );
        case _TranscriptNoCaptions():
          _logger.w('Pipeline: YouTube video has no captions/transcript available');
          return const TranscriptionResult(
            text: '',
            extractionMethod: 'youtube_no_transcript',
            failure: TranscriptionFailure(TranscriptionErrorCode.youtubeNoCaptions),
          );
        case _TranscriptFetchFailed():
          _logger.w('Pipeline: YouTube transcript fetch failed for every endpoint');
          return const TranscriptionResult(
            text: '',
            extractionMethod: 'youtube_fetch_failed',
            failure: TranscriptionFailure(TranscriptionErrorCode.youtubeFetchFailed),
          );
      }
    } catch (e) {
      _logger.w('YouTube transcript fetch failed', e);
      return const TranscriptionResult(
        text: '',
        extractionMethod: 'youtube_fetch_failed',
        failure: TranscriptionFailure(TranscriptionErrorCode.youtubeFetchFailed),
      );
    }
  }

  String? _extractYoutubeVideoId(String url) => extractYouTubeVideoId(url);

  /// Fetches the transcript across all known endpoints.
  ///
  /// "No captions" (a real 200 response without caption data) and "fetch
  /// failed" (no endpoint answered successfully) are distinct outcomes so the
  /// caller never reports an outage as a caption-less video (#1402).
  Future<_TranscriptOutcome> _fetchTranscript(String videoId) async {
    final urls = [
      '${ApiConfig.youtubetranscriptBaseUrl}/?v=$videoId',
      '${ApiConfig.youtubetranscriptApiUrl}/$videoId',
    ];

    var anyResponse = false;
    for (final url in urls) {
      try {
        final request = http.Request('GET', Uri.parse(url))
          ..headers['User-Agent'] = ApiConfig.userAgent;
        final response = await _httpClient.send(request).timeout(httpTimeout);
        // Bound the body (#3764): a third-party transcript host must not be
        // able to buffer an unbounded response.
        final bodyResult = await readBoundedBody(
          response,
          chunkTimeout: httpTimeout,
          deadline: httpTimeout * 2,
        );
        if (bodyResult.isFailure) {
          // A 200 whose body was rejected (e.g. past the byte ceiling)
          // still proves the service answered (#1402).
          if (response.statusCode == 200) anyResponse = true;
          _logger.w(
            'YouTube transcript response rejected: ${bodyResult.error}',
          );
          continue;
        }

        if (response.statusCode != 200) continue;
        // A 200 proves the service answered (#1402): without caption data
        // below that is a genuine "no captions", not an outage.
        anyResponse = true;

        final body = bodyResult.data!;
        final trimmed = body.trim();
        if (trimmed.isEmpty) continue;

        // Long error pages and plain HTTP 200 responses are not captions
        // (#378). Only accept the transcript service's structured segment
        // list.
        // Some APIs wrap the transcript in `{"text": "..."}` (#2323);
        // a JSON map without that field is an error payload, never a
        // transcript.
        if (trimmed.startsWith('{')) {
          try {
            final decoded = jsonDecode(body);
            if (decoded is Map) {
              final topLevelText = decoded['text'];
              if (topLevelText is String && topLevelText.trim().isNotEmpty) {
                return _TranscriptFound(topLevelText.trim());
              }
            }
          } catch (e) {
            _logger.w('Failed to parse YouTube transcript JSON', e);
          }
          _logger.w(
            'YouTube transcript API returned JSON without transcript text; '
            'ignoring it as a transcript',
          );
          continue;
        }

        if (!trimmed.startsWith('[')) {
          _logger.w(
            'YouTube transcript API returned a non-JSON body; '
            'ignoring it as a transcript',
          );
          continue;
        }
        try {
            final decoded = jsonDecode(body);
            if (decoded is List && decoded.isNotEmpty) {
              final textParts = decoded
                  .map((segment) =>
                      (segment is Map ? segment['text'] : null) as String?)
                  .where((t) => t != null && t.isNotEmpty)
                  .join(' ');
              if (textParts.isNotEmpty) return _TranscriptFound(textParts);
            }
          } catch (e) {
            _logger.w('Failed to parse YouTube transcript JSON', e);
          }
          _logger.w(
            'YouTube transcript API returned JSON without transcript text; '
            'ignoring it as a transcript',
          );
          continue;
      } catch (e) {
        // Network error: keep trying other URLs
        _logger.w('Failed to fetch YouTube transcript from URL', e);
      }
    }

    // A 200 response from any endpoint proves the service answered; without
    // caption data that is a genuine "no captions" video. No successful
    // response at all is a fetch failure, not a content problem.
    return anyResponse
        ? const _TranscriptNoCaptions()
        : const _TranscriptFetchFailed();
  }

  Future<TranscriptionResult> _transcribeWithLlm(String content) async {
    if (_llmService == null) {
      return const TranscriptionResult(
        text: '',
        extractionMethod: 'llm_not_available',
        failure: TranscriptionFailure(TranscriptionErrorCode.llmNotConfigured),
      );
    }

    if (_modelId.isEmpty) {
      const errorMsg = 'No transcription-capable model configured. '
          'Please select a model in Settings > AI Configuration.';
      _logger.w(errorMsg);
      return const TranscriptionResult(
        text: '',
        extractionMethod: 'model_id_empty',
        failure: TranscriptionFailure(TranscriptionErrorCode.modelNotConfigured),
      );
    }

    // #1102 defense in depth: never hand binary/base64 audio to a text
    // chat, whatever the caller. The model receiving such a token cannot
    // hear it, and accepting its reply would store fabrication.
    if (_looksLikeBase64Audio(content)) {
      _logger.w('Refusing to send base64/binary audio to a text LLM');
      return const TranscriptionResult(
        text: '',
        extractionMethod: 'transcription_binary_rejected',
        failure: TranscriptionFailure(TranscriptionErrorCode.llmFailed),
      );
    }

    try {
      final l10n = lookupAppLocalizations(Locale(_localeName));
      final prompt = '${l10n.transcribeUserPrompt(content)}'
          '\n\nRespond with a single JSON object and nothing else: '
          '{"transcript": "<the transcribed text>"} when you transcribed '
          'the content, or {"reason": "<why you could not>"} when you '
          'cannot transcribe it.';

      final result = await _llmService.chat(
        message: prompt,
        modelId: _modelId,
        systemPrompt: l10n.transcribeSystemPrompt,
        feature: 'transcription',
      );
      if (result.isFailure) {
        return TranscriptionResult(
          text: '',
          extractionMethod: 'transcription_llm_failed',
          failure: TranscriptionFailure(
            TranscriptionErrorCode.llmFailed,
            technicalDetail: result.error,
          ),
        );
      }
      final response = result.data!;

      if (response.trim().isEmpty) {
        return const TranscriptionResult(
          text: '',
          extractionMethod: 'transcription_empty',
          failure: TranscriptionFailure(TranscriptionErrorCode.emptyResult),
        );
      }

      return _resultFromStructuredReply(response);
    } catch (e) {
      _logger.w('LLM transcription failed', e);
      return TranscriptionResult(
        text: '',
        extractionMethod: 'transcription_llm_failed',
        failure: TranscriptionFailure(
          TranscriptionErrorCode.extractorException,
          technicalDetail: '$e',
        ),
      );
    }
  }

  /// Turns the model's structured transcription reply into a result.
  ///
  /// The contract asks for a JSON object: `{"transcript": "..."}` when the
  /// content was transcribed, `{"reason": "..."}` when the model could not.
  /// Only the *shape* is validated - there is no keyword or language matching
  /// over the model's prose - so a refusal phrased in any language is rejected
  /// the same way, and a transcript that merely contains an apology phrase is
  /// still accepted as content (#1102, architect `llm-prose-refusal-keywords`).
  TranscriptionResult _resultFromStructuredReply(String response) {
    final decoded = _decodeJsonObject(response);
    if (decoded != null && decoded.containsKey('transcript')) {
      final transcript = decoded['transcript'];
      if (transcript is String && transcript.trim().isNotEmpty) {
        return TranscriptionResult(
          text: transcript.trim(),
          extractionMethod: 'transcribed_llm',
        );
      }
      return const TranscriptionResult(
        text: '',
        extractionMethod: 'transcription_empty',
        failure: TranscriptionFailure(TranscriptionErrorCode.emptyResult),
      );
    }
    if (decoded != null) {
      final reason = decoded['reason'];
      if (reason is String && reason.trim().isNotEmpty) {
        _logger.w('The model declined to transcribe: ${reason.trim()}');
        return TranscriptionResult(
          text: '',
          extractionMethod: 'transcription_llm_declined',
          failure: TranscriptionFailure(
            TranscriptionErrorCode.llmFailed,
            technicalDetail: 'declined: ${reason.trim()}',
          ),
        );
      }
    }
    final trimmed = response.trim();
    _logger.w('LLM transcription reply does not follow the JSON contract: '
        '${trimmed.length > 120 ? '${trimmed.substring(0, 120)}…' : trimmed}');
    return const TranscriptionResult(
      text: '',
      extractionMethod: 'transcription_invalid_reply',
      failure: TranscriptionFailure(TranscriptionErrorCode.llmFailed),
    );
  }

  /// Decodes [response] as a JSON object, tolerating a markdown code fence.
  /// Returns null when the reply is not a JSON object.
  Map<String, dynamic>? _decodeJsonObject(String response) {
    var text = response.trim();
    if (text.startsWith('```')) {
      text = text.replaceFirst(RegExp(r'^```[a-zA-Z]*\s*'), '');
      text = text.replaceFirst(RegExp(r'\s*```$'), '');
    }
    try {
      final decoded = jsonDecode(text);
      return decoded is Map<String, dynamic> ? decoded : null;
    } on FormatException {
      return null;
    }
  }

  /// Whether [content] looks like a base64 blob (the encoding of binary
  /// audio). `base64Encode` output is a single whitespace-free token in
  /// the base64 alphabet, padded to a multiple of 4 — ordinary sentences
  /// and URLs never match (they contain spaces or characters outside the
  /// alphabet).
  bool _looksLikeBase64Audio(String content) {
    final trimmed = content.trim();
    if (trimmed.length < 40 || trimmed.length % 4 != 0) return false;
    if (RegExp(r'\s').hasMatch(trimmed)) return false;
    return RegExp(r'^[A-Za-z0-9+/]+={0,2}$').hasMatch(trimmed);
  }

  /// Closes the internally created HTTP client, if any. An injected client
  /// and the [AsrEngine] are shared with other consumers (the engine is owned
  /// by `whisperAsrEngineProvider`), so they are never disposed here.
  void dispose() {
    if (_ownsClient) _httpClient.close();
  }
}

/// Outcome of fetching a YouTube transcript across all known endpoints.
///
/// [TranscriptNoCaptions] is reserved for a real 200 response without
/// caption data; when no endpoint answered at all the outcome is
/// [TranscriptFetchFailed], never "no captions" (#1402).
sealed class _TranscriptOutcome {
  const _TranscriptOutcome();
}

class _TranscriptFound extends _TranscriptOutcome {
  final String text;
  const _TranscriptFound(this.text);
}

class _TranscriptNoCaptions extends _TranscriptOutcome {
  const _TranscriptNoCaptions();
}

class _TranscriptFetchFailed extends _TranscriptOutcome {
  const _TranscriptFetchFailed();
}
