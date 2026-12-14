import 'dart:convert';
import 'dart:io' show File;
import 'package:flutter/foundation.dart' show kIsWeb;

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:studyking/core/constants/app_constants.dart';
import 'package:studyking/core/data/extraction/asr_engine.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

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
  static final Logger _logger = const Logger('TranscriptionExtractor');

  TranscriptionExtractor({
    LlmService? llmService,
    required String modelId,
    http.Client? httpClient,
    required String localeName,
    AsrEngine? asrEngine,
  })  : _llmService = llmService,
        _modelId = modelId,
        _httpClient = httpClient ?? http.Client(),
        _localeName = localeName,
        _asrEngine = asrEngine {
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

    if (effectiveUrl.contains('youtube.com') || effectiveUrl.contains('youtu.be')) {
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
        _logger.w('ASR returned empty result for $filePath; a text LLM '
            'cannot hear audio, so there is no LLM fallback for files');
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

      final file = File(filePath);
      if (!file.existsSync()) {
        return const TranscriptionResult(
          text: '',
          extractionMethod: 'file_not_found',
        );
      }

      // #1102: never base64-encode audio into a text chat. LlmService.chat
      // accepts only a String message, so the model would receive base64
      // text it cannot hear, and any non-empty reply (e.g. "I can't access
      // audio") would be persisted as the transcript. Surface the failure
      // instead so document extraction halts with an actionable reason.
      _logger.w('Refusing to send audio file $filePath to a text LLM; '
          'no audio-capable transcription is configured');
      return const TranscriptionResult(
        text: '',
        extractionMethod: 'file_no_audio_capable_fallback',
        errorMessage: 'No audio-capable transcription is available for '
            'this file. Configure an ASR (speech-to-text) key in Settings, '
            'or provide a transcript/captions instead.',
      );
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
      return _transcribeWithLlm(url);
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
      final videoId = _extractYoutubeVideoId(url);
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

  String? _extractYoutubeVideoId(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null) return null;

    if (uri.host.contains('youtu.be')) {
      return uri.pathSegments.isNotEmpty ? uri.pathSegments.first : null;
    }

    if (uri.host.contains('youtube.com')) {
      return uri.queryParameters['v'];
    }

    return null;
  }

  Future<String?> _fetchTranscript(String videoId) async {
    final urls = [
      '${ApiConfig.youtubetranscriptBaseUrl}/?v=$videoId',
      '${ApiConfig.youtubetranscriptApiUrl}/$videoId',
    ];

    for (final url in urls) {
      try {
        final response = await _httpClient.get(
          Uri.parse(url),
          headers: {
            'User-Agent': ApiConfig.userAgent,
          },
        );

        if (response.statusCode == 200 && response.body.isNotEmpty) {
          final body = response.body;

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
      final response = await _httpClient.get(
        Uri.parse('https://www.youtube.com/watch?v=$videoId'),
        headers: {
          'User-Agent':
              'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36',
          'Accept-Language': 'en-US,en;q=0.9',
        },
      );

      if (response.statusCode == 200) {
        final body = response.body;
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

    // #1102 defense in depth: never hand binary/base64 audio to a text
    // chat, whatever the caller. The model receiving such a token cannot
    // hear it, and accepting its reply would store fabrication.
    if (_looksLikeBase64Audio(content)) {
      _logger.w('Refusing to send base64/binary audio to a text LLM');
      return const TranscriptionResult(
        text: '',
        extractionMethod: 'transcription_binary_rejected',
        errorMessage: 'Binary/base64 audio cannot be transcribed by a '
            'text model. Configure an ASR (speech-to-text) key in Settings.',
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

      // #1102: a refusal ("I can't access audio", ...) is not a
      // transcript. Accepting it would persist the model's apology as
      // the source's extractedText, masking the real failure.
      if (_looksLikeLlmRefusal(response)) {
        final trimmed = response.trim();
        _logger.w('LLM response looks like a refusal, not a transcript: '
            '${trimmed.length > 120 ? '${trimmed.substring(0, 120)}…' : trimmed}');
        return const TranscriptionResult(
          text: '',
          extractionMethod: 'transcription_llm_refused',
          errorMessage: 'The model could not transcribe this audio (it '
              'reported it cannot access/hear the audio). Configure an '
              'ASR (speech-to-text) key in Settings.',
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

  /// Whether an LLM reply reads as a refusal to transcribe (it cannot
  /// access/hear the audio) rather than transcribed speech (#1102).
  bool _looksLikeLlmRefusal(String response) {
    final text = response.toLowerCase().replaceAll('’', "'");
    const markers = [
      "can't access",
      'cannot access',
      "can't hear",
      'cannot hear',
      "can't listen",
      'cannot listen',
      "can't transcribe",
      'cannot transcribe',
      'unable to access',
      'unable to hear',
      'unable to listen',
      'unable to transcribe',
      'not able to access',
      'not able to hear',
      'not able to listen',
      'not able to transcribe',
      "i don't have access",
      'i do not have access',
      'no audio-capable',
      'no audio capable',
      'as an ai language model',
      "i'm unable",
      'i am unable',
    ];
    return markers.any(text.contains);
  }

  void dispose() {
    _httpClient.close();
    final asrEngine = _asrEngine;
    if (asrEngine is WhisperApiAsrEngine) {
      asrEngine.dispose();
    }
  }
}
