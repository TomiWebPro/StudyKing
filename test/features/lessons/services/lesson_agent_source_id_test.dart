import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/database_service.dart';
import 'package:studyking/core/data/repositories/attempt_repository.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/features/lessons/data/repositories/lesson_repository.dart';
import 'package:studyking/features/lessons/services/lesson_agent_service.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/features/subjects/data/repositories/subject_repository.dart';
import 'package:studyking/features/teaching/data/repositories/conversation_repository.dart';
import 'package:studyking/features/teaching/data/repositories/tutor_session_repository.dart';

class _FakeLlmService extends LlmService {
  _FakeLlmService()
      : super(
          config: const LlmConfiguration(
            provider: LlmProvider.ollama,
            apiKey: 'k',
            baseUrl: '',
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
    bool cacheable = true,
  }) async {
    return Result.success(jsonEncode([
      {'type': 'text', 'content': 'Block content', 'order': 0},
    ]));
  }
}

class _RecordingLessonRepository extends LessonRepository {
  String? lastSourceId;

  @override
  Future<Result<void>> create(covariant dynamic lesson) async {
    // Record the sourceId edge so the test can assert traceability.
    try {
      lastSourceId = (lesson as dynamic).sourceId as String?;
    } catch (_) {
      lastSourceId = null;
    }
    return Result.success(null);
  }
}

DatabaseService _dummyDatabase() {
  return DatabaseService(
    topicRepository: TopicRepository(),
    questionRepository: QuestionRepository(),
    attemptRepository: AttemptRepository(),
    lessonRepository: LessonRepository(),
    sessionRepository: SessionRepository(),
    subjectRepository: SubjectRepository(),
    conversationRepository: ConversationRepository(),
    tutorSessionRepository: TutorSessionRepository(),
  );
}

void main() {
  group('LessonAgentService sourceId', () {
    test('generateLessonFromSource stamps sourceId on the persisted lesson',
        () async {
      final repo = _RecordingLessonRepository();
      final service = LessonAgentService(
        llmService: _FakeLlmService(),
        modelId: 'm',
        lessonRepository: repo,
        database: _dummyDatabase(),
      );
      final result = await service.generateLessonFromSource(
        subjectId: 'sub1',
        topicId: 't1',
        topicTitle: 'T',
        sourceContent: 'content',
        localeName: 'en',
        sourceId: 'src-123',
      );
      expect(result.isSuccess, isTrue);
      final lesson = result.data;
      expect(lesson, isNotNull);
      // Behavioral: the persisted lesson carries the originating source id.
      expect(lesson!.sourceId, 'src-123');
      expect(repo.lastSourceId, 'src-123');
    });

    test('generateLesson defaults sourceId to empty for ad-hoc lessons',
        () async {
      final repo = _RecordingLessonRepository();
      final service = LessonAgentService(
        llmService: _FakeLlmService(),
        modelId: 'm',
        lessonRepository: repo,
        database: _dummyDatabase(),
      );
      final result = await service.generateLesson(
        subjectId: 'sub1',
        topicId: 't1',
        topicTitle: 'T',
        localeName: 'en',
      );
      expect(result.isSuccess, isTrue);
      final lesson = result.data;
      expect(lesson, isNotNull);
      expect(lesson!.sourceId, isEmpty);
      expect(repo.lastSourceId, isEmpty);
    });

    test('generateLesson stamps explicit sourceId', () async {
      final repo = _RecordingLessonRepository();
      final service = LessonAgentService(
        llmService: _FakeLlmService(),
        modelId: 'm',
        lessonRepository: repo,
        database: _dummyDatabase(),
      );
      final result = await service.generateLesson(
        subjectId: 'sub1',
        topicId: 't1',
        topicTitle: 'T',
        localeName: 'en',
        sourceId: 'src-9',
      );
      expect(result.isSuccess, isTrue);
      final lesson = result.data;
      expect(lesson!.sourceId, 'src-9');
      expect(repo.lastSourceId, 'src-9');
    });
  });
}
