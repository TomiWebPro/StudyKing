import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/features/teaching/services/conversation_manager.dart';
import 'package:studyking/features/teaching/services/exercise_evaluator.dart';

class _FakeLlmService extends LlmService {
  _FakeLlmService()
      : super(
          config: const LlmConfiguration(
            provider: LlmProvider.openRouter,
            apiKey: '',
          ),
        );

  String streamResponse = 'Mock tutor response';
  String? lastSystemPrompt;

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
    return Result.success('ok');
  }

  @override
  Stream<String> chatStream({
    required String message,
    required String modelId,
    String? systemPrompt,
    String localeName = 'en',
    ConversationMemory? memory,
    List<Map<String, String>>? history,
    String feature = 'general',
    String? taskType,
    String? sessionId,
  }) async* {
    lastSystemPrompt = systemPrompt;
    yield streamResponse;
  }
}

ConversationManager buildManager(_FakeLlmService llm) {
  return ConversationManager(
    llmService: llm,
    modelId: 'm',
    sessionId: 'sess-1',
    studentId: 'stu-1',
    topicTitle: 'Algebra',
    subjectId: 'math',
    topicId: 't-1',
    localeName: 'en',
    exerciseEvaluator: ExerciseEvaluator(
      llmService: llm,
      modelId: 'm',
      localeName: 'en',
    ),
  );
}

void main() {
  group('ConversationManager student profile context', () {
    test('tutor prompt carries profile block when set (behavioral)', () async {
      final llm = _FakeLlmService();
      final manager = buildManager(llm);
      manager.studentProfileContext =
          'Student profile (evolving, from past session summaries):\n'
          '- Goals: learn Organic Chemistry in 180 days\n'
          '- Workload limit: 120 min/day max';
      expect(manager.studentProfileContext, contains('learn Organic Chemistry'));

      final chunks = await manager.sendMessage('explain algebra').toList();
      expect(chunks.join(), isNotEmpty);
      expect(llm.lastSystemPrompt, isNotNull);
      expect(llm.lastSystemPrompt,
          contains('learn Organic Chemistry in 180 days'));
    });

    test('tutor prompt omits profile block when absent', () async {
      final llm = _FakeLlmService();
      final manager = buildManager(llm);
      expect(manager.studentProfileContext, isNull);
      await manager.sendMessage('explain algebra').toList();
      expect(llm.lastSystemPrompt, isNotNull);
      expect(llm.lastSystemPrompt!.contains('Student profile (evolving'),
          isFalse);
    });
  });
}
