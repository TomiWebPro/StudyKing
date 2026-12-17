import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:studyking/core/data/extraction/asr_engine.dart';
import 'package:studyking/core/data/extraction/transcription_extractor.dart';
import 'package:studyking/core/data/models/markscheme_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/services/llm_answer_evaluator.dart';

class _StubLlmClient extends MultimodalLlmClient {
  Result<LlmEvaluation>? nextResult;
  int callCount = 0;
  String? lastMediaBase64;
  String? lastMediaType;

  _StubLlmClient({this.nextResult});

  @override
  Future<Result<LlmEvaluation>> evaluate({
    required String prompt,
    required String mediaBase64,
    required String mediaType,
  }) async {
    callCount++;
    lastMediaBase64 = mediaBase64;
    lastMediaType = mediaType;
    return nextResult ??
        Result.success(const LlmEvaluation(isCorrect: true, score: 1.0, feedback: 'ok', confidence: 1.0));
  }
}

/// A strictly-valid base64 payload (Dart's decoder requires a
/// multiple-of-four length over the base64 alphabet).
final _validMediaBase64 = base64Encode(utf8.encode('media-bytes'));

class _StubTranscription extends TranscriptionService {
  Result<String>? nextResult;
  int callCount = 0;

  _StubTranscription({this.nextResult});

  @override
  Future<Result<String>> transcribe(String audioData) async {
    callCount++;
    return nextResult ?? Result.success('transcribed text');
  }
}

Markscheme _markscheme(String correct, {List<String> acceptable = const []}) => Markscheme(
      questionId: 'q1',
      correctAnswer: correct,
      acceptableAnswers: acceptable,
    );

LlmAnswerEvaluator _evaluator({
  required MultimodalLlmClient llm,
  required TranscriptionService transcription,
  double threshold = 0.5,
}) =>
    LlmAnswerEvaluator(
      llmClient: llm,
      transcriptionService: transcription,
      messages: ValidationMessagesForEvaluator.english,
      lowConfidenceThreshold: threshold,
    );

void main() {
  group('LlmAnswerEvaluator - graph drawing', () {
    test('returns incorrect (no manual review) for empty drawing', () async {
      final evaluator = _evaluator(llm: _StubLlmClient(), transcription: _StubTranscription());

      final result = await evaluator.evaluateGraphDrawing('', _markscheme('y=2x'));

      expect(result.isSuccess, isTrue);
      expect(result.data!.isCorrect, isFalse);
      expect(result.data!.needsManualReview, isFalse);
    });

    test('returns correct when LLM reports correct with high confidence', () async {
      final llm = _StubLlmClient(
        nextResult: Result.success(const LlmEvaluation(
          isCorrect: true,
          score: 0.9,
          feedback: 'Slope and intercept correct',
          confidence: 0.95,
        )),
      );
      final evaluator = _evaluator(llm: llm, transcription: _StubTranscription());

      final result = await evaluator.evaluateGraphDrawing('base64data', _markscheme('y=2x'));

      expect(result.isSuccess, isTrue);
      expect(result.data!.isCorrect, isTrue);
      expect(result.data!.score, closeTo(0.9, 0.0001));
      expect(result.data!.needsManualReview, isFalse);
      expect(llm.callCount, 1);
    });

    test('flags manual review when LLM returns low confidence', () async {
      final llm = _StubLlmClient(
        nextResult: Result.success(const LlmEvaluation(
          isCorrect: true,
          score: 0.5,
          feedback: 'Uncertain',
          confidence: 0.2,
        )),
      );
      final evaluator = _evaluator(llm: llm, transcription: _StubTranscription());

      final result = await evaluator.evaluateGraphDrawing('base64data', _markscheme('y=2x'));

      expect(result.isSuccess, isTrue);
      expect(result.data!.needsManualReview, isTrue);
      expect(result.data!.isCorrect, isTrue);
    });

    test('flags manual review when LLM client fails (graceful fallback)', () async {
      final llm = _StubLlmClient(nextResult: Result.failure('network error'));
      final evaluator = _evaluator(llm: llm, transcription: _StubTranscription());

      final result = await evaluator.evaluateGraphDrawing('base64data', _markscheme('y=2x'));

      expect(result.isSuccess, isTrue);
      expect(result.data!.needsManualReview, isTrue);
      expect(result.data!.isCorrect, isFalse);
    });
  });

  group('LlmAnswerEvaluator - file upload', () {
    test('returns incorrect for empty upload', () async {
      final evaluator = _evaluator(llm: _StubLlmClient(), transcription: _StubTranscription());

      final result = await evaluator.evaluateFileUpload('', _markscheme('answer'));

      expect(result.isSuccess, isTrue);
      expect(result.data!.isCorrect, isFalse);
      expect(result.data!.needsManualReview, isFalse);
    });

    test('returns correct when LLM reports correct', () async {
      final llm = _StubLlmClient(
        nextResult: Result.success(const LlmEvaluation(
          isCorrect: true,
          score: 1.0,
          feedback: 'Matches',
          confidence: 0.9,
        )),
      );
      final evaluator = _evaluator(llm: llm, transcription: _StubTranscription());

      final result = await evaluator.evaluateFileUpload(_validMediaBase64, _markscheme('answer'));

      expect(result.data!.isCorrect, isTrue);
      expect(result.data!.needsManualReview, isFalse);
      expect(llm.lastMediaBase64, _validMediaBase64);
    });

    test('flags manual review when LLM client fails', () async {
      final llm = _StubLlmClient(nextResult: Result.failure('boom'));
      final evaluator = _evaluator(llm: llm, transcription: _StubTranscription());

      final result = await evaluator.evaluateFileUpload(_validMediaBase64, _markscheme('answer'));

      expect(result.data!.needsManualReview, isTrue);
      expect(result.data!.isCorrect, isFalse);
    });

    test('reads the uploaded file bytes and base64-encodes them before the client call', () async {
      final llm = _StubLlmClient();
      final evaluator = _evaluator(llm: llm, transcription: _StubTranscription());
      final dir = await Directory.systemTemp.createTemp('file_upload_grading_');
      addTearDown(() async => dir.delete(recursive: true));
      final fileBytes = utf8.encode('student uploaded work');
      final file = File('${dir.path}/answer.png');
      await file.writeAsBytes(fileBytes);

      // FileUploadWidget's stored format: "<file name>||<local path>".
      final result = await evaluator.evaluateFileUpload(
        'answer.png||${file.path}',
        _markscheme('answer'),
      );

      expect(result.isSuccess, isTrue);
      expect(result.data!.isCorrect, isTrue);
      expect(llm.callCount, 1);
      expect(llm.lastMediaBase64, base64Encode(fileBytes));
      expect(llm.lastMediaType, 'image/png');
    });

    test('reads a bare file path answer', () async {
      final llm = _StubLlmClient();
      final evaluator = _evaluator(llm: llm, transcription: _StubTranscription());
      final dir = await Directory.systemTemp.createTemp('file_upload_grading_');
      addTearDown(() async => dir.delete(recursive: true));
      final fileBytes = utf8.encode('bare path work');
      final file = File('${dir.path}/notes.pdf');
      await file.writeAsBytes(fileBytes);

      final result = await evaluator.evaluateFileUpload(file.path, _markscheme('answer'));

      expect(result.isSuccess, isTrue);
      expect(llm.lastMediaBase64, base64Encode(fileBytes));
      expect(llm.lastMediaType, 'application/pdf');
    });

    test('flags manual review without calling the client when the file cannot be read', () async {
      final llm = _StubLlmClient();
      final evaluator = _evaluator(llm: llm, transcription: _StubTranscription());

      final result = await evaluator.evaluateFileUpload(
        'missing.png||/nonexistent-dir-885/missing.png',
        _markscheme('answer'),
      );

      expect(result.isSuccess, isTrue);
      expect(result.data!.needsManualReview, isTrue);
      expect(result.data!.isCorrect, isFalse);
      expect(llm.callCount, 0);
    });

    test('flags manual review without calling the client for a non-base64 payload', () async {
      final llm = _StubLlmClient();
      final evaluator = _evaluator(llm: llm, transcription: _StubTranscription());

      final result = await evaluator.evaluateFileUpload('%%%not-base64%%%', _markscheme('answer'));

      expect(result.isSuccess, isTrue);
      expect(result.data!.needsManualReview, isTrue);
      expect(result.data!.isCorrect, isFalse);
      expect(llm.callCount, 0);
    });

    test('grades a bare path that is not a readable file but is valid base64', () async {
      final llm = _StubLlmClient();
      final evaluator = _evaluator(llm: llm, transcription: _StubTranscription());

      // Contains '/', so it takes the bare-path branch, but no such file
      // exists; '//8=' is valid base64, so the bytes are forwarded as-is.
      final result = await evaluator.evaluateFileUpload('//8=', _markscheme('answer'));

      expect(result.isSuccess, isTrue);
      expect(llm.callCount, 1);
      expect(llm.lastMediaBase64, '//8=');
    });

    test('flags manual review for a bare path that is neither readable nor base64', () async {
      final llm = _StubLlmClient();
      final evaluator = _evaluator(llm: llm, transcription: _StubTranscription());

      final result = await evaluator.evaluateFileUpload(
        '/nonexistent-dir-885/missing.png',
        _markscheme('answer'),
      );

      expect(result.isSuccess, isTrue);
      expect(result.data!.needsManualReview, isTrue);
      expect(result.data!.isCorrect, isFalse);
      expect(llm.callCount, 0);
    });

    test('flags manual review when the uploaded file exists but cannot be read', () async {
      final llm = _StubLlmClient();
      final evaluator = _evaluator(llm: llm, transcription: _StubTranscription());
      final dir = await Directory.systemTemp.createTemp('file_upload_unreadable_');
      addTearDown(() async {
        await Process.run('chmod', ['644', '${dir.path}/locked.png']);
        await dir.delete(recursive: true);
      });
      final file = File('${dir.path}/locked.png');
      await file.writeAsBytes(utf8.encode('locked work'));
      final chmod = await Process.run('chmod', ['000', file.path]);
      expect(chmod.exitCode, 0);

      final result = await evaluator.evaluateFileUpload(
        'locked.png||${file.path}',
        _markscheme('answer'),
      );

      expect(result.isSuccess, isTrue);
      expect(result.data!.needsManualReview, isTrue);
      expect(llm.callCount, 0);
    });
  });

  group('LlmAnswerEvaluator - audio recording', () {
    test('returns incorrect for empty audio', () async {
      final evaluator = _evaluator(llm: _StubLlmClient(), transcription: _StubTranscription());

      final result = await evaluator.evaluateAudioRecording('', _markscheme('hello'));

      expect(result.data!.isCorrect, isFalse);
      expect(result.data!.needsManualReview, isFalse);
    });

    test('flags manual review when transcription fails', () async {
      final transcription = _StubTranscription(nextResult: Result.failure('no audio engine'));
      final evaluator = _evaluator(llm: _StubLlmClient(), transcription: transcription);

      final result = await evaluator.evaluateAudioRecording('audiobytes', _markscheme('hello'));

      expect(result.data!.needsManualReview, isTrue);
      expect(result.data!.isCorrect, isFalse);
    });

    test('marks correct when transcript matches markscheme', () async {
      final transcription = _StubTranscription(nextResult: Result.success('hello'));
      final evaluator = _evaluator(llm: _StubLlmClient(), transcription: transcription);

      final result = await evaluator.evaluateAudioRecording(
        'audiobytes',
        _markscheme('hello', acceptable: ['hi']),
      );

      expect(result.data!.isCorrect, isTrue);
      expect(result.data!.needsManualReview, isFalse);
      expect(transcription.callCount, 1);
    });

    test('marks incorrect when transcript does not match markscheme', () async {
      final transcription = _StubTranscription(nextResult: Result.success('goodbye'));
      final evaluator = _evaluator(llm: _StubLlmClient(), transcription: transcription);

      final result = await evaluator.evaluateAudioRecording(
        'audiobytes',
        _markscheme('hello'),
      );

      expect(result.data!.isCorrect, isFalse);
      expect(result.data!.needsManualReview, isFalse);
    });

    test('flags manual review when no markscheme is available', () async {
      final transcription = _StubTranscription(nextResult: Result.success('hello'));
      final evaluator = _evaluator(llm: _StubLlmClient(), transcription: transcription);

      final result = await evaluator.evaluateAudioRecording('audiobytes', null);

      expect(result.data!.needsManualReview, isTrue);
      expect(result.data!.isCorrect, isFalse);
      // No markscheme means guaranteed manual review: the paid ASR call must
      // never run (#1946).
      expect(transcription.callCount, 0);
    });
  });

  group('Unavailable clients', () {
    test('UnavailableMultimodalLlmClient reports failure', () async {
      final client = UnavailableMultimodalLlmClient();
      final result = await client.evaluate(prompt: 'p', mediaBase64: 'x', mediaType: 'image/png');
      expect(result.isFailure, isTrue);
    });

    test('UnavailableTranscriptionService reports failure', () async {
      final service = UnavailableTranscriptionService();
      final result = await service.transcribe('audio');
      expect(result.isFailure, isTrue);
    });
  });

  group('LlmAnswerEvaluator - low confidence threshold', () {
    test('respects custom threshold for manual review', () async {
      final llm = _StubLlmClient(
        nextResult: Result.success(const LlmEvaluation(
          isCorrect: true,
          score: 1.0,
          feedback: 'ok',
          confidence: 0.6,
        )),
      );
      final evaluator = _evaluator(llm: llm, transcription: _StubTranscription(), threshold: 0.7);

      final result = await evaluator.evaluateGraphDrawing('d', _markscheme('y=x'));

      expect(result.data!.needsManualReview, isTrue);
    });
  });

  group('LlmGradingMultimodalClient', () {
    test('parses a valid grading JSON response', () async {
      final client = _gradingClient(
        responseBody: _chatBody(jsonEncode({
          'isCorrect': true,
          'score': 0.9,
          'feedback': 'Slope and intercept correct',
          'confidence': 0.95,
        })),
      );

      final result = await client.evaluate(
        prompt: 'Grade this graph',
        mediaBase64: _validMediaBase64,
        mediaType: 'image/png',
      );

      expect(result.isSuccess, isTrue);
      expect(result.data!.isCorrect, isTrue);
      expect(result.data!.score, closeTo(0.9, 0.0001));
      expect(result.data!.confidence, closeTo(0.95, 0.0001));
      expect(result.data!.feedback, 'Slope and intercept correct');
    });

    test('extracts grading JSON embedded in surrounding prose', () async {
      final client = _gradingClient(
        responseBody: _chatBody(
          'Sure! Here is my assessment: '
          '{"isCorrect": false, "score": 0.25, "feedback": "Wrong slope", "confidence": 0.8}',
        ),
      );

      final result = await client.evaluate(
        prompt: 'Grade this graph',
        mediaBase64: _validMediaBase64,
        mediaType: 'image/png',
      );

      expect(result.isSuccess, isTrue);
      expect(result.data!.isCorrect, isFalse);
      expect(result.data!.score, closeTo(0.25, 0.0001));
      expect(result.data!.confidence, closeTo(0.8, 0.0001));
    });

    test('rejects out-of-range score and confidence instead of clamping', () async {
      final client = _gradingClient(
        responseBody: _chatBody(jsonEncode({
          'isCorrect': true,
          'score': 1.7,
          'feedback': 'ok',
          'confidence': -0.3,
        })),
      );

      final result = await client.evaluate(
        prompt: 'p',
        mediaBase64: _validMediaBase64,
        mediaType: 'image/png',
      );

      expect(result.isFailure, isTrue);
    });

    test('fails without a grade when the response is not grading JSON', () async {
      final client = _gradingClient(
        responseBody: _chatBody('I cannot grade this submission.'),
      );

      final result = await client.evaluate(
        prompt: 'p',
        mediaBase64: _validMediaBase64,
        mediaType: 'image/png',
      );

      expect(result.isFailure, isTrue);
    });

    test('fails when required grading fields are missing', () async {
      final client = _gradingClient(
        responseBody: _chatBody(jsonEncode({'feedback': 'no verdict'})),
      );

      final result = await client.evaluate(
        prompt: 'p',
        mediaBase64: _validMediaBase64,
        mediaType: 'image/png',
      );

      expect(result.isFailure, isTrue);
    });

    test('fails when the LLM call fails (no API key configured)', () async {
      final client = _gradingClient(
        responseBody: _chatBody('{}'),
        apiKey: '',
      );

      final result = await client.evaluate(
        prompt: 'p',
        mediaBase64: _validMediaBase64,
        mediaType: 'image/png',
      );

      expect(result.isFailure, isTrue);
      expect(result.error, contains('API key'));
    });

    test('fails for empty media without calling the LLM', () async {
      final client = _gradingClient(responseBody: _chatBody('{}'));

      final result = await client.evaluate(
        prompt: 'p',
        mediaBase64: '   ',
        mediaType: 'image/png',
      );

      expect(result.isFailure, isTrue);
    });

    test('sends the submission as an image content part', () async {
      final httpClient = _FakeChatHttpClient(
        responseBody: _chatBody(jsonEncode({
          'isCorrect': true,
          'score': 1.0,
          'feedback': 'ok',
          'confidence': 1.0,
        })),
      );
      final client = LlmGradingMultimodalClient(
        llmService: LlmService(
          config: const LlmConfiguration(
            provider: LlmProvider.openRouter,
            apiKey: 'key',
          ),
          httpClient: httpClient,
        ),
        modelId: 'vision',
      );

      final result = await client.evaluate(
        prompt: 'Grade this graph',
        mediaBase64: _validMediaBase64,
        mediaType: 'image/png',
      );

      expect(result.isSuccess, isTrue);
      final body = jsonDecode(httpClient.lastBody!) as Map<String, dynamic>;
      final messages = body['messages'] as List;
      final user = messages.last as Map<String, dynamic>;
      final content = user['content'] as List;
      expect(content.last['type'], 'image_url');
      expect(
        content.last['image_url']['url'],
        'data:image/png;base64,$_validMediaBase64',
      );
      // The image must not be embedded as text in the prompt.
      expect(content.first['text'], isNot(contains(_validMediaBase64)));
    });

    test('rejects a non-base64 payload (file name/path) without calling the LLM', () async {
      final httpClient = _FakeChatHttpClient(responseBody: _chatBody('{}'));
      final client = LlmGradingMultimodalClient(
        llmService: LlmService(
          config: const LlmConfiguration(
            provider: LlmProvider.openRouter,
            apiKey: 'key',
          ),
          httpClient: httpClient,
        ),
        modelId: 'vision',
      );

      final result = await client.evaluate(
        prompt: 'Grade this upload',
        mediaBase64: 'notes.pdf||/tmp/notes.pdf',
        mediaType: 'application/pdf',
      );

      expect(result.isFailure, isTrue);
      expect(result.error, contains('not valid base64'));
      expect(httpClient.lastBody, isNull);
    });

    test('grades a PDF from its extracted text, not as an image part', () async {
      final httpClient = _FakeChatHttpClient(
        responseBody: _chatBody(jsonEncode({
          'isCorrect': true,
          'score': 1.0,
          'feedback': 'ok',
          'confidence': 1.0,
        })),
      );
      final client = LlmGradingMultimodalClient(
        llmService: LlmService(
          config: const LlmConfiguration(
            provider: LlmProvider.openRouter,
            apiKey: 'key',
          ),
          httpClient: httpClient,
        ),
        modelId: 'vision',
      );

      final result = await client.evaluate(
        prompt: 'Grade this upload',
        mediaBase64: base64Encode(_buildPdf('Photosynthesis answer')),
        mediaType: 'application/pdf',
      );

      expect(result.isSuccess, isTrue);
      expect(httpClient.lastBody, contains('Photosynthesis answer'));
      expect(httpClient.lastBody, isNot(contains('image_url')));
    });

    test('fails a PDF whose text cannot be extracted without calling the LLM', () async {
      final httpClient = _FakeChatHttpClient(responseBody: _chatBody('{}'));
      final client = LlmGradingMultimodalClient(
        llmService: LlmService(
          config: const LlmConfiguration(
            provider: LlmProvider.openRouter,
            apiKey: 'key',
          ),
          httpClient: httpClient,
        ),
        modelId: 'vision',
      );

      final result = await client.evaluate(
        prompt: 'Grade this upload',
        mediaBase64: base64Encode(utf8.encode('%PDF-1.4 garbage with no text')),
        mediaType: 'application/pdf',
      );

      expect(result.isFailure, isTrue);
      expect(httpClient.lastBody, isNull);
    });

    test('fails when the PDF grading chat throws unexpectedly', () async {
      final client = LlmGradingMultimodalClient(
        llmService: _ThrowingChatLlmService(),
        modelId: 'vision',
      );

      final result = await client.evaluate(
        prompt: 'Grade this upload',
        mediaBase64: base64Encode(_buildPdf('Photosynthesis answer')),
        mediaType: 'application/pdf',
      );

      expect(result.isFailure, isTrue);
      expect(result.error, contains('Grading LLM evaluation failed'));
    });
  });

  group('parseGradingResponse', () {
    test('returns null for content without JSON', () {
      expect(parseGradingResponse('no json here'), isNull);
    });

    test('returns null for malformed JSON', () {
      expect(parseGradingResponse('{not json'), isNull);
    });

    test('accepts numeric booleans and string-encoded numbers', () {
      final evaluation = parseGradingResponse(
        '{"isCorrect": 1, "score": "0.5", "feedback": "ok", "confidence": "0.75"}',
      );

      expect(evaluation, isNotNull);
      expect(evaluation!.isCorrect, isTrue);
      expect(evaluation.score, closeTo(0.5, 0.0001));
      expect(evaluation.confidence, closeTo(0.75, 0.0001));
    });

    test('rejects out-of-range score 1.7 instead of clamping to 1.0', () {
      expect(
        parseGradingResponse(
          '{"isCorrect": true, "score": 1.7, "feedback": "ok", "confidence": 0.9}',
        ),
        isNull,
      );
    });

    test('rejects percentage-shaped score 85 instead of clamping to 1.0', () {
      expect(
        parseGradingResponse(
          '{"isCorrect": true, "score": 85, "feedback": "ok", "confidence": 0.9}',
        ),
        isNull,
      );
    });

    test('rejects negative score and out-of-range confidence', () {
      expect(
        parseGradingResponse(
          '{"isCorrect": false, "score": -0.1, "feedback": "ok", "confidence": 0.9}',
        ),
        isNull,
      );
      expect(
        parseGradingResponse(
          '{"isCorrect": false, "score": 0.2, "feedback": "ok", "confidence": 1.7}',
        ),
        isNull,
      );
    });

    test('rejects isCorrect=true with a failing score (contradiction)', () {
      expect(
        parseGradingResponse(
          '{"isCorrect": true, "score": 0.2, "feedback": "ok", "confidence": 0.9}',
        ),
        isNull,
      );
    });

    test('rejects isCorrect=false with a perfect score (contradiction)', () {
      expect(
        parseGradingResponse(
          '{"isCorrect": false, "score": 1.0, "feedback": "ok", "confidence": 0.9}',
        ),
        isNull,
      );
    });

    test('still accepts valid partial credit (isCorrect=false, score 0.25)', () {
      final evaluation = parseGradingResponse(
        '{"isCorrect": false, "score": 0.25, "feedback": "partial", "confidence": 0.8}',
      );

      expect(evaluation, isNotNull);
      expect(evaluation!.isCorrect, isFalse);
      expect(evaluation.score, closeTo(0.25, 0.0001));
    });
  });

  group('WhisperTranscriptionService', () {
    test('returns the recognized transcript text', () async {
      final engine = _FakeAsrEngine(
        result: const TranscriptionResult(
          text: ' photosynthesis ',
          extractionMethod: 'whisper_api',
        ),
      );
      final service = WhisperTranscriptionService(asrEngine: engine);

      final result = await service.transcribe('/tmp/recording.m4a');

      expect(result.isSuccess, isTrue);
      expect(result.data, 'photosynthesis');
      expect(engine.lastFilePath, '/tmp/recording.m4a');
    });

    test('fails when the ASR engine is not configured', () async {
      final engine = _FakeAsrEngine(
        available: false,
        result: const TranscriptionResult(text: 'x', extractionMethod: 'noop'),
      );
      final service = WhisperTranscriptionService(asrEngine: engine);

      final result = await service.transcribe('/tmp/recording.m4a');

      expect(result.isFailure, isTrue);
      expect(engine.callCount, 0);
    });

    test('fails when transcription produces no text', () async {
      final engine = _FakeAsrEngine(
        result: const TranscriptionResult(
          text: '   ',
          extractionMethod: 'whisper_api',
        ),
      );
      final service = WhisperTranscriptionService(asrEngine: engine);

      final result = await service.transcribe('/tmp/recording.m4a');

      expect(result.isFailure, isTrue);
    });

    test('fails gracefully when the ASR engine throws', () async {
      final engine = _FakeAsrEngine(
        shouldThrow: true,
        result: const TranscriptionResult(text: 'x', extractionMethod: 'whisper_api'),
      );
      final service = WhisperTranscriptionService(asrEngine: engine);

      final result = await service.transcribe('/tmp/recording.m4a');

      expect(result.isFailure, isTrue);
      expect(result.error, contains('Whisper transcription failed'));
    });

    test('fails for empty audio without touching the engine', () async {
      final engine = _FakeAsrEngine(
        result: const TranscriptionResult(text: 'x', extractionMethod: 'whisper_api'),
      );
      final service = WhisperTranscriptionService(asrEngine: engine);

      final result = await service.transcribe('');

      expect(result.isFailure, isTrue);
      expect(engine.callCount, 0);
    });
  });
}

class _FakeChatHttpClient extends http.BaseClient {
  final String responseBody;
  final int statusCode;
  String? lastBody;

  _FakeChatHttpClient({required this.responseBody, this.statusCode = 200});

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (request is http.Request) {
      lastBody = request.body;
    }
    return http.StreamedResponse(
      Stream.value(utf8.encode(responseBody)),
      statusCode,
    );
  }
}

/// LlmService whose [chat] throws instead of returning a failure result,
/// so the evaluator's own catch around the chat call is exercised.
class _ThrowingChatLlmService extends LlmService {
  _ThrowingChatLlmService()
      : super(
          config: const LlmConfiguration(
            provider: LlmProvider.openRouter,
            apiKey: 'test-key',
          ),
        );

  @override
  Future<Result<String>> chat({
    required String message,
    required String modelId,
    String? systemPrompt,
    String localeName = 'en',
    ConversationMemory? memory,
    List<Map<String, String>>? history,
    String feature = 'general',
    String? taskType,
    String? sessionId,
  }) async {
    throw Exception('chat exploded');
  }
}

class _FakeAsrEngine extends AsrEngine {
  final bool available;
  final TranscriptionResult result;
  final bool shouldThrow;

  int callCount = 0;
  String? lastFilePath;

  _FakeAsrEngine({
    this.available = true,
    required this.result,
    this.shouldThrow = false,
  });

  @override
  bool get isAvailable => available;

  @override
  Future<TranscriptionResult> transcribeFile({
    required String filePath,
    String? language,
  }) async {
    callCount++;
    lastFilePath = filePath;
    if (shouldThrow) {
      throw Exception('ASR engine exploded');
    }
    return result;
  }
}

LlmGradingMultimodalClient _gradingClient({
  required String responseBody,
  int statusCode = 200,
  String apiKey = 'test-key',
  String modelId = 'test-model',
}) {
  return LlmGradingMultimodalClient(
    llmService: LlmService(
      config: LlmConfiguration(
        provider: LlmProvider.openRouter,
        apiKey: apiKey,
      ),
      httpClient: _FakeChatHttpClient(responseBody: responseBody, statusCode: statusCode),
    ),
    modelId: modelId,
  );
}

String _chatBody(String content) => jsonEncode({
      'choices': [
        {'message': {'content': content}},
      ],
      'usage': {'prompt_tokens': 10, 'completion_tokens': 5},
    });

/// Builds a minimal uncompressed PDF whose single page shows [pageText],
/// mirroring the fixture style of pdf_extractor_test.dart.
Uint8List _buildPdf(String pageText) {
  const fontNum = 5;
  final content = 'BT /F1 12 Tf 72 720 Td ($pageText) Tj ET';
  final buffer = StringBuffer('%PDF-1.4\n');
  buffer.writeln('1 0 obj\n<< /Type /Catalog /Pages 2 0 R >>\nendobj');
  buffer.writeln('2 0 obj\n<< /Type /Pages /Kids [3 0 R] /Count 1 >>\nendobj');
  buffer.writeln(
    '3 0 obj\n<< /Type /Page /Parent 2 0 R /Contents 4 0 R '
    '/Resources << /Font << /F1 $fontNum 0 R >> >> >>\nendobj',
  );
  buffer.writeln(
    '4 0 obj\n<< /Length ${content.length} >>\nstream\n$content\nendstream\nendobj',
  );
  buffer.writeln(
    '$fontNum 0 obj\n<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>\nendobj',
  );
  buffer.writeln('trailer\n<< /Root 1 0 R >>\nstartxref\n0\n%%EOF');
  return Uint8List.fromList(buffer.toString().codeUnits);
}
