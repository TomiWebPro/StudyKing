import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/markscheme_model.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/features/questions/services/question_variant_service.dart';

class _FakeRepo extends QuestionRepository {
  final Map<String, Question> store = {};
  _FakeRepo() : super();
  @override
  Future<Result<void>> create(Question q) async {
    store[q.id] = q;
    return Result.success(null);
  }

  @override
  Future<Result<Question?>> get(String key) async =>
      Result.success(store[key]);

  @override
  Future<Result<void>> save(String key, Question item) async {
    store[key] = item;
    return Result.success(null);
  }

  @override
  Future<Result<List<Question>>> getByVariantGroupId(String g) async =>
      Result.success(const []);
  @override
  Future<Result<List<Question>>> getVariantFamily(String id) async =>
      Result.success(const []);
}

class _NullFailureLlm extends LlmService {
  _NullFailureLlm()
      : super(
          config: const LlmConfiguration(
            provider: LlmProvider.ollama,
            apiKey: 'k',
            model: 'm',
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
  }) async =>
      Result.failure('null payload');
}

class _EmptyLlm extends LlmService {
  _EmptyLlm()
      : super(
          config: const LlmConfiguration(
            provider: LlmProvider.ollama,
            apiKey: 'k',
            model: 'm',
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
  }) async =>
      Result.success('');
}

Question _source() => Question(
      id: 'q1',
      text: 'What is 2 + 3?',
      type: QuestionType.singleChoice,
      difficulty: 1,
      subjectId: 'math',
      topicId: 'arith',
      options: const ['4', '5', '6'],
      markscheme: Markscheme(questionId: 'q1', correctAnswer: '5'),
      createdAt: DateTime(2026, 1, 1),
      updatedAt: DateTime(2026, 1, 1),
    );

void main() {
  group('QuestionVariantService null-safety', () {
    test('null/failure LLM payload returns failure instead of throwing',
        () async {
      final service = QuestionVariantService(
        questionRepo: _FakeRepo(),
        llmService: _NullFailureLlm(),
        modelId: 'm',
      );
      final result = await service.generateVariants(_source());
      expect(result.isFailure, isTrue);
      expect(result.error, isNotEmpty);
    });

    test('empty LLM payload returns failure instead of throwing', () async {
      final service = QuestionVariantService(
        questionRepo: _FakeRepo(),
        llmService: _EmptyLlm(),
        modelId: 'm',
      );
      final result = await service.generateVariants(_source());
      expect(result.isFailure, isTrue);
      // Behavioral: no variants persisted on empty payload.
      expect(result.error, contains('no usable variants'));
    });

    test('happy path still persists variants', () async {
      final llm = _RecordingLlm();
      final service = QuestionVariantService(
        questionRepo: _FakeRepo(),
        llmService: llm,
        modelId: 'm',
      );
      final result = await service.generateVariants(_source(), count: 1);
      expect(result.isSuccess, isTrue);
      expect((result.data ?? const []).length, 1);
    });
  });
}

class _RecordingLlm extends LlmService {
  _RecordingLlm()
      : super(
          config: const LlmConfiguration(
            provider: LlmProvider.ollama,
            apiKey: 'k',
            model: 'm',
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
  }) async =>
      Result.success(
          '[{"text":"What is 3+4?","options":["6","7"],"correctAnswer":"7","explanation":"e"}]');
}
