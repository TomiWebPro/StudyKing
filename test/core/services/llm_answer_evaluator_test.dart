import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:studyking/core/data/extraction/asr_engine.dart';
import 'package:studyking/core/data/extraction/pdf_extractor.dart';
import 'package:studyking/core/data/extraction/transcription_extractor.dart';
import 'package:studyking/core/data/models/markscheme_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/services/llm_answer_evaluator.dart';

class _StubLlmClient extends MultimodalLlmClient {
  Result<LlmEvaluation>? nextResult;
  int callCount = 0;

  String? media;
  String? lastMediaBase64;
  String? lastMediaType;
  _StubLlmClient({this.nextResult});

  @override
  Future<Result<LlmEvaluation>> evaluate({
    required String prompt,
    required String mediaBase64,
    required String mediaType,
  }) async {
    media = mediaBase64;
    lastMediaBase64 = mediaBase64;
    lastMediaType = mediaType;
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

class _FakePdfExtractor implements PdfExtractor {
  Result<PdfExtractionResult>? nextResult;
  Uint8List? lastBytes;
  int callCount = 0;

  _FakePdfExtractor({this.nextResult});

  @override
  Future<Result<PdfExtractionResult>> extractFromFile(String filePath) async {
    throw UnimplementedError('extractFromFile is not used by the evaluator');
  }

  @override
  Future<Result<PdfExtractionResult>> extractFromBytes(Uint8List bytes) async {
    callCount++;
    lastBytes = bytes;
    return nextResult ??
        Result.success(const PdfExtractionResult(
          text: 'extracted pdf text',
          extractionMethod: 'fake',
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
  PdfExtractor? pdfExtractor,
  double threshold = 0.5,
}) =>
    LlmAnswerEvaluator(
      llmClient: llm,
      transcriptionService: transcription,
      textLlmClient: textLlm,
      pdfExtractor: pdfExtractor,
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

    test(
      'never logs the legacy file path when the payload is not base64',
      () async {
        final logs = <String>[];
        final originalDebugPrint = debugPrint;
        debugPrint = (String? message, {int? wrapWidth}) {
          if (message != null) logs.add(message);
        };
        addTearDown(() => debugPrint = originalDebugPrint);
        final evaluator = _evaluator(
          llm: _StubLlmClient(),
          transcription: _StubTranscription(),
        );

        await evaluator.evaluateFileUpload(
          'notes.pdf||/home/alice/My Documents/notes.pdf',
          _markscheme('answer'),
        );

        final logged = logs.join('\n');
        expect(logged, contains('Media payload is not valid base64'));
        expect(logged, isNot(contains('/home/alice')));
        expect(logged, isNot(contains('My Documents')));
      },
    );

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

    test('grades an unnamed bare base64 PNG as an image, never as octet-stream', () async {
      final llm = _StubLlmClient();
      final evaluator = _evaluator(llm: llm, transcription: _StubTranscription());
      final pngBase64 = base64Encode(<int>[0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);

      final result = await evaluator.evaluateFileUpload(pngBase64, _markscheme('answer'));

      expect(result.isSuccess, isTrue);
      expect(result.data!.needsManualReview, isFalse);
      expect(llm.callCount, 1);
      expect(llm.lastMediaType, 'image/png');
      expect(llm.lastMediaBase64, pngBase64);
    });

    test('derives the media type from the file name, never from the encoded body', () async {
      final llm = _StubLlmClient();
      final evaluator = _evaluator(llm: llm, transcription: _StubTranscription());
      final pngBase64 = base64Encode(<int>[0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);

      await evaluator.evaluateFileUpload('photo.jpg||$pngBase64', _markscheme('answer'));

      expect(llm.lastMediaType, 'image/jpeg');
    });

    test('reads legacy name||path uploads and sends the file bytes', () async {
      final llm = _StubLlmClient();
      final evaluator = _evaluator(llm: llm, transcription: _StubTranscription());
      final dir = await Directory.systemTemp.createTemp('file_upload_grading_');
      addTearDown(() async => dir.delete(recursive: true));
      final fileBytes = utf8.encode('student uploaded work');
      final file = File('${dir.path}/answer.png');
      await file.writeAsBytes(fileBytes);

      final result = await evaluator.evaluateFileUpload('answer.png||${file.path}', _markscheme('answer'));

      expect(result.isSuccess, isTrue);
      expect(llm.callCount, 1);
      expect(llm.lastMediaBase64, base64Encode(fileBytes));
      expect(llm.lastMediaType, 'image/png');
    });

    test('grades a name||path PDF from extracted text through the injected extractor', () async {
      final text = _StubTextLlmClient();
      final pdf = _FakePdfExtractor();
      final evaluator = _evaluator(
        llm: _StubLlmClient(),
        transcription: _StubTranscription(),
        textLlm: text,
        pdfExtractor: pdf,
      );
      final dir = await Directory.systemTemp.createTemp('pdf_upload_grading_');
      addTearDown(() async => dir.delete(recursive: true));
      final pdfBytes = utf8.encode('%PDF-1.4 fake document');
      final file = File('${dir.path}/notes.pdf');
      await file.writeAsBytes(pdfBytes);

      final result = await evaluator.evaluateFileUpload('notes.pdf||${file.path}', _markscheme('answer'));

      expect(result.isSuccess, isTrue);
      expect(pdf.callCount, 1);
      expect(pdf.lastBytes, pdfBytes);
      expect(text.callCount, 1);
      expect(text.lastPrompt, contains('extracted pdf text'));
    });

    test('flags manual review when the PDF extractor cannot read the document', () async {
      final pdf = _FakePdfExtractor(nextResult: Result.failure('no text found'));
      final evaluator = _evaluator(
        llm: _StubLlmClient(),
        transcription: _StubTranscription(),
        pdfExtractor: pdf,
      );

      final result = await evaluator.evaluateFileUpload(
        'notes.pdf||${base64Encode(utf8.encode('%PDF-1.4'))}',
        _markscheme('answer'),
      );

      expect(result.data!.needsManualReview, isTrue);
      expect(result.data!.isCorrect, isFalse);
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
        mediaBase64: 'base64png',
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
        mediaBase64: 'base64png',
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
        mediaBase64: 'b64',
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
        mediaBase64: 'b64',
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
        mediaBase64: 'b64',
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
        mediaBase64: 'b64',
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
        mediaBase64: 'base64png',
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
        mediaBase64: pdfBase64,
        mediaType: 'application/pdf',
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
        mediaBase64: 'UEsDBBQABgAIAAAAIQ==',
        mediaType:
            'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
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
