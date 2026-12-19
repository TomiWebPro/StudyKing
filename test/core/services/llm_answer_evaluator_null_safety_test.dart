import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/models/markscheme_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm_answer_evaluator.dart';

class _FailureLlm extends MultimodalLlmClient {
  @override
  Future<Result<LlmEvaluation>> evaluate({
    required String prompt,
    required String mediaBase64,
    required String mediaType,
  }) async {
    // Failure payload exercises the manual-review fallback without throwing.
    return Result.failure('null payload');
  }
}

class _EmptyTranscript extends TranscriptionService {
  @override
  Future<Result<String>> transcribe(String audioData) async =>
      Result.success('');
}

class _OkLlm extends MultimodalLlmClient {
  final LlmEvaluation value;
  _OkLlm(this.value);
  @override
  Future<Result<LlmEvaluation>> evaluate({
    required String prompt,
    required String mediaBase64,
    required String mediaType,
  }) async =>
      Result.success(value);
}

Markscheme _ms(String c) =>
    Markscheme(questionId: 'q1', correctAnswer: c);

void main() {
  group('LlmAnswerEvaluator null-safety', () {
    test('failed LLM payload flags manual review instead of throwing',
        () async {
      final e = LlmAnswerEvaluator(
        llmClient: _FailureLlm(),
        transcriptionService: _FailTranscript(),
        messages: ValidationMessagesForEvaluator.english,
      );
      final r1 = await e.evaluateGraphDrawing('abc', _ms('x'));
      expect(r1.isSuccess, isTrue);
      expect(r1.data?.needsManualReview, isTrue);

      final r2 = await e.evaluateFileUpload('abc', _ms('x'));
      expect(r2.isSuccess, isTrue);
      expect(r2.data?.needsManualReview, isTrue);
    });

    test('empty transcript flags manual review instead of throwing',
        () async {
      final e = LlmAnswerEvaluator(
        llmClient: _OkLlm(const LlmEvaluation(
            isCorrect: true, score: 1, feedback: 'ok', confidence: 1)),
        transcriptionService: _EmptyTranscript(),
        messages: ValidationMessagesForEvaluator.english,
      );
      final r = await e.evaluateAudioRecording('audio', _ms('hello'));
      expect(r.isSuccess, isTrue);
      expect(r.data?.needsManualReview, isTrue);
      expect(r.data?.isCorrect, isFalse);
    });

    test('parseGradingResponse never throws on bad shapes', () {
      expect(parseGradingResponse('no json'), isNull);
      expect(parseGradingResponse('{"isCorrect": true}'), isNull);
      expect(parseGradingResponse('[1,2,3]'), isNull);
      expect(parseGradingResponse('{"isCorrect":true,"score":{},"confidence":[]}'),
          isNull);
      // Behavioral: valid payload still parses.
      final ok = parseGradingResponse(
          '{"isCorrect":true,"score":0.5,"feedback":"f","confidence":0.9}');
      expect(ok, isNotNull);
      expect(ok!.score, 0.5);
    });
  });
}

class _FailTranscript extends TranscriptionService {
  @override
  Future<Result<String>> transcribe(String audioData) async =>
      Result.failure('unavailable');
}
