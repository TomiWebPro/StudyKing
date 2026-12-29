import 'dart:convert';
import 'dart:ui' show Locale;

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:studyking/core/data/extraction/asr_engine.dart';
import 'package:studyking/core/data/extraction/transcription_extractor.dart';
import 'package:studyking/core/data/models/markscheme_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/services/llm_answer_evaluator.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class _StubLlmClient extends MultimodalLlmClient {
  Result<LlmEvaluation>? nextResult;
  int callCount = 0;

  String? lastPrompt;
  String? media;
  String? mimeType;
  String? displayName;
  _StubLlmClient({this.nextResult});

  @override
  Future<Result<LlmEvaluation>> evaluate({
    required String prompt,
    required GradingMedia media,
  }) async {
    lastPrompt = prompt;
    this.media = media.base64;
    mimeType = media.mimeType;
    displayName = media.displayName;
    callCount++;
    return nextResult ??
        Result.success(const LlmEvaluation(isCorrect: true, score: 1.0, feedback: 'ok', confidence: 1.0));
  }
}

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

class _StubTextLlmClient extends TextLlmClient {
  Result<LlmEvaluation>? nextResult;
  int callCount = 0;
  String? lastPrompt;

  _StubTextLlmClient({this.nextResult});

  @override
  Future<Result<LlmEvaluation>> evaluateText({required String prompt}) async {
    callCount++;
    lastPrompt = prompt;
    return nextResult ??
        Result.success(const LlmEvaluation(
          isCorrect: true,
          score: 1.0,
          feedback: 'ok',
          confidence: 1.0,
        ));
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
  TextLlmClient? textLlm,
  double threshold = 0.5,
}) =>
    LlmAnswerEvaluator(
      llmClient: llm,
      transcriptionService: transcription,
      textLlmClient: textLlm,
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

    test('flags manual review without calling the LLM when no markscheme is available (#1937)', () async {
      final llm = _StubLlmClient();
      final evaluator = _evaluator(llm: llm, transcription: _StubTranscription());

      final result = await evaluator.evaluateGraphDrawing('base64data', null);

      expect(result.isSuccess, isTrue);
      expect(result.data!.needsManualReview, isTrue);
      expect(result.data!.isCorrect, isFalse);
      expect(llm.callCount, 0);
    });

    test('includes the question text in the grading prompt (#1937)', () async {
      final llm = _StubLlmClient();
      final evaluator = _evaluator(llm: llm, transcription: _StubTranscription());

      await evaluator.evaluateGraphDrawing(
        'base64data',
        _markscheme('y=2x'),
        questionText: 'Sketch the graph of y = 2x',
      );

      expect(llm.lastPrompt, contains('Sketch the graph of y = 2x'));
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

    test('only submission bytes reach the media model', () async {
      final vision = _StubLlmClient();
      final text = _StubTextLlmClient();
      final evaluator = _evaluator(llm: vision, transcription: _StubTranscription(), textLlm: text);
      final key = _markscheme('answer');
      final old = await evaluator.evaluateFileUpload('answer.png||/tmp/answer.png', key);
      expect(old.data!.needsManualReview, isTrue);
      expect(vision.callCount, 0);
      await evaluator.evaluateFileUpload('answer.png||iVBORw0KGgo=', key);
      expect(vision.media, 'iVBORw0KGgo=');
      await evaluator.evaluateFileUpload('notes.txt||${base64Encode(utf8.encode("actual submission"))}', key);
      expect(text.lastPrompt, contains('actual submission'));
    });

    test('carries the submission typed: mime from bytes, name beside it', () async {
      final vision = _StubLlmClient();
      final evaluator = _evaluator(llm: vision, transcription: _StubTranscription());
      final pngBase64 = base64Encode(const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);

      // A PNG payload misnamed .jpg: the type must come from the magic
      // bytes, never from the display name.
      await evaluator.evaluateFileUpload('photo.jpg||$pngBase64', _markscheme('answer'));

      expect(vision.callCount, 1);
      expect(vision.mimeType, 'image/png');
      expect(vision.displayName, 'photo.jpg');
      expect(vision.media, pngBase64);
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

      final result = await evaluator.evaluateFileUpload('image.png||iVBORw0KGgo=', _markscheme('answer'));

      expect(result.data!.isCorrect, isTrue);
      expect(result.data!.needsManualReview, isFalse);
    });

    test('flags manual review when LLM client fails', () async {
      final llm = _StubLlmClient(nextResult: Result.failure('boom'));
      final evaluator = _evaluator(llm: llm, transcription: _StubTranscription());

      final result = await evaluator.evaluateFileUpload('image.png||iVBORw0KGgo=', _markscheme('answer'));

      expect(result.data!.needsManualReview, isTrue);
      expect(result.data!.isCorrect, isFalse);
    });

    test('flags manual review without calling the LLM when no markscheme is available (#1937)', () async {
      final llm = _StubLlmClient();
      final evaluator = _evaluator(llm: llm, transcription: _StubTranscription());

      final result = await evaluator.evaluateFileUpload('filebytes', null);

      expect(result.isSuccess, isTrue);
      expect(result.data!.needsManualReview, isTrue);
      expect(result.data!.isCorrect, isFalse);
      expect(llm.callCount, 0);
    });

    test('picker MIME type is authoritative for images (#1676)', () async {
      final llm = _StubLlmClient();
      final evaluator = _evaluator(llm: llm, transcription: _StubTranscription());

      await evaluator.evaluateFileUpload(
        'diagram.png||iVBORw0KGgo=',
        _markscheme('answer'),
        mediaType: 'image/png',
      );

      expect(llm.callCount, 1);
      expect(llm.mimeType, 'image/png');
    });

    test('only images reach the media model; pdf and docx flag manual review (#1676)', () async {
      final llm = _StubLlmClient();
      final evaluator = _evaluator(llm: llm, transcription: _StubTranscription());

      for (final type in const [
        'application/pdf',
        'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      ]) {
        final result = await evaluator.evaluateFileUpload(
          'filebytes',
          _markscheme('answer'),
          mediaType: type,
        );
        expect(result.data!.needsManualReview, isTrue, reason: 'upload $type');
      }
      expect(llm.callCount, 0);
    });

    test('a PDF file name is not mislabelled as octet-stream or sent as an image (#1676)', () async {
      final llm = _StubLlmClient();
      final evaluator = _evaluator(llm: llm, transcription: _StubTranscription());

      final result = await evaluator.evaluateFileUpload('notes.pdf||aGVsbG8=', _markscheme('answer'));

      expect(result.data!.needsManualReview, isTrue);
      expect(llm.callCount, 0);
    });

    test('a payload mentioning pdf is not treated as PDF without picker info (#1676)', () async {
      final llm = _StubLlmClient();
      final evaluator = _evaluator(llm: llm, transcription: _StubTranscription());

      final payload = base64Encode(utf8.encode('this is not a pdf, just notes'));
      final result = await evaluator.evaluateFileUpload(payload, _markscheme('answer'));

      expect(result.data!.needsManualReview, isTrue);
      expect(llm.callCount, 0);
    });

    test('never infers the MIME type from base64 payload substrings (#1676)', () async {
      final vision = _StubLlmClient();
      final text = _StubTextLlmClient();
      final evaluator = _evaluator(llm: vision, transcription: _StubTranscription(), textLlm: text);

      final payload = base64Encode(utf8.encode('fake png doc content'));
      await evaluator.evaluateFileUpload(
        payload,
        _markscheme('answer'),
        mediaType: 'text/plain',
      );

      expect(vision.callCount, 0);
      expect(text.lastPrompt, contains('fake png doc content'));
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

    test('invokes the grader even when the transcript matches the key', () async {
      final transcription = _StubTranscription(nextResult: Result.success('hello'));
      final textLlm = _StubTextLlmClient();
      final evaluator = _evaluator(
        llm: _StubLlmClient(),
        transcription: transcription,
        textLlm: textLlm,
      );

      final result = await evaluator.evaluateAudioRecording(
        'audiobytes',
        _markscheme('hello', acceptable: ['hi']),
      );

      expect(result.data!.isCorrect, isTrue);
      expect(result.data!.needsManualReview, isFalse);
      expect(transcription.callCount, 1);
      expect(textLlm.callCount, 1);
    });

    test('grades a paraphrased transcript with the text LLM instead of marking it incorrect', () async {
      final transcription = _StubTranscription(nextResult: Result.success('the slope is two'));
      final textLlm = _StubTextLlmClient(
        nextResult: Result.success(const LlmEvaluation(
          isCorrect: true,
          score: 0.9,
          feedback: 'Slope value correct, expressed in words',
          confidence: 0.9,
        )),
      );
      final evaluator = _evaluator(
        llm: _StubLlmClient(),
        transcription: transcription,
        textLlm: textLlm,
      );

      final result = await evaluator.evaluateAudioRecording(
        'audiobytes',
        _markscheme('2'),
      );

      expect(result.data!.isCorrect, isTrue);
      expect(result.data!.needsManualReview, isFalse);
      expect(textLlm.callCount, 1);
      // The grader must see both the markscheme and the actual transcript.
      expect(textLlm.lastPrompt, contains('2'));
      expect(textLlm.lastPrompt, contains('the slope is two'));
    });

    test('flags manual review when transcript mismatches and no text LLM is configured', () async {
      final transcription = _StubTranscription(nextResult: Result.success('goodbye'));
      final evaluator = _evaluator(llm: _StubLlmClient(), transcription: transcription);

      final result = await evaluator.evaluateAudioRecording(
        'audiobytes',
        _markscheme('hello'),
      );

      // A string mismatch must never be committed as an ungraded incorrect
      // verdict that drives SM-2/mastery (#2141).
      expect(result.data!.needsManualReview, isTrue);
      expect(result.data!.isCorrect, isFalse);
    });

    test('flags manual review when text LLM grading fails', () async {
      final transcription = _StubTranscription(nextResult: Result.success('goodbye'));
      final textLlm = _StubTextLlmClient(nextResult: Result.failure('network error'));
      final evaluator = _evaluator(
        llm: _StubLlmClient(),
        transcription: transcription,
        textLlm: textLlm,
      );

      final result = await evaluator.evaluateAudioRecording(
        'audiobytes',
        _markscheme('hello'),
      );

      expect(result.data!.needsManualReview, isTrue);
      expect(result.data!.isCorrect, isFalse);
      expect(textLlm.callCount, 1);
    });

    test('flags manual review when text LLM verdict is low confidence', () async {
      final transcription = _StubTranscription(nextResult: Result.success('the slope is two'));
      final textLlm = _StubTextLlmClient(
        nextResult: Result.success(const LlmEvaluation(
          isCorrect: false,
          score: 0.0,
          feedback: 'Unclear',
          confidence: 0.2,
        )),
      );
      final evaluator = _evaluator(
        llm: _StubLlmClient(),
        transcription: transcription,
        textLlm: textLlm,
      );

      final result = await evaluator.evaluateAudioRecording(
        'audiobytes',
        _markscheme('2'),
      );

      expect(result.data!.needsManualReview, isTrue);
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

    test('matches an acceptable answer when correctAnswer is empty (#1939)',
        () async {
      final textLlm = _StubTextLlmClient();
      final evaluator = _evaluator(
        llm: _StubLlmClient(),
        transcription: _StubTranscription(),
        textLlm: textLlm,
      );

      final result = await evaluator.evaluateTextAnswer(
        question: 'q',
        answer: 'hello',
        markscheme: _markscheme('', acceptable: ['hello']),
      );

      // The acceptable answer is part of the rubric, so the answer must be
      // graded instead of short-circuited by the empty correctAnswer.
      expect(textLlm.callCount, 1);
      expect(textLlm.lastPrompt, contains('hello'));
      expect(result.data!.isCorrect, isTrue);
      expect(result.data!.needsManualReview, isFalse);
    });

    test('empty answer never matches an empty answer key (#1939)', () async {
      final textLlm = _StubTextLlmClient();
      final evaluator = _evaluator(
        llm: _StubLlmClient(),
        transcription: _StubTranscription(),
        textLlm: textLlm,
      );

      final result = await evaluator.evaluateTextAnswer(
        question: 'q',
        answer: '',
        markscheme: _markscheme('', acceptable: ['']),
      );

      expect(result.data!.isCorrect, isFalse);
      expect(result.data!.needsManualReview, isTrue);
      expect(textLlm.callCount, 0);
    });

    test('flags manual review when the markscheme has no answer key (#1939)',
        () async {
      final transcription = _StubTranscription(nextResult: Result.success('hello'));
      final evaluator = _evaluator(llm: _StubLlmClient(), transcription: transcription);

      final result = await evaluator.evaluateAudioRecording(
        'audiobytes',
        _markscheme(''),
      );

      expect(result.data!.needsManualReview, isTrue);
      expect(result.data!.isCorrect, isFalse);
      // A keyless markscheme guarantees manual review: the paid ASR call must
      // never run.
      expect(transcription.callCount, 0);
    });
  });

  group('Unavailable clients', () {
    test('UnavailableMultimodalLlmClient reports failure', () async {
      final client = UnavailableMultimodalLlmClient();
      final result = await client.evaluate(prompt: 'p', media: GradingMedia(base64: 'x', mimeType: 'image/png'));
      expect(result.isFailure, isTrue);
    });

    test('UnavailableTranscriptionService reports failure', () async {
      final service = UnavailableTranscriptionService();
      final result = await service.transcribe('audio');
      expect(result.isFailure, isTrue);
    });

    test('UnavailableTextLlmClient reports failure', () async {
      final client = UnavailableTextLlmClient();
      final result = await client.evaluateText(prompt: 'p');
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
        media: GradingMedia(base64: 'base64png', mimeType: 'image/png'),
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
        media: GradingMedia(base64: 'base64png', mimeType: 'image/png'),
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
        media: GradingMedia(base64: 'b64', mimeType: 'image/png'),
      );

      expect(result.isFailure, isTrue);
    });

    test('fails without a grade when the response is not grading JSON', () async {
      final client = _gradingClient(
        responseBody: _chatBody('I cannot grade this submission.'),
      );

      final result = await client.evaluate(
        prompt: 'p',
        media: GradingMedia(base64: 'b64', mimeType: 'image/png'),
      );

      expect(result.isFailure, isTrue);
    });

    test('fails when required grading fields are missing', () async {
      final client = _gradingClient(
        responseBody: _chatBody(jsonEncode({'feedback': 'no verdict'})),
      );

      final result = await client.evaluate(
        prompt: 'p',
        media: GradingMedia(base64: 'b64', mimeType: 'image/png'),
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
        media: GradingMedia(base64: 'b64', mimeType: 'image/png'),
      );

      expect(result.isFailure, isTrue);
      expect(result.error, contains('API key'));
    });

    test('fails for empty media without calling the LLM', () async {
      final client = _gradingClient(responseBody: _chatBody('{}'));

      final result = await client.evaluate(
        prompt: 'p',
        media: GradingMedia(base64: '   ', mimeType: 'image/png'),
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
        media: GradingMedia(base64: 'base64png', mimeType: 'image/png'),
      );

      expect(result.isSuccess, isTrue);
      final body = jsonDecode(httpClient.lastBody!) as Map<String, dynamic>;
      final messages = body['messages'] as List;
      final user = messages.last as Map<String, dynamic>;
      final content = user['content'] as List;
      expect(content.last['type'], 'image_url');
      expect(
        content.last['image_url']['url'],
        'data:image/png;base64,base64png',
      );
      // The image must not be embedded as text in the prompt.
      expect(content.first['text'], isNot(contains('base64png')));
    });

    test('refuses a PDF submission instead of sending it as an image_url part', () async {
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
      // Real PDF bytes, base64-encoded exactly like a file-upload answer.
      final pdfBase64 = base64Encode(utf8.encode(
        '%PDF-1.4\n1 0 obj\n<< /Type /Catalog >>\nendobj\ntrailer\n<< /Root 1 0 R >>\n%%EOF',
      ));

      final result = await client.evaluate(
        prompt: 'Grade this file',
        media: GradingMedia(base64: pdfBase64, mimeType: 'application/pdf'),
      );

      expect(result.isFailure, isTrue);
      expect(result.error, contains('application/pdf'));
      // The provider is never called, so no image_url part with PDF bytes is
      // ever sent.
      expect(httpClient.lastBody, isNull);
    });

    test('refuses a DOCX submission instead of sending it as an image_url part', () async {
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
        prompt: 'Grade this file',
        media: GradingMedia(base64: 'UEsDBBQABgAIAAAAIQ==', mimeType: 'application/vnd.openxmlformats-officedocument.wordprocessingml.document'),
      );

      expect(result.isFailure, isTrue);
      expect(httpClient.lastBody, isNull);
    });
  });

  group('LlmGradingTextClient', () {
    test('parses a valid grading JSON response from a text chat call', () async {
      final httpClient = _FakeChatHttpClient(
        responseBody: _chatBody(jsonEncode({
          'isCorrect': true,
          'score': 0.8,
          'feedback': 'Paraphrase accepted',
          'confidence': 0.9,
        })),
      );
      final client = LlmGradingTextClient(
        llmService: LlmService(
          config: const LlmConfiguration(
            provider: LlmProvider.openRouter,
            apiKey: 'key',
          ),
          httpClient: httpClient,
        ),
        modelId: 'text-model',
      );

      final result = await client.evaluateText(prompt: 'Grade this transcript');

      expect(result.isSuccess, isTrue);
      expect(result.data!.isCorrect, isTrue);
      expect(result.data!.score, closeTo(0.8, 0.0001));
      // Plain text message: no image_url content part for a text answer.
      final body = jsonDecode(httpClient.lastBody!) as Map<String, dynamic>;
      final messages = body['messages'] as List;
      final user = messages.last as Map<String, dynamic>;
      expect(user['content'], isA<String>());
    });

    test('fails when the LLM response is not grading JSON', () async {
      final client = LlmGradingTextClient(
        llmService: LlmService(
          config: const LlmConfiguration(
            provider: LlmProvider.openRouter,
            apiKey: 'key',
          ),
          httpClient: _FakeChatHttpClient(
            responseBody: _chatBody('I cannot grade this.'),
          ),
        ),
        modelId: 'text-model',
      );

      final result = await client.evaluateText(prompt: 'Grade this transcript');

      expect(result.isFailure, isTrue);
    });
  });

  group('parseGradingResponse', () {
    test('returns null for content without JSON', () {
      expect(parseGradingResponse('no json here'), isNull);
    });

    test('returns null for malformed JSON', () {
      expect(parseGradingResponse('{not json'), isNull);
    });

    test('rejects a response missing the required feedback field', () {
      expect(
        parseGradingResponse(
          '{"isCorrect": true, "score": 0.9, "confidence": 0.9}',
        ),
        isNull,
      );
    });

    test('rejects a non-string feedback field instead of defaulting to empty',
        () {
      expect(
        parseGradingResponse(
          '{"isCorrect": true, "score": 0.9, "feedback": 42, "confidence": 0.9}',
        ),
        isNull,
      );
    });

    test('accepts the same payload once feedback is a string', () {
      final evaluation = parseGradingResponse(
        '{"isCorrect": true, "score": 0.9, "feedback": "Well done", "confidence": 0.9}',
      );

      expect(evaluation, isNotNull);
      expect(evaluation!.feedback, 'Well done');
    });

    test('accepts a markdown-fenced JSON object via the shared decoder', () {
      final evaluation = parseGradingResponse(
        '```json\n'
        '{"isCorrect": true, "score": 0.9, "feedback": "ok", "confidence": 0.9}'
        '\n```',
      );

      expect(evaluation, isNotNull);
      expect(evaluation!.feedback, 'ok');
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

    test('rejects numeric isCorrect=2 instead of coercing to false (#1941)', () {
      expect(
        parseGradingResponse(
          '{"isCorrect": 2, "score": 0.9, "feedback": "x", "confidence": 0.9}',
        ),
        isNull,
      );
    });

    test('rejects probability-shaped isCorrect=0.85 with score 0.85 (#1941)',
        () {
      expect(
        parseGradingResponse(
          '{"isCorrect": 0.85, "score": 0.85, "feedback": "mostly right", "confidence": 0.9}',
        ),
        isNull,
      );
    });

    test('parses numeric 0 as false and 1 as true (#1941)', () {
      final zero = parseGradingResponse(
        '{"isCorrect": 0, "score": 0.0, "feedback": "x", "confidence": 0.9}',
      );
      expect(zero, isNotNull);
      expect(zero!.isCorrect, isFalse);

      final one = parseGradingResponse(
        '{"isCorrect": 1, "score": 1.0, "feedback": "x", "confidence": 0.9}',
      );
      expect(one, isNotNull);
      expect(one!.isCorrect, isTrue);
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

  group('ValidationMessagesForEvaluator.fromLocalizations (#3573)', () {
    test('English localizations map every field to its English ARB value', () {
      final en = lookupAppLocalizations(const Locale('en'));
      final messages = ValidationMessagesForEvaluator.fromLocalizations(en);

      expect(messages.noDrawingDetected, en.noDrawingDetected);
      expect(messages.pleaseProvideAnswer, en.addAnswerBeforeSubmitting);
      expect(messages.specialHandlingRequired, en.specialHandlingRequired);
      expect(messages.markschemeUnavailable, en.markschemeUnavailable);
      expect(messages.correct, en.correctFeedback);
      expect(messages.incorrect, en.incorrectFeedback);
    });

    test('Spanish localizations map every field to its Spanish ARB value', () {
      final es = lookupAppLocalizations(const Locale('es'));
      final messages = ValidationMessagesForEvaluator.fromLocalizations(es);

      expect(messages.noDrawingDetected, es.noDrawingDetected);
      expect(messages.pleaseProvideAnswer, es.addAnswerBeforeSubmitting);
      expect(messages.specialHandlingRequired, es.specialHandlingRequired);
      expect(messages.markschemeUnavailable, es.markschemeUnavailable);
      expect(messages.correct, es.correctFeedback);
      expect(messages.incorrect, es.incorrectFeedback);
    });

    test('the no-drawing verdict is Spanish end to end', () async {
      final es = lookupAppLocalizations(const Locale('es'));
      final evaluator = LlmAnswerEvaluator(
        llmClient: _StubLlmClient(),
        transcriptionService: _StubTranscription(),
        messages: ValidationMessagesForEvaluator.fromLocalizations(es),
      );

      final result = await evaluator.evaluateGraphDrawing('', _markscheme('y=2x'));

      expect(result.isSuccess, isTrue);
      expect(result.data!.feedback, es.noDrawingDetected);
      expect(
        result.data!.feedback,
        isNot(ValidationMessagesForEvaluator.english.noDrawingDetected),
        reason: 'the Spanish no-drawing hint differs from the English default',
      );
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
