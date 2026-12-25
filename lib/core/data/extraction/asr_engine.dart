import 'dart:convert';
import 'dart:io' show File;
import 'dart:math';
import 'package:http/http.dart' as http;
import 'package:studyking/core/constants/app_api_config.dart';
import 'package:studyking/core/constants/timeouts.dart';
import 'package:studyking/core/utils/bounded_body_stream.dart';
import 'package:studyking/core/utils/logger.dart';
import 'transcription_extractor.dart';

abstract class AsrEngine {
  bool get isAvailable;

  Future<TranscriptionResult> transcribeFile({
    required String filePath,
    String? language,
  });
}

class WhisperApiAsrEngine implements AsrEngine {
  /// Model name sent to OpenAI-compatible transcription servers by default.
  static const String defaultModel = 'whisper-1';

  final String? _apiKey;
  final Uri _apiUrl;

  /// Whether a plaintext endpoint on the local network may be used.
  final bool _allowLocalHttp;
  final String _model;
  final http.Client _httpClient;

  /// Whether [_httpClient] was created internally (and must be closed by
  /// [dispose]) rather than injected by the caller.
  final bool _ownsClient;
  static final Logger _logger = const Logger('WhisperApiAsrEngine');

  /// Sends may wait on server-side transcription of long audio; the body
  /// read is separately bounded by [readBoundedBody].
  static const Duration _sendTimeout = Timeouts.fiveMinutes;

  WhisperApiAsrEngine({
    String? apiKey,
    String? baseUrl,
    String? model,
    http.Client? httpClient,
    bool allowLocalHttp = true,
  })  : _apiKey = apiKey,
        _allowLocalHttp = allowLocalHttp,
        _apiUrl = _resolveApiUrl(baseUrl),
        _model = (model == null || model.trim().isEmpty)
            ? defaultModel
            : model.trim(),
        _httpClient = httpClient ?? http.Client(),
        _ownsClient = httpClient == null;

  /// Resolves the transcription endpoint. An explicit [baseUrl] (or the
  /// `OPENAI_BASE_URL` override via [ApiConfig.openAIDefaultUrl]) is
  /// honored so a self-hosted, OpenAI-compatible Whisper server can be
  /// used instead of the paid cloud — the same override every other
  /// OpenAI-compatible service in the app already respects.
  static Uri _resolveApiUrl(String? baseUrl) {
    final base =
        (baseUrl != null && baseUrl.isNotEmpty) ? baseUrl : ApiConfig.openAIDefaultUrl;
    final normalized =
        base.endsWith('/') ? base.substring(0, base.length - 1) : base;
    return Uri.parse('$normalized/audio/transcriptions');
  }

  @override
  bool get isAvailable => _apiKey != null && _apiKey.isNotEmpty;

  @override
  Future<TranscriptionResult> transcribeFile({
    required String filePath,
    String? language,
  }) async {
    if (!isAvailable) {
      _logger.w('Whisper API not available - no API key configured');
      return const TranscriptionResult(
        text: '',
        extractionMethod: 'whisper_no_api_key',
        failure: TranscriptionFailure(TranscriptionErrorCode.asrNotConfigured),
      );
    }

    try {
      final file = File(filePath);
      if (!file.existsSync()) {
        _logger.w('Whisper input file not found: $filePath');
        return const TranscriptionResult(
          text: '',
          extractionMethod: 'whisper_file_not_found',
          failure: TranscriptionFailure(TranscriptionErrorCode.audioFileNotFound),
        );
      }

      final bytes = await file.readAsBytes();
      final fileName = filePath.split('/').last;
      // As for chat requests: only a custom endpoint may be plaintext on the
      // local network, or a cloud key would travel unencrypted (#3955).
      if (!isAllowedEndpoint(_apiUrl.toString(),
          localService: _allowLocalHttp)) {
        throw const FormatException('Insecure transcription endpoint');
      }
      final request = http.MultipartRequest('POST', _apiUrl)
        ..headers['Authorization'] = 'Bearer $_apiKey'
        ..fields['model'] = _model
        ..fields['response_format'] = 'verbose_json'
        ..files.add(http.MultipartFile.fromBytes(
          'file',
          bytes,
          filename: fileName,
        ));

      if (language != null && language.isNotEmpty) {
        request.fields['language'] = language;
      }

      final streamedResponse =
          await _httpClient.send(request).timeout(_sendTimeout);
      // Bound the body (#3764): a self-hosted Whisper server must not be
      // able to buffer an unbounded response.
      final bodyResult = await readBoundedBody(
        streamedResponse,
        chunkTimeout: Timeouts.apiCall,
        deadline: _sendTimeout,
      );
      if (bodyResult.isFailure) {
        _logger.w('Whisper API response rejected: ${bodyResult.error}');
        return TranscriptionResult(
          text: '',
          extractionMethod: 'whisper_api_error',
          failure: TranscriptionFailure(
            TranscriptionErrorCode.asrException,
            technicalDetail: bodyResult.error,
          ),
        );
      }
      final responseBody = bodyResult.data!;

      if (streamedResponse.statusCode != 200) {
        _logger.w('Whisper API returned status ${streamedResponse.statusCode}: $responseBody');
        return TranscriptionResult(
          text: '',
          extractionMethod: 'whisper_api_error',
          failure: TranscriptionFailure(
            TranscriptionErrorCode.asrHttpError,
            params: {'statusCode': streamedResponse.statusCode},
            technicalDetail: responseBody,
          ),
        );
      }

      return _parseWhisperResponse(responseBody);
    } catch (e) {
      _logger.w('Whisper API transcription failed', e);
      return TranscriptionResult(
        text: '',
        extractionMethod: 'whisper_failed',
        failure: TranscriptionFailure(
          TranscriptionErrorCode.asrException,
          technicalDetail: '$e',
        ),
      );
    }
  }

  TranscriptionResult _parseWhisperResponse(String body) {
    try {
      final decoded = jsonDecode(body) as Map<String, dynamic>;
      final text = decoded['text'] as String? ?? '';
      final duration = decoded['duration'] as num?;
      final segmentsJson = decoded['segments'] as List<dynamic>?;

      List<TranscriptionSegment> segments = [];
      double totalConfidence = 0.0;
      var confidenceCount = 0;

      if (segmentsJson != null) {
        for (final seg in segmentsJson) {
          if (seg is Map<String, dynamic>) {
            final segText = seg['text'] as String? ?? '';
            final segStart = (seg['start'] as num?)?.toDouble() ?? 0.0;
            final segEnd = (seg['end'] as num?)?.toDouble() ?? 0.0;
            // avg_logprob is a log probability (<= 0); a missing field is
            // unknown confidence, not 0.0 (which exp() would turn into 100%).
            final avgLogprob = (seg['avg_logprob'] as num?)?.toDouble();
            final confidence = avgLogprob == null
                ? null
                : _avgLogprobToConfidence(avgLogprob);

            segments.add(TranscriptionSegment(
              text: segText.trim(),
              startSeconds: segStart,
              endSeconds: segEnd,
              confidence: confidence,
            ));
            if (confidence != null) {
              totalConfidence += confidence;
              confidenceCount++;
            }
          }
        }
      }

      final overallConfidence =
          confidenceCount > 0 ? totalConfidence / confidenceCount : null;

      return TranscriptionResult(
        text: text.trim(),
        durationSeconds: duration?.toInt(),
        extractionMethod: 'whisper_api',
        confidence: overallConfidence,
        segments: segments.isNotEmpty ? segments : null,
      );
    } catch (e) {
      _logger.w('Failed to parse Whisper API response', e);
      try {
        final decoded = jsonDecode(body) as Map<String, dynamic>;
        final text = decoded['text'] as String? ?? '';
        return TranscriptionResult(
          text: text.trim(),
          extractionMethod: 'whisper_api',
        );
      } catch (e) {
        _logger.w('Failed to extract fallback text from Whisper response', e);
        return const TranscriptionResult(
          text: '',
          extractionMethod: 'whisper_parse_failed',
        );
      }
    }
  }

  double _avgLogprobToConfidence(double avgLogprob) {
    final score = exp(avgLogprob);
    return score.clamp(0.0, 1.0);
  }

  /// Closes the internally created HTTP client, if any. Injected clients
  /// remain owned (and closed) by their caller.
  void dispose() {
    if (_ownsClient) _httpClient.close();
  }
}

class NoopAsrEngine implements AsrEngine {
  @override
  bool get isAvailable => false;

  @override
  Future<TranscriptionResult> transcribeFile({
    required String filePath,
    String? language,
  }) async {
    return const TranscriptionResult(
      text: '',
      extractionMethod: 'no_asr_engine',
    );
  }
}
