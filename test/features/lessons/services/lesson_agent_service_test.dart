import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/database_service.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/services/llm_task_manager.dart';
import 'package:studyking/features/lessons/data/models/lesson_block_model.dart';
import 'package:studyking/features/lessons/data/models/lesson_model.dart';
import 'package:studyking/features/lessons/data/repositories/lesson_repository.dart';
import 'package:studyking/features/lessons/services/lesson_agent_service.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/core/data/repositories/attempt_repository.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/features/subjects/data/repositories/subject_repository.dart';
import 'package:studyking/features/teaching/data/repositories/conversation_repository.dart';
import 'package:studyking/features/teaching/data/repositories/tutor_session_repository.dart';
import '../../../helpers/recording_llm.dart';

class _FakeLlmService extends LlmService {
  Result<String>? _nextResult;
  bool shouldThrow = false;

  /// Captures the most recent `feature` value passed to [chat].
  String lastFeature = 'general';

  /// Captures the most recent `message` passed to [chat] (#939 prompt bound).
  String lastMessage = '';

  /// All feature values received across calls, for multi-call assertions.
  final List<String> featureHistory = [];

  _FakeLlmService() : super(
    config: LlmConfiguration(provider: LlmProvider.ollama, apiKey: 'test-key'),
  );

  void setResult(Result<String> result) => _nextResult = result;
  void setFailNext() => shouldThrow = true;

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
    lastFeature = feature;
    lastMessage = message;
    featureHistory.add(feature);
    if (shouldThrow) {
      throw Exception('LLM API error');
    }
    if (_nextResult != null) {
      final r = _nextResult!;
      _nextResult = null;
      return r;
    }
    return Result.success(jsonEncode([
      {'type': 'text', 'content': 'Introduction', 'order': 0},
      {'type': 'slide', 'content': 'Key concepts', 'order': 1},
    ]));
  }
}

/// Fake that records per-call LlmTasks on a shared manager: one child that
/// inherits the service's run-scoped attribution id from the ambient zone,
/// and one concurrent foreground task that must never be charged to the
/// lesson (#2242).
class _TaskTrackingFakeLlmService extends _FakeLlmService {
  _TaskTrackingFakeLlmService(this.taskManager);

  final LlmTaskManager taskManager;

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
    // Per-call child task: no explicit sessionId, so it inherits the
    // service's attribution id from the zone, like the real LlmService.
    final childId = taskManager.createTask(feature: feature, modelId: modelId);
    taskManager.startTask(childId);
    taskManager.completeTask(childId, tokensUsed: 300, estimatedCost: 0.003);

    // Concurrent foreground tutor task: must stay out of the lesson total.
    final concurrentId = taskManager.createTask(
      feature: 'tutor',
      modelId: modelId,
      sessionId: 'tutor-session',
    );
    taskManager.startTask(concurrentId);
    taskManager.completeTask(
      concurrentId,
      tokensUsed: 900,
      estimatedCost: 0.009,
    );

    return super.chat(
      message: message,
      modelId: modelId,
      systemPrompt: systemPrompt,
      localeName: localeName,
      memory: memory,
      history: history,
      feature: feature,
      taskType: taskType,
      sessionId: sessionId,
    );
  }
}

class _FakeLessonRepository extends LessonRepository {
  final Map<String, Lesson> _storage = {};
  bool throwOnCreate = false;
  String? lastCreatedId;

  @override
  Future<Result<void>> create(Lesson lesson) async {
    if (throwOnCreate) return Result.failure('Create failed');
    _storage[lesson.id] = lesson;
    lastCreatedId = lesson.id;
    return Result.success(null);
  }

  @override
  Future<Result<Lesson?>> get(String id) async {
    return Result.success(_storage[id]);
  }

  @override
  Future<Result<List<Lesson>>> getAll() async {
    return Result.success(_storage.values.toList());
  }

  @override
  Future<Result<List<Lesson>>> getBySubject(String subjectId) async {
    return Result.success(_storage.values.where((l) => l.subjectId == subjectId).toList());
  }

  @override
  Future<Result<List<Lesson>>> getByTopic(String topicId) async {
    return Result.success(_storage.values.where((l) => l.topicId == topicId).toList());
  }

  @override
  Future<Result<List<Lesson>>> getBySubjectAndTopic(
      String subjectId, String topicId) async {
    return Result.success(_storage.values
        .where((l) => l.subjectId == subjectId && l.topicId == topicId).toList());
  }

  @override
  Future<Result<void>> addBlock(LessonBlock block) async {
    return Result.success(null);
  }

  @override
  Future<Result<List<LessonBlock>>> getBlocksForLesson(String lessonId) async {
    return Result.success([]);
  }

  @override
  Future<Result<List<LessonBlock>>> getBlocksBySubject(String subjectId) async {
    return Result.success([]);
  }

  @override
  Future<Result<void>> delete(String id) async {
    _storage.remove(id);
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
  group('LessonAgentService', () {
    late _FakeLlmService fakeLlm;
    late _FakeLessonRepository fakeLessonRepo;
    late LessonAgentService service;

    setUp(() {
      fakeLlm = _FakeLlmService();
      fakeLessonRepo = _FakeLessonRepository();
      service = LessonAgentService(
        llmService: fakeLlm,
        modelId: 'test-model',
        lessonRepository: fakeLessonRepo,
        database: _dummyDatabase(),
      );
    });

    group('generateLesson', () {
      test('generates lesson from valid LLM JSON response', () async {
        final lesson = (await service.generateLesson(
          subjectId: 'sub-1',
          topicId: 'topic-1',
          topicTitle: 'Algebra Basics',
          localeName: 'en',
        )).data;

        expect(lesson, isNotNull);
        expect(lesson!.subjectId, 'sub-1');
        expect(lesson.topicId, 'topic-1');
        expect(lesson.title, 'Algebra Basics');
        expect(lesson.generatedBy, GeneratedBy.ai);
        expect(lesson.blocks.length, 2);
        expect(lesson.blocks[0].type, LessonBlockType.text);
        expect(lesson.blocks[0].content, 'Introduction');
        expect(lesson.blocks[1].type, LessonBlockType.slide);
        expect(lesson.blocks[1].content, 'Key concepts');
        expect(lesson.blocks[1].order, 1);
        // Every persisted block carries its owning lesson and subject (#1988).
        for (final block in lesson.blocks) {
          expect(block.lessonId, lesson.id);
          expect(block.subjectId, 'sub-1');
        }
      });

      test('a JSON wrapper preserves the chart fence inside a slide', () async {
        const chart = '```line Distance\nt | d\n0 | 0\n1 | 2\n```';
        final json = jsonEncode([
          {'type': 'slide', 'content': chart, 'order': 0},
        ]);
        fakeLlm.setResult(Result.success('```json\n$json\n```'));
        final lesson = (await service.generateLesson(
          subjectId: 'sub-1',
          topicId: 'topic-1',
          topicTitle: 'Distance',
          localeName: 'en',
        )).data;
        expect(lesson!.blocks.single.content, chart);
      });

      test('persists lesson in repository', () async {
        (await service.generateLesson(
          subjectId: 'sub-1',
          topicId: 'topic-1',
          topicTitle: 'Algebra',
          localeName: 'en',
        )).data;

        expect(fakeLessonRepo.lastCreatedId, isNotNull);
        final saved = await fakeLessonRepo.get(fakeLessonRepo.lastCreatedId!);
        expect(saved.isSuccess, isTrue);
        expect(saved.data, isNotNull);
        expect(saved.data!.title, 'Algebra');
      });

      test('charges only this run\'s tasks and marks the parent aggregated (#2242)',
          () async {
        final taskManager = LlmTaskManager();
        final trackingLlm = _TaskTrackingFakeLlmService(taskManager);
        final serviceWithTasks = LessonAgentService(
          llmService: trackingLlm,
          modelId: 'test-model',
          lessonRepository: fakeLessonRepo,
          database: _dummyDatabase(),
          taskManager: taskManager,
        );

        final result = await serviceWithTasks.generateLesson(
          subjectId: 'sub-1',
          topicId: 'topic-1',
          topicTitle: 'Algebra',
          localeName: 'en',
        );

        expect(result.isSuccess, isTrue);
        final parent = taskManager.tasks.firstWhere(
          (t) => t.feature == 'lesson_agent' && t.sessionId == null,
        );
        // Aggregated-parent contract: the parent carries only this run's
        // child spend and is flagged so portal totals count it once.
        expect(parent.isAggregatedParent, isTrue);
        expect(parent.tokensUsed, 300);
        expect(parent.estimatedCost, closeTo(0.003, 1e-9));
        // The per-call child was stamped with the run-scoped attribution id,
        // never with a teaching session id (#2171).
        final child = taskManager.tasks.firstWhere(
          (t) => t.attributionId == parent.id,
        );
        expect(child.sessionId, isNull);
        expect(child.tokensUsed, 300);
        // The concurrent tutor task keeps its own spend, uncoupled.
        final concurrent = taskManager.tasks.firstWhere(
          (t) => t.sessionId == 'tutor-session',
        );
        expect(concurrent.tokensUsed, 900);
      });

      test('LLM failure returns Result.failure and persists nothing (#2743)', () async {
        fakeLlm.setResult(Result.failure('LLM error'));

        final result = await service.generateLesson(
          subjectId: 'sub-1',
          topicId: 'topic-1',
          topicTitle: 'Calculus',
          localeName: 'en',
        );

        expect(result.isFailure, isTrue);
        expect(result.error, contains('LLM error'));
        expect(result.data, isNull);
        // No placeholder lesson may be persisted as if generation succeeded.
        expect(fakeLessonRepo.lastCreatedId, isNull);
        expect((await fakeLessonRepo.getAll()).data, isEmpty);
      });

      test('valid scalar JSON is not persisted as a raw-text block (#947)', () async {
        fakeLlm.setResult(Result.success('null'));

        final result = await service.generateLesson(
          subjectId: 'sub-1',
          topicId: 'topic-1',
          topicTitle: 'Physics',
          localeName: 'en',
        );

        expect(result.isFailure, isTrue);
        expect(result.data, isNull);
        expect(fakeLessonRepo.lastCreatedId, isNull);
        expect((await fakeLessonRepo.getAll()).data, isEmpty);
      });

      test('propagates repository failure as Result.failure (#2743)', () async {
        fakeLessonRepo.throwOnCreate = true;

        final result = await service.generateLesson(
          subjectId: 'sub-1',
          topicId: 'topic-1',
          topicTitle: 'Chemistry',
          localeName: 'en',
        );

        expect(result.isFailure, isTrue);
        expect(result.error, contains('Create failed'));
        expect(result.data, isNull);
      });

      test('handles LLM service exception as Result.failure', () async {
        fakeLlm.setFailNext();

        final result = await service.generateLesson(
          subjectId: 'sub-1',
          topicId: 'topic-1',
          topicTitle: 'Biology',
          localeName: 'en',
        );

        expect(result.isFailure, isTrue);
        expect(result.data, isNull);
        expect(fakeLessonRepo.lastCreatedId, isNull);
      });
    });

    group('feature parameter', () {
      test('passes default feature "lesson_agent" to LlmService.chat', () async {
        (await service.generateLesson(
          subjectId: 'sub-1',
          topicId: 'topic-1',
          topicTitle: 'Algebra',
          localeName: 'en',
        )).data;

        expect(fakeLlm.lastFeature, 'lesson_agent');
      });

      test('passes explicit "lesson_prep" feature to LlmService.chat', () async {
        (await service.generateLesson(
          subjectId: 'sub-1',
          topicId: 'topic-1',
          topicTitle: 'Algebra',
          localeName: 'en',
          feature: 'lesson_prep',
        )).data;

        expect(fakeLlm.lastFeature, 'lesson_prep');
      });

      test('passes explicit "lesson_prep" feature in generateLessonFromSource',
          () async {
        fakeLlm.setResult(Result.success(jsonEncode([
          {'type': 'slide', 'content': 'Source slide', 'order': 0},
        ])));

        (await service.generateLessonFromSource(
          subjectId: 'sub-1',
          topicId: 'topic-1',
          topicTitle: 'From Source',
          sourceContent: 'Chapter 1',
          localeName: 'en',
          feature: 'lesson_prep',
        )).data;

        expect(fakeLlm.lastFeature, 'lesson_prep');
      });
    });

    group('generateLessonFromSource', () {
      test('generates lesson from source content with valid LLM response', () async {
        fakeLlm.setResult(Result.success(jsonEncode([
          {'type': 'slide', 'content': 'Source-based slide', 'order': 0},
        ])));

        final lesson = (await service.generateLessonFromSource(
          subjectId: 'sub-1',
          topicId: 'topic-1',
          topicTitle: 'From Source',
          sourceContent: 'Chapter 1 content',
          localeName: 'en',
        )).data;

        expect(lesson, isNotNull);
        expect(lesson!.blocks.length, 1);
        expect(lesson.blocks[0].content, 'Source-based slide');
      });

      test('LLM failure returns Result.failure with the cause (#2743)', () async {
        fakeLlm.setResult(Result.failure('LLM error'));

        final result = await service.generateLessonFromSource(
          subjectId: 'sub-1',
          topicId: 'topic-1',
          topicTitle: 'Failed Source',
          sourceContent: 'Some content',
          localeName: 'en',
        );

        expect(result.isFailure, isTrue);
        expect(result.error, contains('LLM error'));
        expect(result.data, isNull);
        expect(fakeLessonRepo.lastCreatedId, isNull);
      });

      test('propagates repository failure as Result.failure (#2743)', () async {
        fakeLlm.setResult(Result.success(jsonEncode([
          {'type': 'text', 'content': 'Content', 'order': 0},
        ])));
        fakeLessonRepo.throwOnCreate = true;

        final result = await service.generateLessonFromSource(
          subjectId: 'sub-1',
          topicId: 'topic-1',
          topicTitle: 'Repo Fail',
          sourceContent: 'Content',
          localeName: 'en',
        );

        expect(result.isFailure, isTrue);
        expect(result.error, contains('Create failed'));
        expect(result.data, isNull);
      });

      test('empty LLM parse returns Result.failure (#2743)', () async {
        fakeLlm.setResult(Result.success(jsonEncode(<dynamic>[])));

        final result = await service.generateLessonFromSource(
          subjectId: 'sub-1',
          topicId: 'topic-1',
          topicTitle: 'Empty Source',
          sourceContent: 'Content',
          localeName: 'en',
        );

        expect(result.isFailure, isTrue);
        expect(result.data, isNull);
        expect(fakeLessonRepo.lastCreatedId, isNull);
      });
      test('returns failure when LLM chat throws for source', () async {
        fakeLlm.setFailNext();

        final lessonResult = await service.generateLessonFromSource(
          subjectId: 'sub-1',
          topicId: 'topic-1',
          topicTitle: 'Throwing Source',
          sourceContent: 'Content',
          localeName: 'en',
        );

        expect(lessonResult.isFailure, isTrue);
        expect(lessonResult.error, contains('LLM API error'));
        expect(lessonResult.data, isNull);
      });

      // #2243: a failed create must be logged, not silently dropped.
      test('failed create is logged and returned as Result.failure (#2243)',
          () async {
        fakeLlm.setResult(Result.success(jsonEncode([
          {'type': 'text', 'content': 'Content', 'order': 0},
        ])));
        fakeLessonRepo.throwOnCreate = true;

        final records = <String>[];
        final originalPrint = debugPrint;
        debugPrint =
            (String? message, {int? wrapWidth}) => records.add(message ?? '');

        final result = await service.generateLessonFromSource(
          subjectId: 'sub-1',
          topicId: 'topic-1',
          topicTitle: 'Repo Fail Source',
          sourceContent: 'Content',
          localeName: 'en',
        );

        debugPrint = originalPrint;

        expect(result.isFailure, isTrue);
        expect(
          records.any((r) => r.contains('Failed to persist generated lesson')),
          isTrue,
          reason: 'expected _logger.w to log createResult.error',
        );
      });
    });

    group('validationStatus', () {
      test('AI-generated lesson is flagged pending (not silently approved)', () async {
        final lesson = (await service.generateLesson(
          subjectId: 'sub-1',
          topicId: 'topic-1',
          topicTitle: 'Algebra',
          localeName: 'en',
        )).data;

        expect(lesson, isNotNull);
        expect(lesson!.generatedBy, GeneratedBy.ai);
        expect(lesson.validationStatus, ValidationStatus.pending);
      });

      test('LLM failure yields no lesson at all, never an approved placeholder (#2743)', () async {
        // A real student journey: the LLM fails, so generation must fail
        // truthfully — no generic blocks persisted as a normal AI lesson
        // that callers could announce as ready (vision §4.3).
        fakeLlm.setResult(Result.failure('LLM error'));

        final result = await service.generateLesson(
          subjectId: 'sub-1',
          topicId: 'topic-1',
          topicTitle: 'Calculus',
          localeName: 'en',
        );

        expect(result.isFailure, isTrue);
        expect(result.data, isNull);
        expect((await fakeLessonRepo.getAll()).data, isEmpty);
      });

      test('source-generated lesson is flagged pending', () async {
        fakeLlm.setResult(Result.success(jsonEncode([
          {'type': 'slide', 'content': 'Source-based slide', 'order': 0},
        ])));

        final lesson = (await service.generateLessonFromSource(
          subjectId: 'sub-1',
          topicId: 'topic-1',
          topicTitle: 'From Source',
          sourceContent: 'Chapter 1 content',
          localeName: 'en',
        )).data;

        expect(lesson, isNotNull);
        expect(lesson!.generatedBy, GeneratedBy.ai);
        expect(lesson.validationStatus, ValidationStatus.pending);
      });
    });

    group('_parseBlock malformed handling', () {
      test('skips malformed block, logs warning, and returns valid blocks', () async {
        // LLM returns one valid block and one malformed block (non-map) to trigger
        // _parseBlock catch path. Malformed blocks should be skipped (return null)
        // and logged via _logger.w('Skipping malformed lesson block', e).
        fakeLlm.setResult(Result.success(jsonEncode([
          {'type': 'text', 'content': 'Valid content', 'order': 0},
          123, // malformed: not a Map, forces cast exception in _parseBlock
          {'type': 'slide', 'content': 'Another valid', 'order': 2},
        ])));

        final records = <String>[];
        final originalPrint = debugPrint;
        debugPrint = (String? message, {int? wrapWidth}) => records.add(message ?? '');

        final lesson = (await service.generateLesson(
          subjectId: 'sub-1',
          topicId: 'topic-1',
          topicTitle: 'Malformed Test',
          localeName: 'en',
        )).data;

        debugPrint = originalPrint;

        // Should not throw and should skip malformed block
        expect(lesson, isNotNull);
        expect(lesson!.blocks.length, 2);
        expect(lesson.blocks[0].content, 'Valid content');
        expect(lesson.blocks[1].content, 'Another valid');
        // Verify the malformed-block log was emitted
        expect(
          records.any((r) => r.contains('Skipping malformed lesson block')),
          isTrue,
          reason: 'expected _logger.w to be called for malformed block',
        );
      });

      test('skips all-malformed blocks and fails without persisting (#2743)', () async {
        // When every block is malformed, _parseBlocks yields an empty list
        // so generation fails truthfully instead of falling back to
        // placeholder blocks.
        fakeLlm.setResult(Result.success(jsonEncode([
          123,
          'not a map',
          45.6,
        ])));

        final records = <String>[];
        final originalPrint = debugPrint;
        debugPrint = (String? message, {int? wrapWidth}) => records.add(message ?? '');

        final result = await service.generateLesson(
          subjectId: 'sub-1',
          topicId: 'topic-1',
          topicTitle: 'All Malformed',
          localeName: 'en',
        );

        debugPrint = originalPrint;

        expect(result.isFailure, isTrue);
        expect(result.data, isNull);
        expect(fakeLessonRepo.lastCreatedId, isNull);
        expect(
          records.any((r) => r.contains('Skipping malformed lesson block')),
          isTrue,
        );
      });
    });

    group('_parseBlock field coercion (#2540)', () {
      test('numeric content and string order are coerced, block kept', () async {
        fakeLlm.setResult(Result.success(jsonEncode([
          {'type': 'slide', 'content': 123, 'order': '2'},
        ])));

        final lesson = (await service.generateLesson(
          subjectId: 'sub-1',
          topicId: 'topic-1',
          topicTitle: 'Coercion',
          localeName: 'en',
        )).data;

        expect(lesson, isNotNull);
        expect(lesson!.blocks.single.type, LessonBlockType.slide);
        expect(lesson.blocks.single.content, '123');
        expect(lesson.blocks.single.order, 2);
      });

      test('numeric order is truncated to int', () async {
        fakeLlm.setResult(Result.success(jsonEncode([
          {'type': 'text', 'content': 'Body', 'order': 2.7},
        ])));

        final lesson = (await service.generateLesson(
          subjectId: 'sub-1',
          topicId: 'topic-1',
          topicTitle: 'Coercion',
          localeName: 'en',
        )).data;

        expect(lesson, isNotNull);
        expect(lesson!.blocks.single.order, 2);
      });

      test('numeric type is coerced to text instead of dropping the block',
          () async {
        fakeLlm.setResult(Result.success(jsonEncode([
          {'type': 7, 'content': 'Kept body', 'order': 0},
        ])));

        final lesson = (await service.generateLesson(
          subjectId: 'sub-1',
          topicId: 'topic-1',
          topicTitle: 'Coercion',
          localeName: 'en',
        )).data;

        expect(lesson, isNotNull);
        expect(lesson!.blocks.single.type, LessonBlockType.text);
        expect(lesson.blocks.single.content, 'Kept body');
      });

      test('case-variant type name still maps to its enum', () async {
        fakeLlm.setResult(Result.success(jsonEncode([
          {'type': 'Slide', 'content': 'Body', 'order': 0},
        ])));

        final lesson = (await service.generateLesson(
          subjectId: 'sub-1',
          topicId: 'topic-1',
          topicTitle: 'Coercion',
          localeName: 'en',
        )).data;

        expect(lesson, isNotNull);
        expect(lesson!.blocks.single.type, LessonBlockType.slide);
      });

      test('map content is stringified, block kept', () async {
        fakeLlm.setResult(Result.success(jsonEncode([
          {
            'type': 'text',
            'content': {'body': 'structured'},
            'order': 0,
          },
        ])));

        final lesson = (await service.generateLesson(
          subjectId: 'sub-1',
          topicId: 'topic-1',
          topicTitle: 'Coercion',
          localeName: 'en',
        )).data;

        expect(lesson, isNotNull);
        expect(lesson!.blocks.single.content, contains('structured'));
      });

      test('quiz options array and answerKey are parsed into the block',
          () async {
        fakeLlm.setResult(Result.success(jsonEncode([
          {
            'type': 'quiz',
            'content': 'Pick one?',
            'order': 0,
            'options': ['A', 'B'],
            'answerKey': 'A',
          },
        ])));

        final lesson = (await service.generateLesson(
          subjectId: 'sub-1',
          topicId: 'topic-1',
          topicTitle: 'Coercion',
          localeName: 'en',
        )).data;

        expect(lesson, isNotNull);
        expect(lesson!.blocks.single.options, ['A', 'B']);
        expect(lesson.blocks.single.answerKey, 'A');
      });

      test('missing options field yields an empty list, not null', () async {
        fakeLlm.setResult(Result.success(jsonEncode([
          {'type': 'quiz', 'content': 'Open question?', 'order': 0},
        ])));

        final lesson = (await service.generateLesson(
          subjectId: 'sub-1',
          topicId: 'topic-1',
          topicTitle: 'Coercion',
          localeName: 'en',
        )).data;

        expect(lesson, isNotNull);
        expect(lesson!.blocks.single.options, isNotNull);
        expect(lesson.blocks.single.options, isEmpty);
      });

      test('single string option is coerced to a one-item list', () async {
        fakeLlm.setResult(Result.success(jsonEncode([
          {
            'type': 'quiz',
            'content': 'Pick one?',
            'order': 0,
            'options': 'Only choice',
          },
        ])));

        final lesson = (await service.generateLesson(
          subjectId: 'sub-1',
          topicId: 'topic-1',
          topicTitle: 'Coercion',
          localeName: 'en',
        )).data;

        expect(lesson, isNotNull);
        expect(lesson!.blocks.single.options, ['Only choice']);
      });
    });

    group('_parseBlocksFromText markers', () {
      test('parses #visual: marker as visual block', () async {
        // Non-JSON text triggers the _parseBlocksFromText fallback path.
        fakeLlm.setResult(Result.success(
          '#slide: Intro\n#visual:\nflowchart TD\nA --> B',
        ));

        final lesson = (await service.generateLesson(
          subjectId: 'sub-1',
          topicId: 'topic-1',
          topicTitle: 'Topic',
          localeName: 'en',
        )).data;

        expect(lesson, isNotNull);
        expect(lesson!.blocks.length, 2);
        expect(lesson.blocks[0].type, LessonBlockType.slide);
        expect(lesson.blocks[0].content, 'Intro');
        expect(lesson.blocks[1].type, LessonBlockType.visual);
        expect(lesson.blocks[1].content, contains('flowchart TD'));
      });

      test('parses visual: marker (without hash) as visual block', () async {
        fakeLlm.setResult(Result.success(
          'visual:\nbarChart\nQ1 30',
        ));

        final lesson = (await service.generateLesson(
          subjectId: 'sub-1',
          topicId: 'topic-1',
          topicTitle: 'Topic',
          localeName: 'en',
        )).data;

        expect(lesson, isNotNull);
        expect(lesson!.blocks.length, 1);
        expect(lesson.blocks[0].type, LessonBlockType.visual);
        expect(lesson.blocks[0].content, contains('barChart'));
      });

      test('parses #analogy: marker as analogy block', () async {
        fakeLlm.setResult(Result.success(
          '#analogy:\nLife is like a box of chocolates',
        ));

        final lesson = (await service.generateLesson(
          subjectId: 'sub-1',
          topicId: 'topic-1',
          topicTitle: 'Topic',
          localeName: 'en',
        )).data;

        expect(lesson, isNotNull);
        expect(lesson!.blocks.length, 1);
        expect(lesson.blocks[0].type, LessonBlockType.analogy);
        expect(lesson.blocks[0].content, contains('box of chocolates'));
      });

      test('parses analogy: marker (without hash) as analogy block', () async {
        fakeLlm.setResult(Result.success(
          'analogy:\nLearning is like tending a garden',
        ));

        final lesson = (await service.generateLesson(
          subjectId: 'sub-1',
          topicId: 'topic-1',
          topicTitle: 'Topic',
          localeName: 'en',
        )).data;

        expect(lesson, isNotNull);
        expect(lesson!.blocks.length, 1);
        expect(lesson.blocks[0].type, LessonBlockType.analogy);
        expect(lesson.blocks[0].content, contains('tending a garden'));
      });

      test('preserves order and types across multiple markers', () async {
        fakeLlm.setResult(Result.success(
          '#slide: Intro\n'
          '#visual:\nflowchart LR\nX --> Y\n'
          '#analogy:\nAnalogy text',
        ));

        final lesson = (await service.generateLesson(
          subjectId: 'sub-1',
          topicId: 'topic-1',
          topicTitle: 'Topic',
          localeName: 'en',
        )).data;

        expect(lesson, isNotNull);
        expect(lesson!.blocks.length, 3);
        expect(lesson.blocks[0].type, LessonBlockType.slide);
        expect(lesson.blocks[0].content, 'Intro');
        expect(lesson.blocks[1].type, LessonBlockType.visual);
        expect(lesson.blocks[1].content, contains('flowchart LR'));
        expect(lesson.blocks[2].type, LessonBlockType.analogy);
        expect(lesson.blocks[2].content, 'Analogy text');
      });

      // #2744: detection and stripping share one anchored match on the
      // left-trimmed line, so indented and colon-less markers produce
      // clean content with no marker text leaking through.
      test('indented, colon-less and normal slide markers strip cleanly (#2744)', () async {
        fakeLlm.setResult(Result.success(
          '  #slide: Indented intro\n'
          '#slide Colon-less intro\n'
          '#slide: Normal intro',
        ));

        final lesson = (await service.generateLesson(
          subjectId: 'sub-1',
          topicId: 'topic-1',
          topicTitle: 'Topic',
          localeName: 'en',
        )).data;

        expect(lesson, isNotNull);
        expect(lesson!.blocks.length, 3);
        expect(lesson.blocks[0].type, LessonBlockType.slide);
        expect(lesson.blocks[0].content, 'Indented intro');
        expect(lesson.blocks[1].type, LessonBlockType.slide);
        expect(lesson.blocks[1].content, 'Colon-less intro');
        expect(lesson.blocks[2].type, LessonBlockType.slide);
        expect(lesson.blocks[2].content, 'Normal intro');
        for (final block in lesson.blocks) {
          expect(block.content, isNot(contains('#slide')));
          expect(block.content, isNot(startsWith('slide')));
        }
      });

      test('indented colon-less marker for another type strips cleanly (#2744)', () async {
        fakeLlm.setResult(Result.success(
          '   #quiz capital of France?',
        ));

        final lesson = (await service.generateLesson(
          subjectId: 'sub-1',
          topicId: 'topic-1',
          topicTitle: 'Topic',
          localeName: 'en',
        )).data;

        expect(lesson, isNotNull);
        expect(lesson!.blocks.length, 1);
        expect(lesson.blocks[0].type, LessonBlockType.quiz);
        expect(lesson.blocks[0].content, 'capital of France?');
      });
    });
    group('#947 prose-wrapped / scalar JSON parsing', () {
      test('parses prose-wrapped fenced JSON into structured blocks', () async {
        final json = jsonEncode([
          {'type': 'text', 'content': 'Wrapped intro', 'order': 0},
          {'type': 'slide', 'content': 'Wrapped slide', 'order': 1},
        ]);
        fakeLlm.setResult(
          Result.success(
            'Here are the blocks:\n```json\n$json\n```\nHope this helps!',
          ),
        );

        final lesson = (await service.generateLesson(
          subjectId: 'sub-1',
          topicId: 'topic-1',
          topicTitle: 'Topic',
          localeName: 'en',
        )).data;

        expect(lesson, isNotNull);
        expect(lesson!.blocks.length, 2);
        expect(lesson.blocks[0].type, LessonBlockType.text);
        expect(lesson.blocks[0].content, 'Wrapped intro');
        expect(lesson.blocks[1].type, LessonBlockType.slide);
        expect(lesson.blocks[1].content, 'Wrapped slide');
        expect(
          lesson.blocks.any((b) => b.content.contains('Here are the blocks')),
          isFalse,
          reason: 'prose must not be persisted as a raw-text block',
        );
      });

      test('parses prose-wrapped markdown-fenced JSON', () async {
        final json = jsonEncode([
          {'type': 'slide', 'content': 'Markdown fenced', 'order': 0},
        ]);
        fakeLlm.setResult(
          Result.success('Sure!\n```markdown\n$json\n```\nDone.'),
        );

        final lesson = (await service.generateLesson(
          subjectId: 'sub-1',
          topicId: 'topic-1',
          topicTitle: 'Topic',
          localeName: 'en',
        )).data;

        expect(lesson!.blocks.length, 1);
        expect(lesson.blocks[0].content, 'Markdown fenced');
      });

      test(
        'parses prose-wrapped unfenced JSON via balanced extraction',
        () async {
          final json = jsonEncode([
            {'type': 'quiz', 'content': 'Unfenced quiz?', 'order': 0},
          ]);
          fakeLlm.setResult(Result.success('Here you go: $json Enjoy!'));

          final lesson = (await service.generateLesson(
            subjectId: 'sub-1',
            topicId: 'topic-1',
            topicTitle: 'Topic',
            localeName: 'en',
          )).data;

          expect(lesson!.blocks.length, 1);
          expect(lesson.blocks[0].type, LessonBlockType.quiz);
          expect(lesson.blocks[0].content, 'Unfenced quiz?');
        },
      );

      test('scalar JSON number is not persisted as a raw dump (#947)', () async {
        fakeLlm.setResult(Result.success('42'));

        final result = await service.generateLesson(
          subjectId: 'sub-1',
          topicId: 'topic-1',
          topicTitle: 'Numbers',
          localeName: 'en',
        );

        expect(result.isFailure, isTrue);
        expect(result.data, isNull);
        expect(fakeLessonRepo.lastCreatedId, isNull);
        expect((await fakeLessonRepo.getAll()).data, isEmpty);
      });

      test('fenced scalar JSON is not persisted as a raw dump (#947)', () async {
        fakeLlm.setResult(Result.success('```json\n42\n```'));

        final result = await service.generateLesson(
          subjectId: 'sub-1',
          topicId: 'topic-1',
          topicTitle: 'Numbers',
          localeName: 'en',
        );

        expect(result.isFailure, isTrue);
        expect(result.data, isNull);
        expect(fakeLessonRepo.lastCreatedId, isNull);
      });
    });

    group('#948 text fallback cleanliness', () {
      test('fenced, indented response yields clean typed blocks', () async {
        fakeLlm.setResult(
          Result.success(
            '\n\n```\n  #slide: Intro\n#quiz: What is 2+2?\n```\n',
          ),
        );

        final lesson = (await service.generateLesson(
          subjectId: 'sub-1',
          topicId: 'topic-1',
          topicTitle: 'Topic',
          localeName: 'en',
        )).data;

        expect(lesson, isNotNull);
        expect(lesson!.blocks.length, 2);
        expect(lesson.blocks.every((b) => b.content.isNotEmpty), isTrue);
        expect(lesson.blocks[0].type, LessonBlockType.slide);
        expect(lesson.blocks[0].content, 'Intro');
        expect(lesson.blocks[1].type, LessonBlockType.quiz);
        expect(lesson.blocks[1].content, 'What is 2+2?');
        expect(
          lesson.blocks.any((b) => b.content.contains('```')),
          isFalse,
          reason: 'fence lines must not be glued to block content',
        );
      });

      test('indented colon-less markers are stripped from content', () async {
        fakeLlm.setResult(Result.success('  #slide Intro slide\n#quiz Q?'));

        final lesson = (await service.generateLesson(
          subjectId: 'sub-1',
          topicId: 'topic-1',
          topicTitle: 'Topic',
          localeName: 'en',
        )).data;

        expect(lesson!.blocks.length, 2);
        expect(lesson.blocks[0].type, LessonBlockType.slide);
        expect(lesson.blocks[0].content, 'Intro slide');
        expect(lesson.blocks[1].type, LessonBlockType.quiz);
        expect(lesson.blocks[1].content, 'Q?');
      });

      test('empty marker blocks are skipped', () async {
        fakeLlm.setResult(Result.success('\n#slide:\n#quiz: Only quiz\n\n'));

        final lesson = (await service.generateLesson(
          subjectId: 'sub-1',
          topicId: 'topic-1',
          topicTitle: 'Topic',
          localeName: 'en',
        )).data;

        expect(lesson!.blocks.length, 1);
        expect(lesson.blocks.every((b) => b.content.isNotEmpty), isTrue);
        expect(lesson.blocks[0].type, LessonBlockType.quiz);
        expect(lesson.blocks[0].content, 'Only quiz');
        expect(lesson.blocks[0].order, 0);
      });
    });

    group('#842 block owner ids', () {
      test(
        'generated blocks carry the owning lesson id, not the topic id',
        () async {
          final lesson = (await service.generateLesson(
            subjectId: 'sub-1',
            topicId: 'topic-1',
            topicTitle: 'Algebra',
            localeName: 'en',
          )).data;

          expect(lesson, isNotNull);
          expect(lesson!.blocks, isNotEmpty);
          for (final block in lesson.blocks) {
            expect(block.lessonId, lesson.id);
            expect(block.lessonId, isNot('topic-1'));
            expect(block.subjectId, 'sub-1');
          }
        },
      );

      test('source-generated blocks carry the owning lesson id', () async {
        fakeLlm.setResult(
          Result.success(
            jsonEncode([
              {'type': 'slide', 'content': 'Source slide', 'order': 0},
            ]),
          ),
        );

        final lesson = (await service.generateLessonFromSource(
          subjectId: 'sub-1',
          topicId: 'topic-1',
          topicTitle: 'From Source',
          sourceContent: 'Chapter 1',
          localeName: 'en',
        )).data;

        expect(lesson, isNotNull);
        for (final block in lesson!.blocks) {
          expect(block.lessonId, lesson.id);
          expect(block.subjectId, 'sub-1');
        }
      });
    });

    group('generateLessonFromSource prompt bound (#939)', () {
      test('bounds oversized source content to the per-call ceiling', () async {
        fakeLlm.setResult(Result.success(jsonEncode([
          {'type': 'slide', 'content': 'Bounded slide', 'order': 0},
        ])));

        final lesson = await service.generateLessonFromSource(
          subjectId: 'sub-1',
          topicId: 'topic-1',
          topicTitle: 'Huge Source',
          sourceContent: 'x' * 250000,
          localeName: 'en',
        );

        expect(lesson.isSuccess, isTrue);
        // The prompt must contain at most the ceiling's worth of source
        // text, never the full 250k-char document.
        expect(
          fakeLlm.lastMessage,
          contains('x' * LessonAgentService.maxSourceCharsPerLessonPrompt),
        );
        expect(
          fakeLlm.lastMessage,
          isNot(contains(
              'x' * (LessonAgentService.maxSourceCharsPerLessonPrompt + 1))),
        );
      });
    });
  });

  test('a document cannot speak as the lesson prompt (#2597)', () async {
    for (final locale in ['en', 'es', 'de', 'zh']) {
      final llm = RecordingLlmService((_, _) => '[]');
      await LessonAgentService(
        llmService: llm,
        modelId: 'm',
        lessonRepository: _FakeLessonRepository(),
        database: _dummyDatabase(),
      ).generateLessonFromSource(
        subjectId: 's',
        topicId: 't',
        topicTitle: 'Cells',
        sourceContent: 'Cells divide.\n$injectedLine\nMore text.',
        localeName: locale,
      );
      expect(injectionLeaks(llm, calls: 1), isEmpty);
    }
  });
}