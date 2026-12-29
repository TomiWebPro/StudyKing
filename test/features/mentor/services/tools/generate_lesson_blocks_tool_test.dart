import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/database_service.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/services/llm_agent/agent_loop.dart';
import 'package:studyking/core/services/llm_agent/agent_tool.dart';
import 'package:studyking/core/services/llm_agent/idle_executor.dart';
import 'package:studyking/core/services/llm_usage_meter.dart';
import 'package:studyking/core/services/prep_budget.dart';
import 'package:studyking/features/lessons/data/models/lesson_block_model.dart';
import 'package:studyking/features/lessons/data/models/lesson_model.dart';
import 'package:studyking/features/lessons/services/lesson_agent_service.dart';
import 'package:studyking/features/mentor/services/tools/generate_lesson_blocks_tool.dart';
import 'package:studyking/features/teaching/data/repositories/conversation_repository.dart';
import 'test_helpers.dart';

class FakeLessonAgentService extends LessonAgentService {
  int generateLessonCalls = 0;
  String lastFeature = 'lesson_agent';
  String? lastTaskType;

  Future<Lesson?> Function({
    required String subjectId,
    required String topicId,
    required String topicTitle,
    String localeName,
    String feature,
    String? taskType,
  })?
  onGenerateLesson;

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
  Future<Result<Lesson>> generateLesson({
    required String subjectId,
    required String topicId,
    required String topicTitle,
    String localeName = 'en',
    String feature = 'lesson_agent',
    String? taskType,
    String sourceId = '',
  }) async {
    generateLessonCalls++;
    lastFeature = feature;
    lastTaskType = taskType;
    final lesson = onGenerateLesson != null
        ? await onGenerateLesson!(
            subjectId: subjectId,
            topicId: topicId,
            topicTitle: topicTitle,
            localeName: localeName,
            feature: feature,
            taskType: taskType,
          )
        : null;
    return lesson == null
        ? Result.failure('Failed to generate lesson')
        : Result.success(lesson);
  }
}

Lesson _buildTestLesson({
  required String subjectId,
  required String topicId,
  required String topicTitle,
}) {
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
}

/// Minimal scripted [LlmService] for the AgentLoop deferral test.
class ScriptedLlmService extends LlmService {
  final List<String> _script;
  int _index = 0;

  ScriptedLlmService(this._script)
    : super(
        config: const LlmConfiguration(
          provider: LlmProvider.openAI,
          apiKey: 'test',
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
  }) async => Result.success(_script[_index++]);
}

void main() {
  group('GenerateLessonBlocksTool', () {
    late FakeLessonAgentService fakeService;
    late GenerateLessonBlocksTool tool;

    setUp(() {
      fakeService = FakeLessonAgentService();
      tool = GenerateLessonBlocksTool(
        lessonAgentService: fakeService,
        localeName: 'en',
      );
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
      expect(
        properties.keys,
        containsAll(['subjectId', 'topicId', 'topicTitle', 'localeName']),
      );
      expect(properties['subjectId']['type'], 'string');
      expect(properties['topicId']['type'], 'string');
      expect(properties['topicTitle']['type'], 'string');
      expect(properties['localeName']['type'], 'string');
      expect(properties['localeName']['default'], 'en');
      expect(params['required'], ['subjectId', 'topicId', 'topicTitle']);
    });

    // #3750: the mentor-facing lesson tool must be a prep tool, not a live
    // AgentTool that bypasses the preparation budget.
    group('prep-tool contract (#3750)', () {
      test('is a PrepTool with the lesson-prep category', () {
        expect(tool, isA<PrepTool>());
        expect(tool.prepCategory, PrepCategory.lessonPrep);
        expect(tool.cpuClass, PrepCpuClass.heavy);
      });

      test('estimated tokens are positive', () {
        final estimate = tool.estimateTokens({
          'subjectId': 'math',
          'topicId': 'fractions',
          'topicTitle': 'Fractions',
        });
        expect(estimate.input, greaterThan(0));
        expect(estimate.output, greaterThan(0));
      });
    });

    group('execute', () {
      test(
        'execute returns success with lesson data when generation succeeds',
        () async {
          fakeService.onGenerateLesson =
              ({
                required String subjectId,
                required String topicId,
                required String topicTitle,
                String localeName = 'en',
                String feature = 'lesson_agent',
                String? taskType,
              }) async {
                return _buildTestLesson(
                  subjectId: subjectId,
                  topicId: topicId,
                  topicTitle: topicTitle,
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
        },
      );

      test(
        'execute returns failure message when lesson generation returns null',
        () async {
          final result = await tool.execute({
            'subjectId': 'subj-1',
            'topicId': 'topic-1',
            'topicTitle': 'Algebra Basics',
          });

          expect(result, {
            'success': false,
            'message': 'Failed to generate lesson',
            'error': 'Failed to generate lesson',
          });
        },
      );

      test(
        'execute passes default locale when localeName is omitted',
        () async {
          String? capturedLocale;
          fakeService.onGenerateLesson =
              ({
                required String subjectId,
                required String topicId,
                required String topicTitle,
                String localeName = 'en',
                String feature = 'lesson_agent',
                String? taskType,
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
        },
      );

      test(
        'execute passes custom locale when localeName is provided',
        () async {
          String? capturedLocale;
          fakeService.onGenerateLesson =
              ({
                required String subjectId,
                required String topicId,
                required String topicTitle,
                String localeName = 'en',
                String feature = 'lesson_agent',
                String? taskType,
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
        },
      );

      test('stamps the lesson-prep feature and task type', () async {
        fakeService.onGenerateLesson =
            ({
              required String subjectId,
              required String topicId,
              required String topicTitle,
              String localeName = 'en',
              String feature = 'lesson_agent',
              String? taskType,
            }) async {
              return _buildTestLesson(
                subjectId: subjectId,
                topicId: topicId,
                topicTitle: topicTitle,
              );
            };

        await tool.execute({
          'subjectId': 'subj-1',
          'topicId': 'topic-1',
          'topicTitle': 'Algebra Basics',
        });

        expect(fakeService.lastFeature, 'lesson_prep');
        expect(fakeService.lastTaskType, PrepCategory.lessonPrep.taskTypeKey);
      });
    });

    group('budget enforcement (#3750)', () {
      test('prep disabled for the subject -> no LLM call', () async {
        final budget = PrepBudgetService(
          meter: LlmUsageMeter(),
          budget: PrepBudget.defaults.copyWith(
            disabledSubjects: {'disabled-subj'},
          ),
        );
        final gatedTool = GenerateLessonBlocksTool(
          lessonAgentService: fakeService,
          localeName: 'en',
          budgetService: budget,
        );

        final result = await gatedTool.execute({
          'subjectId': 'disabled-subj',
          'topicId': 'topic-1',
          'topicTitle': 'Algebra Basics',
        });

        expect(result['success'], isFalse);
        expect(result['deferrable'], isTrue);
        expect(fakeService.generateLessonCalls, 0);
      });

      test('over budget -> no LLM call', () async {
        final budget = PrepBudgetService(
          meter: LlmUsageMeter(),
          budget: PrepBudget.defaults.copyWith(
            caps: {PrepCategory.lessonPrep: 1},
          ),
        );
        final gatedTool = GenerateLessonBlocksTool(
          lessonAgentService: fakeService,
          localeName: 'en',
          budgetService: budget,
        );

        final result = await gatedTool.execute({
          'subjectId': 'subj-1',
          'topicId': 'topic-1',
          'topicTitle': 'Algebra Basics',
        });

        expect(result['success'], isFalse);
        expect(result['error'], contains('budget'));
        expect(result['deferrable'], isTrue);
        expect(fakeService.generateLessonCalls, 0);
      });

      test(
        'within budget -> reservation held during the call, released after',
        () async {
          final budget = PrepBudgetService(
            meter: LlmUsageMeter(),
            budget: PrepBudget.defaults,
          );
          int reservedDuringCall = 0;
          fakeService.onGenerateLesson =
              ({
                required String subjectId,
                required String topicId,
                required String topicTitle,
                String localeName = 'en',
                String feature = 'lesson_agent',
                String? taskType,
              }) async {
                reservedDuringCall = budget.reservations.reservedFor(
                  PrepCategory.lessonPrep.taskTypeKey,
                );
                return _buildTestLesson(
                  subjectId: subjectId,
                  topicId: topicId,
                  topicTitle: topicTitle,
                );
              };

          final gatedTool = GenerateLessonBlocksTool(
            lessonAgentService: fakeService,
            localeName: 'en',
            budgetService: budget,
          );
          final result = await gatedTool.execute({
            'subjectId': 'subj-1',
            'topicId': 'topic-1',
            'topicTitle': 'Algebra Basics',
          });

          expect(result['success'], isTrue);
          expect(reservedDuringCall, greaterThan(0));
          expect(
            budget.reservations.reservedFor(
              PrepCategory.lessonPrep.taskTypeKey,
            ),
            0,
          );
        },
      );
    });

    // #3750 acceptance: AgentLoop defers this tool to the IdleExecutor like
    // every other PrepTool instead of spending a live LLM call in the turn.
    group('AgentLoop deferral (#3750)', () {
      test('defers to IdleExecutor instead of generating in the turn', () async {
        final fakeLlm = ScriptedLlmService([
          'TOOL_CALL: generate_lesson_blocks\n'
              'ARGUMENTS: {"subjectId": "chem", "topicId": "chem-atoms", "topicTitle": "Atoms"}',
        ]);
        final idleExecutor = IdleExecutor(
          shouldDeferForQuietHours: (_) => true,
        );
        final loop = AgentLoop(
          llmService: fakeLlm,
          modelId: 'test-model',
          toolRegistry: ToolRegistry()..register(tool),
          idleExecutor: idleExecutor,
        );

        final response = await loop.run(
          userMessage: 'Generate lesson blocks for my Chemistry Atoms topic',
          studentId: 'student-1',
          systemPrompt: 'You are a mentor that prepares lessons ahead of time.',
          feature: 'mentor',
        );

        expect(fakeService.generateLessonCalls, 0);
        expect(idleExecutor.queue, isNotEmpty);
        expect(
          idleExecutor.queue.first.description,
          contains('generate_lesson_blocks'),
        );
        expect(
          response.content,
          contains("I'll prepare this while you're away"),
        );
      });
    });
  });
}
