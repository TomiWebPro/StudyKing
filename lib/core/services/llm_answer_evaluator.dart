import 'dart:convert';
import 'dart:io';

import 'package:studyking/core/data/extraction/asr_engine.dart';
import 'package:studyking/core/data/extraction/pdf_extractor.dart';
import 'package:studyking/core/data/models/markscheme_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/string_extensions.dart';

/// Result of evaluating a rich answer (graph drawing, file upload, audio).
class EvaluationResult {
  final bool isCorrect;
  final double score;
  final String feedback;
  final bool needsManualReview;

  const EvaluationResult({
    required this.isCorrect,
    required this.score,
    required this.feedback,
    this.needsManualReview = false,
  });
}

/// Structured evaluation returned by a multimodal LLM.
class LlmEvaluation {
  final bool isCorrect;
  final double score;
  final String feedback;
  final double confidence;

  const LlmEvaluation({
    required this.isCorrect,
    required this.score,
    required this.feedback,
    required this.confidence,
  });
}

/// Abstraction over a multimodal LLM capable of grading media (images/files).
abstract class MultimodalLlmClient {
  Future<Result<LlmEvaluation>> evaluate({
    required String prompt,
    required String mediaBase64,
    required String mediaType,
  });
}

/// Abstraction over an audio transcription service.
abstract class TranscriptionService {
  Future<Result<String>> transcribe(String audioData);
}

/// Default client used when no real LLM integration is wired up. It reports
/// failure so the evaluator can gracefully flag the answer for manual review
/// instead of silently auto-grading.
class UnavailableMultimodalLlmClient extends MultimodalLlmClient {
  @override
  Future<Result<LlmEvaluation>> evaluate({
    required String prompt,
    required String mediaBase64,
    required String mediaType,
  }) async {
    return Result.failure('Multimodal LLM client is not configured');
  }
}

/// Default transcription service used when none is wired up.
class UnavailableTranscriptionService extends TranscriptionService {
  @override
  Future<Result<String>> transcribe(String audioData) async {
    return Result.failure('Transcription service is not configured');
  }
}

/// A [MultimodalLlmClient] backed by the configured [LlmService].
///
/// Follows the same pattern the teaching conversation uses for
/// image analysis: the student's media is embedded in the user
/// message as a data URL so vision-capable models can grade it.
/// The response must be a JSON object with `isCorrect`, `score`,
/// `feedback` and `confidence`; anything else is reported as a
/// failure so the evaluator flags the answer for manual review
/// instead of silently auto-grading it.
class LlmGradingMultimodalClient extends MultimodalLlmClient {
  static final Logger _logger = const Logger('LlmGradingMultimodalClient');

  final LlmService _llmService;
  final String _modelId;
  final String localeName;

  LlmGradingMultimodalClient({
    required LlmService llmService,
    required String modelId,
    this.localeName = 'en',
  })  : _llmService = llmService,
        _modelId = modelId;

  /// System prompt for grading calls. LLM-facing, so it stays
  /// `en` invariant per the i18n conventions.
  static const String gradingSystemPrompt =
      'You are a strict, fair grader for student practice answers. '
      'Respond with ONLY a JSON object, no markdown and no prose, '
      'of the form {"isCorrect": <bool>, "score": <number between '
      '0.0 and 1.0>, "feedback": <string>, "confidence": <number '
      'between 0.0 and 1.0>}.';

  @override
  Future<Result<LlmEvaluation>> evaluate({
    required String prompt,
    required String mediaBase64,
    required String mediaType,
  }) async {
    if (mediaBase64.trim().isEmpty) {
      return Result.failure('No media provided for evaluation');
    }
    // Reject anything that is not real base64 bytes (e.g. a file name or
    // local path forwarded by mistake): sending it as a data URL would
    // hand the provider garbage it cannot see, producing a meaningless
    // grade instead of a clean failure the evaluator can flag.
    if (!_isValidBase64(mediaBase64)) {
      _logger.w('Rejecting media payload that is not valid base64');
      return Result.failure('Media payload is not valid base64');
    }
    // PDFs are graded from their extracted text: a vision model receiving
    // the document bytes as an image part cannot read them, so text
    // extraction is the file-capable path for uploaded PDFs.
    if (mediaType == 'application/pdf') {
      return _evaluatePdf(prompt, mediaBase64);
    }
    final imageDataUrl = 'data:$mediaType;base64,$mediaBase64';
    final message = '$prompt\n\n'
        'The student submission is attached as an image.';
    try {
      final chatResult = await _llmService.chatWithImage(
        message: message,
        modelId: _modelId,
        imageDataUrl: imageDataUrl,
        systemPrompt: gradingSystemPrompt,
        localeName: localeName,
        feature: 'evaluation',
      );
      return _parseChatResult(chatResult);
    } catch (e) {
      _logger.w('Grading LLM evaluation threw unexpectedly', e);
      return Result.failure('Grading LLM evaluation failed: $e');
    }
  }

  /// Grades an uploaded PDF by extracting its text and sending that to a
  /// text chat instead of an image part. A PDF whose text cannot be
  /// extracted (e.g. scanned/image-only) fails so the evaluator flags
  /// the answer for manual review rather than guessing.
  Future<Result<LlmEvaluation>> _evaluatePdf(
    String prompt,
    String mediaBase64,
  ) async {
    final bytes = base64Decode(mediaBase64);
    final extraction = await PdfExtractor().extractFromBytes(bytes);
    final text = extraction.data?.text.trim() ?? '';
    if (extraction.isFailure || text.isEmpty) {
      _logger.w(
        'PDF text extraction failed; cannot grade uploaded PDF',
        extraction.error,
      );
      return Result.failure('Uploaded PDF could not be read as text');
    }
    final message = '$prompt\n\n'
        'The student submission is the following PDF document text:\n'
        '$text';
    try {
      final chatResult = await _llmService.chat(
        message: message,
        modelId: _modelId,
        systemPrompt: gradingSystemPrompt,
        localeName: localeName,
        feature: 'evaluation',
      );
      return _parseChatResult(chatResult);
    } catch (e) {
      _logger.w('PDF grading LLM evaluation threw unexpectedly', e);
      return Result.failure('Grading LLM evaluation failed: $e');
    }
  }

  /// Maps a grading chat response to an [LlmEvaluation], failing when the
  /// call failed or the response is not valid grading JSON.
  Result<LlmEvaluation> _parseChatResult(Result<String> chatResult) {
    if (chatResult.isFailure) {
      _logger.w('Grading LLM call failed', chatResult.error);
      return Result.failure(chatResult.error ?? 'Grading LLM call failed');
    }
    final evaluation = parseGradingResponse(chatResult.data!);
    if (evaluation == null) {
      _logger.w('Grading LLM response was not valid grading JSON');
      return Result.failure(
        'Grading LLM response could not be parsed as grading JSON',
      );
    }
    return Result.success(evaluation);
  }
}

/// Logger for the media-payload validation helper below.
/// Top-level (like the provider files) because the helper
/// is a library-level function, not a class member.
final _mediaPayloadLogger = const Logger('MediaPayloadValidator');

/// Whether [payload] is non-empty, strictly valid base64 that decodes
/// to at least one byte. Dart's decoder enforces both the base64
/// alphabet and a multiple-of-four length, so file names and local
/// paths (which contain characters such as `.` and `|`) are rejected.
bool _isValidBase64(String payload) {
  if (payload.trim().isEmpty) return false;
  try {
    return base64Decode(payload).isNotEmpty;
  } catch (e) {
    _mediaPayloadLogger.w('Media payload failed base64 validation', e);
    return false;
  }
}

/// Logger for the grading-response parsing helpers below.
/// Top-level (like the provider files) because the helpers
/// are library-level functions, not class members.
final _gradingParserLogger = const Logger('GradingResponseParser');

/// Parses a grading LLM response into an [LlmEvaluation].
///
/// Accepts responses that embed the JSON object in surrounding
/// prose. Returns `null` — which callers map to a failure — when
/// the response contains no parseable object or when required
/// fields are missing or out of range, so a malformed answer can
/// never produce a partial or fabricated grade.
LlmEvaluation? parseGradingResponse(String content) {
  final start = content.indexOf('{');
  final end = content.lastIndexOf('}');
  if (start < 0 || end <= start) return null;
  try {
    final map = jsonDecode(content.substring(start, end + 1))
        as Map<String, dynamic>;
    final isCorrect = _parseBoolField(map['isCorrect']);
    final score = _parseRangeField(map['score']);
    final confidence = _parseRangeField(map['confidence']);
    if (isCorrect == null || score == null || confidence == null) {
      return null;
    }
    // Cross-check the verdict against the score: a `true` verdict with a
    // failing score, or a `false` verdict with a perfect score, is
    // contradictory model output. Reject it so the caller flags the answer
    // for manual review instead of auto-grading it. Partial credit below
    // the pass mark (`false` with 0 < score < 1) stays valid.
    if ((isCorrect && score < 0.5) || (!isCorrect && score >= 1.0)) {
      _gradingParserLogger.w(
        'Rejecting contradictory grading response: isCorrect=$isCorrect score=$score',
      );
      return null;
    }
    final feedback = map['feedback'];
    return LlmEvaluation(
      isCorrect: isCorrect,
      score: score,
      feedback: feedback is String ? feedback : '',
      confidence: confidence,
    );
  } catch (e) {
    _gradingParserLogger.w('Failed to parse grading LLM response', e);
    return null;
  }
}

bool? _parseBoolField(dynamic value) {
  if (value is bool) return value;
  if (value is num) return value == 1;
  if (value is String) {
    switch (value.normalized) {
      case 'true':
      case 'yes':
      case '1':
        return true;
      case 'false':
      case 'no':
      case '0':
        return false;
    }
  }
  return null;
}

/// Parses a 0.0–1.0 grading field, rejecting (not clamping) any value
/// outside that range so malformed output such as `score: 1.7` or
/// `score: 85` (a percentage) fails parsing instead of becoming 1.0.
double? _parseRangeField(dynamic value) {
  final number =
      value is num ? value.toDouble() : (value is String ? double.tryParse(value) : null);
  if (number == null || number.isNaN || number.isInfinite) return null;
  if (number < 0.0 || number > 1.0) return null;
  return number;
}

/// A [TranscriptionService] backed by the configured [AsrEngine]
/// (e.g. the Whisper API engine). Audio answers are recorded to a
/// local file whose path is the answer string, which maps directly
/// onto [AsrEngine.transcribeFile]. When no ASR engine is
/// configured the failure surfaces to the evaluator, which flags
/// the answer for manual review.
class WhisperTranscriptionService extends TranscriptionService {
  static final Logger _logger = const Logger('WhisperTranscriptionService');

  final AsrEngine _asrEngine;

  WhisperTranscriptionService({required AsrEngine asrEngine})
      : _asrEngine = asrEngine;

  @override
  Future<Result<String>> transcribe(String audioData) async {
    if (audioData.trim().isEmpty) {
      return Result.failure('No audio provided for transcription');
    }
    if (!_asrEngine.isAvailable) {
      return Result.failure('ASR engine is not configured');
    }
    try {
      final result = await _asrEngine.transcribeFile(filePath: audioData);
      final text = result.text.trim();
      if (text.isEmpty) {
        return Result.failure(
          'Transcription produced no text (${result.extractionMethod})',
        );
      }
      return Result.success(text);
    } catch (e) {
      _logger.w('Whisper transcription failed', e);
      return Result.failure('Whisper transcription failed: $e');
    }
  }
}

/// Evaluates rich question types (graph drawing, file upload, audio recording)
/// using an injectable multimodal LLM client and transcription service.
///
/// When the underlying client is unavailable or returns a low-confidence result,
/// the evaluator flags the answer for manual review rather than silently marking
/// it correct. All public methods return [Result] and never throw.
class LlmAnswerEvaluator {
  static final Logger _logger = const Logger('LlmAnswerEvaluator');

  final MultimodalLlmClient _llmClient;
  final TranscriptionService _transcriptionService;
  final ValidationMessagesForEvaluator _messages;
  final double lowConfidenceThreshold;

  LlmAnswerEvaluator({
    required MultimodalLlmClient llmClient,
    required TranscriptionService transcriptionService,
    required ValidationMessagesForEvaluator messages,
    this.lowConfidenceThreshold = 0.5,
  })  : _llmClient = llmClient,
        _transcriptionService = transcriptionService,
        _messages = messages;

  Future<Result<EvaluationResult>> evaluateGraphDrawing(
    String drawingBase64,
    Markscheme? markscheme,
  ) async {
    if (drawingBase64.trim().isEmpty) {
      return Result.success(EvaluationResult(
        isCorrect: false,
        score: 0.0,
        feedback: _messages.noDrawingDetected,
      ));
    }

    final prompt = _buildPrompt('hand-drawn graph', markscheme);
    final llmResult = await _llmClient.evaluate(
      prompt: prompt,
      mediaBase64: drawingBase64,
      mediaType: 'image/png',
    );

    if (llmResult.isFailure) {
      _logger.w('Graph drawing LLM evaluation failed; flagging manual review', llmResult.error);
      return Result.success(_manualReview(_messages.specialHandlingRequired));
    }

    return Result.success(_fromLlm(llmResult.data!));
  }

  Future<Result<EvaluationResult>> evaluateFileUpload(
    String fileData,
    Markscheme? markscheme,
  ) async {
    if (fileData.trim().isEmpty) {
      return Result.success(EvaluationResult(
        isCorrect: false,
        score: 0.0,
        feedback: _messages.pleaseProvideAnswer,
      ));
    }

    final trimmed = fileData.trim();
    // FileUploadWidget stores "<file name>||<local path>" as the answer.
    // The grader needs the file's actual bytes, so read the file and
    // base64-encode them before handing anything to the multimodal
    // client. Forwarding the name/path string itself would put a
    // filename where the provider expects base64 bytes, and the model
    // would never see the uploaded work.
    final separatorIndex = trimmed.indexOf('||');
    final filePath = separatorIndex >= 0
        ? trimmed.substring(separatorIndex + 2).trim()
        : '';
    final fileName = separatorIndex >= 0
        ? trimmed.substring(0, separatorIndex).trim()
        : trimmed;

    String mediaBase64;
    String mediaType;

    if (filePath.isNotEmpty) {
      final bytes = await _tryReadFileBytes(filePath);
      if (bytes == null) {
        _logger.w(
          'Uploaded file could not be read; flagging manual review: $filePath',
        );
        return Result.success(_manualReview(_messages.specialHandlingRequired));
      }
      mediaBase64 = base64Encode(bytes);
      mediaType = _inferMediaType(fileName.isNotEmpty ? fileName : filePath);
    } else if (trimmed.contains('/') || trimmed.contains(r'\')) {
      // A bare local path (no "<name>||<path>" envelope).
      final bytes = await _tryReadFileBytes(trimmed);
      if (bytes != null) {
        mediaBase64 = base64Encode(bytes);
        mediaType = _inferMediaType(trimmed);
      } else if (_isValidBase64(trimmed)) {
        mediaBase64 = trimmed;
        mediaType = _inferMediaType(trimmed);
      } else {
        _logger.w(
          'Uploaded file path could not be read; flagging manual review: $trimmed',
        );
        return Result.success(_manualReview(_messages.specialHandlingRequired));
      }
    } else if (_isValidBase64(trimmed)) {
      // Already-encoded payload from a producer that encodes up front.
      mediaBase64 = trimmed;
      mediaType = _inferMediaType(trimmed);
    } else {
      _logger.w(
        'File upload payload is neither a readable file nor valid base64; '
        'flagging manual review',
      );
      return Result.success(_manualReview(_messages.specialHandlingRequired));
    }

    final prompt = _buildPrompt('uploaded file', markscheme);
    final llmResult = await _llmClient.evaluate(
      prompt: prompt,
      mediaBase64: mediaBase64,
      mediaType: mediaType,
    );

    if (llmResult.isFailure) {
      _logger.w('File upload LLM evaluation failed; flagging manual review', llmResult.error);
      return Result.success(_manualReview(_messages.specialHandlingRequired));
    }

    return Result.success(_fromLlm(llmResult.data!));
  }

  /// Reads [path]'s bytes, returning `null` when the file is missing,
  /// empty or unreadable so the caller can flag manual review.
  Future<List<int>?> _tryReadFileBytes(String path) async {
    try {
      final file = File(path);
      if (!await file.exists()) return null;
      final bytes = await file.readAsBytes();
      return bytes.isEmpty ? null : bytes;
    } catch (e) {
      _logger.w('Failed to read uploaded file: $path', e);
      return null;
    }
  }

  Future<Result<EvaluationResult>> evaluateAudioRecording(
    String audioData,
    Markscheme? markscheme,
  ) async {
    if (audioData.trim().isEmpty) {
      return Result.success(EvaluationResult(
        isCorrect: false,
        score: 0.0,
        feedback: _messages.pleaseProvideAnswer,
      ));
    }

    // A missing markscheme guarantees manual review, so check it before the
    // paid ASR call instead of transcribing audio whose transcript can never
    // be used (#1946).
    if (markscheme == null) {
      _logger.w('Audio evaluation has no markscheme; flagging manual review');
      return Result.success(_manualReview(_messages.markschemeUnavailable));
    }

    final transcriptResult = await _transcriptionService.transcribe(audioData);
    if (transcriptResult.isFailure) {
      _logger.w('Audio transcription failed; flagging manual review', transcriptResult.error);
      return Result.success(_manualReview(_messages.specialHandlingRequired));
    }

    final transcript = transcriptResult.data!;

    final isMatch = _isTypedMatch(transcript, markscheme);
    return Result.success(EvaluationResult(
      isCorrect: isMatch,
      score: isMatch ? 1.0 : 0.0,
      feedback: isMatch ? _messages.correct : _messages.incorrect,
    ));
  }

  EvaluationResult _fromLlm(LlmEvaluation ev) {
    final needsReview = ev.confidence < lowConfidenceThreshold;
    return EvaluationResult(
      isCorrect: ev.isCorrect,
      score: ev.score,
      feedback: ev.feedback,
      needsManualReview: needsReview,
    );
  }

  EvaluationResult _manualReview(String feedback) {
    return EvaluationResult(
      isCorrect: false,
      score: 0.0,
      feedback: feedback,
      needsManualReview: true,
    );
  }

  bool _isTypedMatch(String userAnswer, Markscheme markscheme) {
    if (markscheme.correctAnswer.trim().isEmpty) return false;
    if (userAnswer.normalized == markscheme.correctAnswer.normalized) return true;
    for (final acceptable in markscheme.acceptableAnswers) {
      if (userAnswer.normalized == acceptable.normalized) return true;
    }
    return false;
  }

  String _buildPrompt(String kind, Markscheme? markscheme) {
    final buffer = StringBuffer();
    buffer.writeln('You are grading a student\'s $kind for a practice question.');
    if (markscheme != null) {
      buffer.writeln('Expected / correct answer: ${markscheme.correctAnswer}');
      if (markscheme.acceptableAnswers.isNotEmpty) {
        buffer.writeln('Acceptable answers: ${markscheme.acceptableAnswers.join(', ')}');
      }
      if (markscheme.explanation != null && markscheme.explanation!.isNotEmpty) {
        buffer.writeln('Grading criteria: ${markscheme.explanation}');
      }
    }
    buffer.writeln('Decide whether the student response is correct, assign a score '
        'between 0 and 1, and report your confidence between 0 and 1.');
    return buffer.toString();
  }

  String _inferMediaType(String fileName) {
    final lower = fileName.toLowerCase();
    if (lower.endsWith('.pdf')) return 'application/pdf';
    if (lower.endsWith('.png')) return 'image/png';
    if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) return 'image/jpeg';
    if (lower.endsWith('.docx')) {
      return 'application/vnd.openxmlformats-officedocument.wordprocessingml.document';
    }
    return 'application/octet-stream';
  }
}

/// Minimal set of messages the evaluator needs. Kept separate from
/// [ValidationMessages] to avoid a circular dependency with
/// `answer_validation_service.dart`.
class ValidationMessagesForEvaluator {
  final String noDrawingDetected;
  final String pleaseProvideAnswer;
  final String specialHandlingRequired;
  final String markschemeUnavailable;
  final String correct;
  final String incorrect;

  const ValidationMessagesForEvaluator({
    this.noDrawingDetected = 'No drawing detected. Please draw something.',
    this.pleaseProvideAnswer = 'Please provide an answer',
    this.specialHandlingRequired = 'This question type requires special handling.',
    this.markschemeUnavailable = 'No markscheme available',
    this.correct = 'Correct!',
    this.incorrect = 'Incorrect.',
  });

  static const ValidationMessagesForEvaluator english = ValidationMessagesForEvaluator();
}
