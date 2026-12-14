import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/database_service.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/features/lessons/data/models/lesson_block_model.dart';
import 'package:studyking/features/lessons/data/models/lesson_model.dart';
import 'package:studyking/features/lessons/services/lesson_agent_service.dart';
import 'package:studyking/features/mentor/services/tools/generate_lesson_blocks_tool.dart';
import 'package:studyking/features/teaching/data/repositories/conversation_repository.dart';
import 'test_helpers.dart';

class FakeLessonAgentService extends LessonAgentService {
  Future<Lesson?> Function({
    required String subjectId,
    required String topicId,
    required String topicTitle,
    String localeName,
    String feature,
  })? onGenerateLesson;

  FakeLessonAgentService()
      : super(
          llmService: LlmService(
            config: LlmConfiguration(
              provider: LlmProvider.openAI,
              apiKey: 'test',
            ),
          ),
          modelId: 'test',
          lessonRepository: FakeLessonRepository(),
          database: DatabaseService(
            topicRepository: FakeTopicRepository(),
            questionRepository: FakeQuestionRepository(),
            attemptRepository: FakeAttemptRepository(),
            lessonRepository: FakeLessonRepository(),
            sessionRepository: FakeSessionRepository(),
            subjectRepository: FakeSubjectRepository(),
            conversationRepository: ConversationRepository(),
            tutorSessionRepository: FakeTutorSessionRepository(),
          ),
        );

  @override
  Future<Lesson?> generateLesson({
    required String subjectId,
    required String topicId,
    required String topicTitle,
    String localeName = 'en',
    String feature = 'lesson_agent',
    String? taskType,
  }) async {
    if (onGenerateLesson != null) {
      return onGenerateLesson!(
        subjectId: subjectId,
        topicId: topicId,
        topicTitle: topicTitle,
        localeName: localeName,
        feature: feature,
      );
    }
    return null;
  }
}

void main() {
  group('GenerateLessonBlocksTool', () {
    late FakeLessonAgentService fakeService;
    late GenerateLessonBlocksTool tool;

    setUp(() {
      fakeService = FakeLessonAgentService();
      tool = GenerateLessonBlocksTool(lessonAgentService: fakeService, localeName: 'en');
    });

    test('name returns generate_lesson_blocks', () {
      expect(tool.name, 'generate_lesson_blocks');
    });

    test('description is not empty', () {
      expect(tool.description, isNotEmpty);
    });

    test('parameters has correct JSON schema shape', () {
      final params = tool.parameters;
      expect(params['type'], 'object');
      final properties = params['properties'] as Map<String, dynamic>;
      expect(properties.keys, containsAll(['subjectId', 'topicId', 'topicTitle', 'localeName']));
      expect(properties['subjectId']['type'], 'string');
      expect(properties['topicId']['type'], 'string');
      expect(properties['topicTitle']['type'], 'string');
      expect(properties['localeName']['type'], 'string');
      expect(properties['localeName']['default'], 'en');
      expect(params['required'], ['subjectId', 'topicId', 'topicTitle']);
    });

    test('execute returns success with lesson data when generation succeeds', () async {
      fakeService.onGenerateLesson = ({
        required String subjectId,
        required String topicId,
        required String topicTitle,
        String localeName = 'en',
        String feature = 'lesson_agent',
      }) async {
        return Lesson(
          id: 'lesson-123',
          subjectId: subjectId,
          title: topicTitle,
          topicId: topicId,
          blocks: [
            LessonBlock(
              id: 'b1',
              subjectId: subjectId,
              lessonId: '',
              type: LessonBlockType.text,
              content: 'Hello',
              order: 0,
            ),
          ],
          generatedBy: GeneratedBy.ai,
          createdAt: DateTime.now(),
        );
      };

      final result = await tool.execute({
        'subjectId': 'subj-1',
        'topicId': 'topic-1',
        'topicTitle': 'Algebra Basics',
      });

      expect(result, {
        'success': true,
        'lessonId': 'lesson-123',
        'blockCount': 1,
        'title': 'Algebra Basics',
      });
    });

    test('execute returns failure message when lesson generation returns null', () async {
      final result = await tool.execute({
        'subjectId': 'subj-1',
        'topicId': 'topic-1',
        'topicTitle': 'Algebra Basics',
      });

      expect(result, {
        'success': false,
        'message': 'Failed to generate lesson blocks',
      });
    });

    test('execute passes default locale when localeName is omitted', () async {
      String? capturedLocale;
      fakeService.onGenerateLesson = ({
        required String subjectId,
        required String topicId,
        required String topicTitle,
        String localeName = 'en',
        String feature = 'lesson_agent',
      }) async {
        capturedLocale = localeName;
        return null;
      };

      await tool.execute({
        'subjectId': 'subj-1',
        'topicId': 'topic-1',
        'topicTitle': 'Algebra Basics',
      });

      expect(capturedLocale, 'en');
    });

    test('execute passes custom locale when localeName is provided', () async {
      String? capturedLocale;
      fakeService.onGenerateLesson = ({
        required String subjectId,
        required String topicId,
        required String topicTitle,
        String localeName = 'en',
        String feature = 'lesson_agent',
      }) async {
        capturedLocale = localeName;
        return null;
      };

      await tool.execute({
        'subjectId': 'subj-1',
        'topicId': 'topic-1',
        'topicTitle': 'Algebra Basics',
        'localeName': 'es',
      });

      expect(capturedLocale, 'es');
    });

    test('returns a structured error when a required field is missing (#739)',
        () async {
      var called = false;
      fakeService.onGenerateLesson = ({
        required String subjectId,
        required String topicId,
        required String topicTitle,
        String localeName = 'en',
        String feature = 'lesson_agent',
      }) async {
        called = true;
        return null;
      };

      final result = await tool.execute({
        'topicId': 'topic-1',
        'topicTitle': 'Algebra Basics',
      });

      expect(result['success'], isFalse);
      expect(result['error'], contains('subjectId'));
      expect(called, isFalse);
    });

    test('returns a structured error when topicTitle is missing (#739)',
        () async {
      final result = await tool.execute({
        'subjectId': 'subj-1',
        'topicId': 'topic-1',
      });

      expect(result['success'], isFalse);
      expect(result['error'], contains('topicTitle'));
    });

    test('accepts numeric ids without throwing (#739)', () async {
      String? capturedSubjectId;
      fakeService.onGenerateLesson = ({
        required String subjectId,
        required String topicId,
        required String topicTitle,
        String localeName = 'en',
        String feature = 'lesson_agent',
      }) async {
        capturedSubjectId = subjectId;
        return null;
      };

      final result = await tool.execute({
        'subjectId': 42,
        'topicId': 7,
        'topicTitle': 'Algebra Basics',
      });

      expect(capturedSubjectId, '42');
      expect(result['success'], isFalse);
      expect(result['error'], isNull);
    });
  });
}
