import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/data/models/markscheme_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/answer_validation_service.dart';
import 'package:studyking/core/services/llm_answer_evaluator.dart';

class _FakeLlmAnswerEvaluator extends LlmAnswerEvaluator {
  EvaluationResult? nextResult;
  bool shouldFail = false;
  int graphCalls = 0;
  int fileCalls = 0;
  int audioCalls = 0;
  String? lastAudioData;
  String? lastDrawing;

  _FakeLlmAnswerEvaluator()
    : super(
        llmClient: UnavailableMultimodalLlmClient(),
        transcriptionService: UnavailableTranscriptionService(),
        messages: ValidationMessagesForEvaluator.english,
      );

  @override
  Future<Result<EvaluationResult>> evaluateGraphDrawing(
    String drawingBase64,
    Markscheme? markscheme, {
    String? questionText,
  }) async {
    graphCalls++;
    lastDrawing = drawingBase64;
    if (shouldFail) return Result.failure('eval failed');
    return Result.success(
      nextResult ??
          const EvaluationResult(isCorrect: true, score: 1.0, feedback: 'ok'),
    );
  }

  @override
  Future<Result<EvaluationResult>> evaluateFileUpload(
    String fileData,
    Markscheme? markscheme, {
    String? mediaType,
    String? questionText,
  }) async {
    fileCalls++;
    if (shouldFail) return Result.failure('eval failed');
    return Result.success(
      nextResult ??
          const EvaluationResult(isCorrect: true, score: 1.0, feedback: 'ok'),
    );
  }

  @override
  Future<Result<EvaluationResult>> evaluateAudioRecording(
    String audioData,
    Markscheme? markscheme,
  ) async {
    audioCalls++;
    lastAudioData = audioData;
    if (shouldFail) return Result.failure('eval failed');
    return Result.success(
      nextResult ??
          const EvaluationResult(isCorrect: true, score: 1.0, feedback: 'ok'),
    );
  }
}

Question _question({
  required String id,
  required QuestionType type,
  String correctAnswer = '',
  List<String> acceptableAnswers = const [],
}) {
  return Question(
    id: id,
    text: 'Test question',
    type: type,
    subjectId: 'subject-a',
    topicId: 'topic-a',
    markscheme: Markscheme(
      questionId: id,
      correctAnswer: correctAnswer,
      acceptableAnswers: acceptableAnswers,
    ),
    createdAt: DateTime.now(),
    updatedAt: DateTime.now(),
  );
}

class _TextClient extends TextLlmClient {
  String? prompt;
  int calls = 0;
  bool correct = false;
  double confidence = 1;
  bool fail = false;

  @override
  Future<Result<LlmEvaluation>> evaluateText({required String prompt}) async {
    this.prompt = prompt;
    calls++;
    if (fail) return Result.failure('offline');
    return Result.success(
      LlmEvaluation(
        isCorrect: correct,
        score: correct ? 1 : 0,
        feedback: 'model',
        confidence: confidence,
      ),
    );
  }
}

void main() {
  late _TextClient client;
  late LlmAnswerEvaluator grader;
  setUp(() {
    client = _TextClient();
    grader = LlmAnswerEvaluator(
      llmClient: UnavailableMultimodalLlmClient(),
      transcriptionService: UnavailableTranscriptionService(),
      messages: ValidationMessagesForEvaluator.english,
      textLlmClient: client,
    );
  });

  for (final type in [
    QuestionType.essay,
    QuestionType.stepByStep,
    QuestionType.typedAnswer,
    QuestionType.mathExpression,
    QuestionType.singleChoice,
    QuestionType.multiChoice,
    QuestionType.canvas,
  ]) {
    test(
      '$type uses the model even for an exact match and accepts a paraphrase',
      () async {
        final q = _question(
          id: 'q',
          type: type,
          correctAnswer: 'the reference',
          acceptableAnswers: ['alternative'],
        );
        expect(await grader.gradeQuestion(q, 'the reference'), isFalse);
        client.correct = true;
        expect(await grader.gradeQuestion(q, 'formulación distinta'), isTrue);
        expect(client.calls, 2);
        final data = jsonDecode(client.prompt!.split('\n').last);
        expect(data['submission'], 'formulación distinta');
        expect(data['question'], q.text);
        expect(data['rubric']['acceptableAnswers'], ['alternative']);
      },
    );
  }

  test('shared words and negation do not award essay credit', () async {
    final q = _question(
      id: 'e',
      type: QuestionType.essay,
      correctAnswer: 'the sun rises',
    );
    expect(await grader.gradeQuestion(q, 'the sun never rises'), isFalse);
    expect(client.calls, 1);
  });

  test('passes the complete step rubric to the model', () async {
    final q = _question(
      id: 'q',
      type: QuestionType.stepByStep,
      correctAnswer: '4',
    );
    q.markscheme!.steps.add(
      MarkSchemeStep(
        stepNumber: '1',
        requiredAnswer: 'combine terms',
        points: 2,
      ),
    );
    expect(await grader.gradeQuestion(q, 'combine terms'), isFalse);
    expect(client.prompt, contains('combine terms'));
    expect(client.prompt, contains('"points":2'));
  });

  test('blank input and missing key yield no verdict', () async {
    final q = _question(
      id: 'q',
      type: QuestionType.essay,
      correctAnswer: 'key',
    );
    expect(await grader.gradeQuestion(q, ' '), isNull);
    expect(
      await grader.gradeQuestion(
        _question(id: 'q', type: QuestionType.essay),
        'answer',
      ),
      isNull,
    );
    expect(client.calls, 0);
  });

  test(
    'low confidence, unavailable clients and failures never return a grade',
    () async {
      final q = _question(
        id: 'q',
        type: QuestionType.essay,
        correctAnswer: 'key',
      );
      client.correct = true;
      client.confidence = 0.1;
      expect(await grader.gradeQuestion(q, 'key'), isNull);
      client.fail = true;
      expect(await grader.gradeQuestion(q, 'key'), isNull);
      expect(await _FakeLlmAnswerEvaluator().gradeQuestion(q, 'key'), isNull);
    },
  );

  test(
    'canvas image goes through vision and failure remains ungraded',
    () async {
      final q = _question(
        id: 'q',
        type: QuestionType.canvas,
        correctAnswer: 'line',
      );
      final vision = _FakeLlmAnswerEvaluator()..shouldFail = true;
      final image = base64Encode([137, 80, 78, 71, 13, 10, 26, 10]);
      expect(await vision.gradeQuestion(q, image), isNull);
      expect(vision.lastDrawing, image);
    },
  );

  test('graph image uses the vision client', () async {
    final media = _FakeLlmAnswerEvaluator()
      ..nextResult = const EvaluationResult(
        isCorrect: false,
        score: 0,
        feedback: 'no',
      );
    final image = base64Encode([137, 80, 78, 71, 13, 10, 26, 10]);
    final q = _question(
      id: 'q',
      type: QuestionType.graphDrawing,
      correctAnswer: 'expected',
    );
    expect(await media.gradeQuestion(q, image), isFalse);
    expect(media.graphCalls, 1);
    expect(media.lastDrawing, image);
  });

  test(
    'graph text answer uses the text client, never the vision client (#3738)',
    () async {
      final q = _question(
        id: 'q',
        type: QuestionType.graphDrawing,
        correctAnswer: 'line rises',
      );
      client.correct = true;
      expect(await grader.gradeQuestion(q, 'the line goes up'), isTrue);
      expect(client.calls, 1);
      final data = jsonDecode(client.prompt!.split('\n').last);
      expect(data['submission'], 'the line goes up');
      expect(data['question'], q.text);
    },
  );

  test('audio and upload use the respective model clients', () async {
    final media = _FakeLlmAnswerEvaluator()
      ..nextResult = const EvaluationResult(
        isCorrect: false,
        score: 0,
        feedback: 'no',
      );
    for (final type in [QuestionType.audioRecording, QuestionType.fileUpload]) {
      final q = _question(id: 'q', type: type, correctAnswer: 'expected');
      expect(await media.gradeQuestion(q, 'expected'), isFalse);
    }
    expect(media.audioCalls, 1);
    expect(media.lastAudioData, 'expected');
    expect(media.fileCalls, 1);
    expect(media.graphCalls, 0);
  });

  group('answerForHistory keeps binary payloads out of history (#3798)', () {
    final pngBytes = [137, 80, 78, 71, 13, 10, 26, 10, 1, 2, 3, 4];
    final png = base64Encode(pngBytes);
    final jpeg = base64Encode([0xFF, 0xD8, 0xFF, 0xE0, 1, 2]);

    test('canvas and graph drawing images become a compact descriptor', () {
      for (final type in [QuestionType.canvas, QuestionType.graphDrawing]) {
        final history = answerForHistory(_question(id: 'q', type: type), png);
        expect(history, binaryAnswerDescriptor('image/png', pngBytes.length));
        expect(history, isNot(contains('iVBOR')));
        expect(isBinaryAnswerDescriptor(history), isTrue);
        expect(isBinaryAnswer(history), isTrue);
      }
    });

    test('jpeg payloads keep their mime type', () {
      final history = answerForHistory(
        _question(id: 'q', type: QuestionType.graphDrawing),
        jpeg,
      );
      expect(history, contains('image/jpeg'));
      expect(history, contains('6 bytes'));
    });

    test('recognized canvas text and non-binary types stay readable', () {
      final canvas = _question(id: 'q', type: QuestionType.canvas);
      expect(answerForHistory(canvas, 'x = 2'), 'x = 2');
      expect(
        answerForHistory(
          _question(id: 'q', type: QuestionType.typedAnswer),
          png,
        ),
        png,
      );
    });

    test('upload answers keep only the file name', () {
      expect(
        answerForHistory(
          _question(id: 'q', type: QuestionType.fileUpload),
          'worksheet.pdf||$png',
        ),
        'worksheet.pdf',
      );
    });

    test('legacy raw payloads are still recognized as binary', () {
      expect(isBinaryAnswerDescriptor(png), isFalse);
      expect(isBinaryAnswer(png), isTrue);
      expect(isBinaryAnswer('hello'), isFalse);
      expect(isBinaryAnswer(''), isFalse);
    });
  });
}
