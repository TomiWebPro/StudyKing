import 'dart:convert';
import 'dart:io' show File;
import 'package:flutter/foundation.dart' show kIsWeb;

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:studyking/core/constants/app_constants.dart';
import 'package:studyking/core/data/extraction/asr_engine.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/utils/http_body_decoding.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'youtube_url.dart';

class TranscriptionSegment {
  final String text;
  final double startSeconds;
  final double endSeconds;
  final double confidence;

  const TranscriptionSegment({
    required this.text,
    required this.startSeconds,
    required this.endSeconds,
    required this.confidence,
  });
}

class TranscriptionResult {
  final String text;
  final int? durationSeconds;
  final String extractionMethod;
  final String? errorMessage;
  final double? confidence;
  final List<TranscriptionSegment>? segments;

  const TranscriptionResult({
    required this.text,
    this.durationSeconds,
    required this.extractionMethod,
    this.errorMessage,
    this.confidence,
    this.segments,
  });

  bool get isError => errorMessage != null;
}

class TranscriptionExtractor {
  final LlmService? _llmService;
  final String _modelId;
  final http.Client _httpClient;
  final String _localeName;
  final AsrEngine? _asrEngine;

  /// Timeout applied to the YouTube transcript/page HTTP GETs, mirroring
  /// `WebScraper`'s use of [Timeouts.apiCall] for the same pattern.
  final Duration httpTimeout;
  static final Logger _logger = const Logger('TranscriptionExtractor');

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
    final effectiveUrl = sourceUrl ?? rawContent;

    if (effectiveUrl.startsWith('file://')) {
      return _transcribeFile(effectiveUrl.substring(7));
    }

    if (effectiveUrl.startsWith('http://') || effectiveUrl.startsWith('https://')) {
      return _transcribeUrl(effectiveUrl, isVideo: false);
    }

    if (_llmService != null && rawContent.length > 20) {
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
    final effectiveUrl = sourceUrl ?? rawContent;

    if (isYoutubeUrl(effectiveUrl)) {
      return _transcribeYouTube(effectiveUrl);
    }

    if (effectiveUrl.startsWith('file://')) {
      return _transcribeFile(effectiveUrl.substring(7));
    }

    if (effectiveUrl.startsWith('http://') || effectiveUrl.startsWith('https://')) {
      return _transcribeUrl(effectiveUrl, isVideo: true);
    }

    if (_llmService != null && rawContent.length > 20) {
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
        final asrResult = await _asrEngine.transcribeFile(filePath: filePath);
        if (asrResult.text.isNotEmpty) {
          return asrResult;
        }
        if (asrResult.isError) {
          // Preserve the ASR failure instead of masking it as an empty
          // result behind the LLM fallback.
          _logger.w(
            'ASR failed for $filePath: ${asrResult.errorMessage}',
          );
          return asrResult;
        }
        _logger.w('ASR returned empty result for $filePath, falling back to LLM');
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

      final bytes = await file.readAsBytes();
      final base64Str = base64Encode(bytes);
      return await _transcribeWithLlm(base64Str);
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

    if (_llmService == null) {
      return TranscriptionResult(
        text: '',
        extractionMethod: '${prefix}_url_no_llm',
      );
    }

    // A text LLM can neither fetch nor hear a URL, so prompting it with the
    // bare link only yields a refusal or an invented transcript that would
    // then be stored as the source text (#1633, #2324). URL media must be
    // downloaded and sent to ASR by `TranscriptionPipeline`; this extractor
    // has no URL downloader.
    _logger.w(
      'Refusing to hand URL to the text LLM ($url): '
      'no ASR URL handler in the extractor',
    );

    return TranscriptionResult(
      text: '',
      extractionMethod: '${prefix}_url_no_asr',
      errorMessage: 'No transcript available for this URL. A text model '
          'cannot transcribe audio or video from a link; configure an ASR '
          'engine so the media can be downloaded and transcribed.',
    );
  }

  Future<TranscriptionResult> _transcribeYouTube(String url) async {
    final youtubeResult = await _fetchYouTubeTranscript(url);
    if (youtubeResult.text.isNotEmpty) {
      return youtubeResult;
    }

    if (_llmService != null && youtubeResult.extractionMethod != 'youtube_invalid_url') {
      _logger.w('Pipeline: YouTube has no captions; LLM cannot transcribe video from URL alone');
    }
    if (youtubeResult.extractionMethod == 'youtube_invalid_url') {
      return youtubeResult;
    }
    return const TranscriptionResult(
      text: '',
      extractionMethod: 'youtube_no_transcript',
      errorMessage: 'YouTube video has no available captions or subtitles.',
    );
  }

  Future<TranscriptionResult> _fetchYouTubeTranscript(String url) async {
    try {
      final videoId = extractYoutubeVideoId(url);
      if (videoId == null) {
        return const TranscriptionResult(
          text: '',
          extractionMethod: 'youtube_invalid_url',
        );
      }

      // Attempt to fetch transcript via API
      final transcript = await _fetchTranscript(videoId);
      if (transcript?.isNotEmpty == true) {
        return TranscriptionResult(
          text: transcript!,
          extractionMethod: 'youtube_transcript_fetched',
        );
      }

      // No transcript found or fetch failed; try getting page content as fallback context
      await _fetchYoutubePageContent(videoId);

      _logger.w('Pipeline: YouTube video has no captions/transcript available');
      return const TranscriptionResult(
        text: '',
        extractionMethod: 'youtube_no_transcript',
        errorMessage: 'YouTube video has no available captions or subtitles.',
      );
    } catch (e) {
      _logger.w('YouTube transcript fetch failed', e);
      return const TranscriptionResult(
        text: '',
        extractionMethod: 'youtube_fetch_failed',
        errorMessage: 'Failed to fetch YouTube transcript.',
      );
    }
  }

  Future<String?> _fetchTranscript(String videoId) async {
    final urls = [
      '${ApiConfig.youtubetranscriptBaseUrl}/?v=$videoId',
      '${ApiConfig.youtubetranscriptApiUrl}/$videoId',
    ];

    for (final url in urls) {
      try {
        final response = await _httpClient
            .get(
              Uri.parse(url),
              headers: {
                'User-Agent': ApiConfig.userAgent,
              },
            )
            .timeout(httpTimeout);

        if (response.statusCode == 200) {
          final body = decodeHttpResponseBody(response);
          if (body.isNotEmpty) {
            if (body.trim().startsWith('{') || body.trim().startsWith('[')) {
              try {
                final decoded = jsonDecode(body);
                if (decoded is List && decoded.isNotEmpty) {
                  final textParts = decoded
                      .map((segment) =>
                          (segment is Map ? segment['text'] : null) as String?)
                      .where((t) => t != null && t.isNotEmpty)
                      .join(' ');
                  if (textParts.isNotEmpty) return textParts;
                }
              } catch (e) {
                _logger.w('Failed to parse YouTube transcript JSON', e);
              }
            }

            if (!body.trim().startsWith('<') && body.length > 50) {
              return body;
            }
          }
        }
      } catch (e) {
        // Network error: keep trying other URLs
        _logger.w('Failed to fetch YouTube transcript from URL', e);
      }
    }

    // All URL attempts exhausted (either network errors or no content returned)
    // We can't distinguish here, so we return a special value to signal caller
    return '';
  }

  Future<String?> _fetchYoutubePageContent(String videoId) async {
    try {
      final response = await _httpClient
          .get(
            Uri.parse('https://www.youtube.com/watch?v=$videoId'),
            headers: {
              'User-Agent':
                  'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36',
              'Accept-Language': 'en-US,en;q=0.9',
            },
          )
          .timeout(httpTimeout);

      if (response.statusCode == 200) {
        final body = decodeHttpResponseBody(response);
        final titleMatch =
            RegExp(r'<title>(.+?)</title>').firstMatch(body);
        final descMatch = RegExp(
          r'<meta\s+name="description"\s+content="([^"]+)"',
        ).firstMatch(body);

        final buffer = StringBuffer();
        if (titleMatch != null) {
          buffer.writeln('Title: ${titleMatch.group(1)}');
        }
        if (descMatch != null) {
          buffer.writeln('Description: ${descMatch.group(1)}');
        }

        if (buffer.isNotEmpty) return buffer.toString().trim();
      }
      return null;
    } catch (e) {
      _logger.w('Failed to fetch YouTube page', e);
      return '__URL_FETCH_FAILED__';
    }
  }

  Future<TranscriptionResult> _transcribeWithLlm(String content) async {
    if (_llmService == null) {
      return const TranscriptionResult(
        text: '',
        extractionMethod: 'llm_not_available',
        errorMessage: 'No LLM service configured',
      );
    }

    if (_modelId.isEmpty) {
      const errorMsg = 'No transcription-capable model configured. '
          'Please select a model in Settings > AI Configuration.';
      _logger.w(errorMsg);
      return const TranscriptionResult(
        text: '',
        extractionMethod: 'model_id_empty',
        errorMessage: errorMsg,
      );
    }

    try {
      final l10n = lookupAppLocalizations(Locale(_localeName));
      final prompt = l10n.transcribeUserPrompt(content);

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
          errorMessage: result.error,
        );
      }
      final response = result.data!;

      if (response.trim().isEmpty) {
        return const TranscriptionResult(
          text: '',
          extractionMethod: 'transcription_empty',
          errorMessage: 'Transcription returned empty result. '
              'The model may not support transcription tasks.',
        );
      }

      return TranscriptionResult(
        text: response.trim(),
        extractionMethod: 'transcribed_llm',
      );
    } catch (e) {
      _logger.w('LLM transcription failed', e);
      return TranscriptionResult(
        text: '',
        extractionMethod: 'transcription_llm_failed',
        errorMessage: 'Transcription failed: $e',
      );
    }
  }

  void dispose() {
    _httpClient.close();
    final asrEngine = _asrEngine;
    if (asrEngine is WhisperApiAsrEngine) {
      asrEngine.dispose();
    }
  }
}
