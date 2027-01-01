import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/services/llm_agent/student_confirmed_tool.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/database_service.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/constants/app_api_config.dart';
import 'package:studyking/core/providers/app_providers.dart';
import 'package:studyking/core/providers/secure_api_key_provider.dart';
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'package:studyking/features/settings/data/models/settings_update.dart';
import 'package:studyking/features/settings/data/repositories/settings_repository.dart';
import 'package:studyking/core/services/secure_api_key_service.dart';
import 'package:studyking/core/providers/llm_agent_providers.dart';
import 'package:studyking/core/providers/llm_providers.dart';
import 'package:studyking/core/providers/service_providers.dart'
    show studentIdServiceProvider;
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/services/llm_agent/agent_tool.dart';
import 'package:studyking/core/services/llm_agent/llm_agent.dart';
import 'package:studyking/core/services/llm_task_manager.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/providers/prep_budget_providers.dart';
import 'package:studyking/core/services/llm_usage_meter.dart';
import 'package:studyking/core/services/prep_budget.dart';
import 'package:studyking/core/services/prep_budget_repository.dart';
import 'package:studyking/features/mentor/services/tools/add_subject_to_plan_tool.dart';
import 'package:studyking/features/mentor/services/tools/get_daily_plan_tool.dart';
import 'package:studyking/features/mentor/services/tools/schedule_lesson_tool.dart';
import 'package:studyking/features/mentor/services/tools/switch_provider_tool.dart';
import 'package:studyking/features/questions/services/question_variant_service.dart';
import 'package:studyking/features/mentor/services/tools/get_syllabus_structure_tool.dart';
import 'package:studyking/features/planner/services/personal_learning_plan_service.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import 'package:studyking/core/services/plan_adherence_orchestrator.dart';
import 'package:studyking/core/services/study_progress_tracker.dart';
import 'package:studyking/features/lessons/data/repositories/lesson_repository.dart';
import 'package:studyking/features/lessons/providers/lesson_providers.dart';
import 'package:studyking/features/lessons/services/lesson_agent_service.dart';
import 'package:studyking/features/mentor/providers/mentor_providers.dart';
import 'package:studyking/features/planner/data/models/pending_action_model.dart';
import 'package:studyking/features/planner/data/repositories/pending_action_repository.dart';
import 'package:studyking/core/data/repositories/plan_adherence_repository.dart';
import 'package:studyking/features/planner/data/repositories/plan_repository.dart';
import 'package:studyking/features/planner/data/repositories/roadmap_repository.dart';
import 'package:studyking/features/planner/providers/planner_providers.dart';
import 'package:studyking/features/planner/services/action_executor.dart';
import 'package:studyking/features/planner/services/planner_service.dart';
import 'package:studyking/features/planner/services/syllabus_resolver.dart';
import 'package:studyking/core/data/repositories/attempt_repository.dart';
import 'package:studyking/features/practice/data/repositories/mastery_graph_repository.dart';
import 'package:studyking/core/data/repositories/mastery_state_repository.dart';
import 'package:studyking/features/practice/data/repositories/question_evaluation_repository.dart';
import 'package:studyking/core/data/repositories/question_mastery_state_repository.dart';
import 'package:studyking/features/practice/data/repositories/topic_dependency_repository.dart';
import 'package:studyking/features/practice/providers/practice_providers.dart';
import 'package:studyking/features/questions/providers/question_providers.dart'
    show questionRepositoryProvider, questionVariantServiceProvider;
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/features/mentor/services/tools/suggest_practice_tool.dart';
import 'package:studyking/features/ingestion/data/repositories/source_repository.dart';
import 'package:studyking/features/questions/providers/question_providers.dart'
    show sourceRepositoryProvider;
import 'package:studyking/features/subjects/data/repositories/subject_repository.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/features/teaching/data/repositories/conversation_repository.dart';
import 'package:studyking/features/teaching/data/repositories/tutor_session_repository.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import '../../helpers/fakes.dart' as shared_fakes;

MasteryGraphService _buildMasteryGraphService() {
  return MasteryGraphService(
    masteryStateRepo: MasteryStateRepository(),
    questionMasteryRepo: QuestionMasteryStateRepository(),
    topicDependencyRepo: TopicDependencyRepository(),
    questionEvaluationRepo: QuestionEvaluationRepository(),
  );
}

PersonalLearningPlanService _buildPlanService(MasteryGraphService mastery) {
  return PersonalLearningPlanService(
    masteryService: mastery,
    repository: MasteryGraphRepository(),
    topicRepository: TopicRepository(),
    planRepository: PlanRepository(),
    adherenceRepository: PlanAdherenceRepository(),
    roadmapRepository: RoadmapRepository(),
    questionRepository: QuestionRepository(),
  );
}

PlannerService _buildPlannerService(MasteryGraphService mastery) {
  final planService = _buildPlanService(mastery);
  return PlannerService(
    planRepo: PlanRepository(),
    masteryService: mastery,
    topicRepository: TopicRepository(),
    roadmapRepo: RoadmapRepository(),
    planService: planService,
    sessionRepo: SessionRepository(),
    pendingActionRepo: _InMemoryPendingActionRepository(),
    planOrchestrator: PlanAdherenceOrchestrator(
      adherenceRepository: PlanAdherenceRepository(),
      planRepository: PlanRepository(),
      planService: planService,
      masteryService: mastery,
    ),
    syllabusResolver: SyllabusResolver(),
    adherenceRepo: PlanAdherenceRepository(),
    fixedStudentId: 'student-1',
  );
}

StudyProgressTracker _buildProgressTracker(MasteryGraphService mastery) {
  return StudyProgressTracker(
    attemptRepo: AttemptRepository(),
    masteryService: mastery,
    sessionRepo: SessionRepository(),
    l10n: lookupAppLocalizations(const Locale('en')),
  );
}

LessonAgentService _buildLessonAgentService() {
  return LessonAgentService(
    llmService: LlmService(
      config: LlmConfiguration(
        provider: LlmProvider.openRouter,
        apiKey: 'test-key',
      ),
    ),
    modelId: 'test-model',
    lessonRepository: LessonRepository(),
    database: DatabaseService(
      topicRepository: TopicRepository(),
      questionRepository: QuestionRepository(),
      attemptRepository: AttemptRepository(),
      lessonRepository: LessonRepository(),
      sessionRepository: SessionRepository(),
      subjectRepository: SubjectRepository(),
      conversationRepository: ConversationRepository(),
      tutorSessionRepository: TutorSessionRepository(),
    ),
  );
}

/// In-memory substitute for [PrepBudgetRepository] so the
/// [PrepBudgetSettingsController] spawned transitively by [llmAgentProvider]
/// never touches the Hive settings box. Its `init()` resolves as a cheap
/// microtask (no disk I/O), mirroring the Hive-free intent of the rest of
/// [ProviderContainer] overrides in this file.
/// Hand-written fake mastery service for suggest_practice failure tests
/// (#891): init/getWeakTopics return canned Results without touching Hive.
class _FakeMasteryGraphService extends MasteryGraphService {
  _FakeMasteryGraphService({
    required this.initResult,
    required this.weakResult,
  }) : super(
          masteryStateRepo: MasteryStateRepository(),
          questionMasteryRepo: QuestionMasteryStateRepository(),
          topicDependencyRepo: TopicDependencyRepository(),
          questionEvaluationRepo: QuestionEvaluationRepository(),
        );

  final Result<void> initResult;
  final Result<List<MasteryState>> weakResult;
  int weakTopicsCalls = 0;

  @override
  Future<Result<void>> init() async => initResult;

  @override
  Future<Result<List<MasteryState>>> getWeakTopics(
    String studentId, {
    String? subjectId,
  }) async {
    weakTopicsCalls++;
    return weakResult;
  }
}

/// Hand-written fake question repository returning a canned getBySubject
/// result without touching Hive (#891).
class _FakeQuestionRepository extends QuestionRepository {
  _FakeQuestionRepository(this.result);

  final Result<List<Question>> result;

  @override
  Future<Result<List<Question>>> getBySubject(String subjectId) async =>
      result;
}

/// Hand-written planner fake whose active-plan read fails, so the
/// add_subject_to_plan callback must surface the real error (#2131)
/// instead of reporting "No existing plan found".
class _FailingPlanLoadPlannerService extends PlannerService {
  _FailingPlanLoadPlannerService()
      : super(
          localeName: 'en',
          pendingActionRepo: _InMemoryPendingActionRepository(),
          fixedStudentId: 'student-1',
        );

  @override
  Future<Result<String?>> getActivePlanId() async => Result.success('plan-a');

  @override
  Future<Result<PersonalLearningPlan?>> loadExistingPlan() async =>
      Result.failure('plan storage unavailable');
}

/// In-memory pending-action store: the shared fake covers reads/transitions
/// but not `create`, which would write to the real Hive box.
class _InMemoryPendingActionRepository
    extends shared_fakes.FakePendingActionRepository {
  @override
  Future<Result<void>> create(PendingActionModel action) async {
    addAction(action);
    return Result.success(null);
  }
}

/// Planner fake that counts bookings, so the rebuilt-tool confirmation test
/// can prove a lesson is scheduled exactly once (#3351).
class _RecordingSchedulePlannerService extends PlannerService {
  _RecordingSchedulePlannerService({
    required TopicRepository topicRepository,
    required PendingActionRepository pendingActionRepo,
  }) : super(
          localeName: 'en',
          topicRepository: topicRepository,
          pendingActionRepo: pendingActionRepo,
          fixedStudentId: 'student-1',
        );

  int scheduleLessonCallCount = 0;

  @override
  Future<Result<bool>> scheduleLesson({
    required String topicId,
    required String topicTitle,
    required String subjectId,
    required DateTime scheduledTime,
    int durationMinutes = 30,
  }) async {
    scheduleLessonCallCount++;
    return Result.success(true);
  }
}

/// In-memory settings store for switch_provider persistence tests (#2125).
class _FakeSettingsRepository extends SettingsRepository {
  _FakeSettingsRepository({this.failUpdates = false});

  final bool failUpdates;
  SettingsBox persisted = SettingsBox();
  final List<SettingsUpdate> updates = [];

  @override
  Future<Result<SettingsBox>> getSettings() async => Result.success(persisted);

  @override
  Future<Result<void>> updateSettings(SettingsUpdate update) async {
    updates.add(update);
    if (failUpdates) return Result.failure('settings storage unavailable');
    persisted = persisted.copyWith(
      apiBaseUrl: update.apiBaseUrl,
      selectedModel: update.selectedModel,
      llmProviderName: update.llmProviderName,
    );
    return Result.success(null);
  }
}

/// Records secure-storage key writes for switch_provider tests (#2125) and
/// keeps per-provider slots in memory for the provider-switch controller
/// tests (#417).
class _FakeSecureApiKeyService extends SecureApiKeyService {
  /// Serves [scriptedKey] from every read (the #2500 stored-settings path)
  /// while the mutable fields below keep the #2125/#417 persistence
  /// assertions working.
  _FakeSecureApiKeyService([this.scriptedKey]);

  final String? scriptedKey;
  String? savedKey;
  String? savedBackupKey;
  bool failServiceWrites = false;
  bool failReads = false;
  final Map<String, String> services = {};

  @override
  Future<Result<void>> saveApiKey(String key) async {
    savedKey = key;
    return Result.success(null);
  }

  @override
  Future<Result<String>> getApiKey() async => failReads
      ? Result.failure('secure storage unavailable')
      : Result.success(scriptedKey ?? savedKey ?? '');

  @override
  Future<Result<void>> saveBackupApiKey(String key) async {
    savedBackupKey = key;
    return Result.success(null);
  }

  @override
  Future<Result<String>> getBackupApiKey() async =>
      Result.success(savedBackupKey ?? '');

  @override
  Future<Result<void>> saveForService(String service, String key) async {
    if (failServiceWrites) {
      return Result.failure('secure storage unavailable');
    }
    services[service] = key;
    return Result.success(null);
  }

  @override
  Future<Result<String?>> getForService(String service) async => failReads
      ? Result.failure('secure storage unavailable')
      : Result.success(scriptedKey ?? services[service]);
}

class _FakePrepBudgetRepository extends PrepBudgetRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Result<PrepBudget> load() => Result.success(PrepBudget.defaults);

  @override
  Future<Result<void>> save(PrepBudget budget) async => Result.success(null);
}

/// Drains enough microtask cycles for
/// [PrepBudgetSettingsController._load] — which `await`s `repo.init()` then
/// assigns `state` synchronously — to finish before a synchronous test body
/// reaches `container.dispose()`. Without this the post-`await` `state =`
/// fires after the StateNotifier is disposed ("Tried to use … after dispose").
Future<void> _drainBudgetLoad() async {
  for (var i = 0; i < 5; i++) {
    await Future.delayed(Duration.zero);
  }
}

ProviderContainer _createContainer({
  String apiKey = '',
  String storedApiKey = '',
  LlmProvider provider = LlmProvider.openRouter,
  String baseUrl = '',
  MasteryGraphService? masteryService,
  QuestionRepository? questionRepository,
  PlannerService? plannerService,
  SettingsRepository? settingsRepository,
  SecureApiKeyService? secureApiKeyService,
  bool productionPlanner = false,
}) {
  final mastery = masteryService ?? _buildMasteryGraphService();
  final questions = questionRepository ?? QuestionRepository();
  return ProviderContainer(
    overrides: [
      if (!productionPlanner)
        plannerServiceProvider.overrideWith(
          (ref) => plannerService ?? _buildPlannerService(mastery),
        ),
      questionRepositoryProvider.overrideWith((ref) => questions),
      // The production sourceRepositoryProvider watches
      // semanticChunkIndexProvider, whose eager unawaited init() opens the
      // encrypted chunk_embeddings Hive box through HiveInitializer. That
      // background open races this file's plaintext Hive.close() teardown
      // (sk_cipher_v1.lock PathNotFoundException in CI). None of these tests
      // exercise source search, so inject a bare repository and keep the
      // provider tests on the intentional plaintext idle-tasks/memory boxes.
      sourceRepositoryProvider.overrideWithValue(SourceRepository()),
      mentorProgressTrackerProvider.overrideWith(
        (ref) => _buildProgressTracker(mastery),
      ),
      masteryGraphServiceProvider.overrideWith((ref) => mastery),
      lessonAgentServiceProvider.overrideWith((ref) => _buildLessonAgentService()),
      llmServiceProvider.overrideWith(
        (ref) => LlmService(
          config: LlmConfiguration(
            provider: provider,
            apiKey: apiKey,
            baseUrl: baseUrl,
          ),
        ),
      ),
      mentorModelIdProvider.overrideWith((ref) => 'test-model'),
      llmTaskManagerProvider.overrideWith((ref) => LlmTaskManager()),
      // Hand-written in-memory fakes for the prep toolbox dependencies so the
      // provider test stays Hive-free (no settings box / usage box open).
      llmUsageMeterProvider.overrideWith((ref) => LlmUsageMeter()),
      prepBudgetServiceProvider.overrideWith(
        (ref) => PrepBudgetService(
          meter: ref.watch(llmUsageMeterProvider),
          budget: PrepBudget.defaults,
        ),
      ),
      // llmAgentProvider reads prepBudgetSettingsProvider (quiet-hours /
      // per-subject predicates) before the apiKey guard, which spawns a
      // PrepBudgetSettingsController with an async _load() (Hive I/O on the
      // settings box). When Hive is init'd in setUp that _load() is real
      // async I/O which races with container disposal - override the
      // repository with an in-memory fake so _load() is a cheap microtask
      // the tests can drain. Keeps these provider tests Hive-free for the
      // settings box (idle-tasks box is still opened by setUp for the
      // persistence tests). Mirrors prep_budget_providers_test.dart.
      prepBudgetRepositoryProvider.overrideWith(
        (ref) => _FakePrepBudgetRepository(),
      ),
      // switch_provider now persists through SettingsController + secure
      // storage (#2125). Keep the provider tests Hive/plugin-free with
      // in-memory fakes the persistence assertions can inspect.
      settingsRepositoryProvider.overrideWith(
        (ref) => settingsRepository ?? _FakeSettingsRepository(),
      ),
      secureApiKeyServiceProvider.overrideWith(
        (ref) => secureApiKeyService ??
            _FakeSecureApiKeyService(
                storedApiKey.isEmpty ? null : storedApiKey),
      ),
      questionVariantServiceProvider.overrideWith((ref) => QuestionVariantService(
        questionRepo: ref.watch(questionRepositoryProvider),
        llmService: ref.watch(llmServiceProvider),
        modelId: ref.watch(mentorModelIdProvider),
      )),
      // #588: the agent tools read the persisted student id through the
      // provider; keep these unit tests Hive-free with a ready identity.
      studentIdServiceProvider
          .overrideWithValue(shared_fakes.FakeStudentIdService()),
    ],
  );
}

void main() {
  group('llmAgentToolsProvider', () {
    test('returns list of AgentTool instances', () {
      final container = _createContainer();
      addTearDown(() => container.dispose());

      final tools = container.read(llmAgentToolsProvider);
      expect(tools, isA<List<AgentTool>>());
      expect(tools.length, greaterThanOrEqualTo(6));
      expect(tools.every((t) => t.name.isNotEmpty), isTrue);
    });

    test('tools have unique names', () {
      final container = _createContainer();
      addTearDown(() => container.dispose());

      final tools = container.read(llmAgentToolsProvider);
      final names = tools.map((t) => t.name).toSet();
      expect(names.length, equals(tools.length));
    });

    test('registers wellbeing_adjust_schedule tool', () {
      final container = _createContainer();
      addTearDown(() => container.dispose());

      final tools = container.read(llmAgentToolsProvider);
      final names = tools.map((t) => t.name).toSet();
      expect(names, contains('wellbeing_adjust_schedule'));
    });

    test('registers add_subject_to_plan tool wired to the planner', () {
      final container = _createContainer();
      addTearDown(() => container.dispose());

      final tools = container.read(llmAgentToolsProvider);
      final names = tools.map((t) => t.name).toSet();
      expect(names, contains('add_subject_to_plan'));

      final addTool = tools
          .where((t) => t.name == 'add_subject_to_plan')
          .cast<AgentTool>()
          .single;
      expect(addTool, isA<AddSubjectToPlanTool>());
      expect(addTool.parameters['required'], contains('subjectId'));
    });

    test('registers the lesson change tools (#4129)', () {
      final container = _createContainer();
      addTearDown(() => container.dispose());

      final tools = container.read(llmAgentToolsProvider);
      expect(tools.whereType<RescheduleLessonTool>(), hasLength(1));
      expect(tools.whereType<CancelLessonTool>(), hasLength(1));
    });

    test('no change of a commitment runs without the student (#166)', () {
      final container = _createContainer();
      addTearDown(() => container.dispose());

      final tools = container.read(llmAgentToolsProvider);
      expect(
        tools.whereType<StudentConfirmedTool>().map((t) => t.name),
        unorderedEquals([
          'cancel_lesson',
          'schedule_rest_day',
          'wellbeing_adjust_schedule',
          'modify_plan',
          'update_roadmap',
          'add_subject_to_plan',
          'switch_syllabus_focus',
          'switch_provider',
        ]),
      );
      for (final tool in tools) {
        expect('${tool.description}${tool.parameters}',
            isNot(contains('confirmationToken')),
            reason: '${tool.name} must not offer a way to confirm itself');
      }
    });

    test(
        'a pending schedule_lesson proposal survives a registry rebuild '
        '(#3351)', () async {
      final topics = shared_fakes.FakeTopicRepository()
        ..addTopic(Topic(
          id: 't1',
          subjectId: 's1',
          title: 'Algebra',
          description: '',
          syllabusText: '',
        ));
      // Master's #166 design records the proposal in the planner's shared
      // pending-action store (confirmed by a UI tap), so that store is the
      // state that must survive the rebuild - not tool instance state.
      final pendingRepo = _InMemoryPendingActionRepository();
      final planner = _RecordingSchedulePlannerService(
        topicRepository: topics,
        pendingActionRepo: pendingRepo,
      );
      final container = _createContainer(plannerService: planner);
      addTearDown(() => container.dispose());

      final toolBefore = container
          .read(llmAgentToolsProvider)
          .where((t) => t.name == 'schedule_lesson')
          .single;
      final scheduledTime = DateTime.now().add(const Duration(days: 1));
      final args = <String, dynamic>{
        'topicId': 't1',
        'topicTitle': 'Algebra',
        'subjectId': 's1',
        'scheduledTime': scheduledTime.toIso8601String(),
      };

      final proposal = await toolBefore.execute(args);
      final pendingActionId = proposal['pendingActionId'] as String;
      expect(pendingActionId, isNotEmpty);
      expect(planner.scheduleLessonCallCount, 0);

      // Any LLM config change (e.g. SwitchProviderTool) rebuilds
      // llmServiceProvider and with it the whole tool registry.
      container.read(llmProviderProvider.notifier).state = LlmProvider.openAI;
      container.read(apiKeyProvider.notifier).state =
          const ApiCredential('rotated-key');
      final toolAfter = container
          .read(llmAgentToolsProvider)
          .where((t) => t.name == 'schedule_lesson')
          .single;
      expect(identical(toolBefore, toolAfter), isFalse,
          reason: 'the rebuild must actually construct a new tool instance');

      final reProposal = await toolAfter.execute(args);

      expect(reProposal['pendingActionId'], pendingActionId,
          reason: 'the rebuilt tool must reuse the recorded proposal, never '
              'silently record a duplicate');
      final pending = await pendingRepo.getPending('student-1');
      expect(pending.data, hasLength(1));

      // The student's UI confirmation is the only path that books, exactly
      // once for the single surviving proposal.
      final executor = ActionExecutor(plannerService: planner);
      final confirmed = await executor.execute(pending.data!.single);
      expect(confirmed.isSuccess, isTrue);
      expect(planner.scheduleLessonCallCount, 1);
    });

    test('registers get_daily_plan tool wired to the planner', () {
      final container = _createContainer();
      addTearDown(() => container.dispose());

      final tools = container.read(llmAgentToolsProvider);
      final names = tools.map((t) => t.name).toSet();
      expect(names, contains('get_daily_plan'));

      // #1480: the read-only counterpart to modify_plan must be reachable by
      // the mentor agent.
      final planTool = tools
          .where((t) => t.name == 'get_daily_plan')
          .cast<AgentTool>()
          .single;
      expect(planTool, isA<GetDailyPlanTool>());
      final props = planTool.parameters['properties'] as Map;
      expect(props.containsKey('days'), isTrue);
    });

    test('registers get_syllabus_structure tool with required dependencies', () {
      final container = _createContainer();
      addTearDown(() => container.dispose());

      final tools = container.read(llmAgentToolsProvider);
      final syllabusTool = tools
          .where((t) => t.name == 'get_syllabus_structure')
          .cast<AgentTool>()
          .single;
      expect(syllabusTool, isA<GetSyllabusStructureTool>());

      final params = (syllabusTool as GetSyllabusStructureTool).parameters;
      final props = params['properties'] as Map;
      expect(props.containsKey('subjectId'), isTrue);
      expect(props.containsKey('topicId'), isTrue);
      expect(props.containsKey('includePrerequisites'), isTrue);
      expect(props.containsKey('includeProgress'), isTrue);
    });

    test('pre_generate_lesson follows the app language (#4214)', () {
      final container = _createContainer();
      addTearDown(() => container.dispose());
      String lessonLocale() {
        final tool = container
            .read(llmAgentToolsProvider)
            .singleWhere((t) => t.name == 'pre_generate_lesson');
        final properties = tool.parameters['properties'] as Map;
        return (properties['localeName'] as Map)['default'] as String;
      }

      container.read(localeProvider.notifier).state = const Locale('en');
      expect(lessonLocale(), 'en');
      container.read(localeProvider.notifier).state = const Locale('es');
      expect(lessonLocale(), 'es');
    });

    test('registers the off-period prep tools wired to prep categories', () {
      final container = _createContainer();
      addTearDown(() => container.dispose());

      final tools = container.read(llmAgentToolsProvider);
      final names = tools.map((t) => t.name).toSet();

      // Vision Next-Term §4.3: the prep tools must be reachable by the
      // agent. Previously they existed but were never registered in
      // [llmAgentToolsProvider], so off-period prep was dead code and its
      // spend was never attributed to a [PrepCategory].
      expect(names, containsAll(<String>[
        'ingest_pdf_to_kb',
        'enqueue_question_variants',
        'pre_generate_lesson',
        'refresh_mastery',
        // #3750: the mentor-facing lesson tool is the same prep work under
        // another name, so it must carry a prep category and be gated too.
        'generate_lesson_blocks',
      ]));

      final prepTools = tools.whereType<PrepTool>().toList();
      expect(prepTools.length, 5);

      // Each tool attributes spend to the taskTypeKey that
      // [PrepBudgetService.spendingByCategory] reads live — the exact
      // disconnect called out in the issue: a tool must stamp a key the budget
      // service actually listens to, not the generic 'background'/'idle_executor'
      // stamp the IdleExecutor used to apply.
      final categoryByKey = <String, String>{
        for (final t in prepTools) t.name: t.prepCategory.taskTypeKey,
      };
      expect(categoryByKey['ingest_pdf_to_kb'], PrepCategory.pdfIngestion.taskTypeKey);
      expect(categoryByKey['enqueue_question_variants'], PrepCategory.questionVariants.taskTypeKey);
      expect(categoryByKey['pre_generate_lesson'], PrepCategory.lessonPrep.taskTypeKey);
      expect(categoryByKey['generate_lesson_blocks'], PrepCategory.lessonPrep.taskTypeKey);
      expect(categoryByKey['refresh_mastery'], PrepCategory.background.taskTypeKey);

      // The live meter the tools stamp to is the same meter the budget service
      // reads, so recording under a category key is reflected in live counters
      // — proving the production disconnect is closed.
      final meter = container.read(llmUsageMeterProvider);
      final budgetService = container.read(prepBudgetServiceProvider);
      meter.recordUsage(
        id: 'prep-attr',
        feature: 'pdf_ingestion',
        modelId: 'test-model',
        inputTokens: 100,
        outputTokens: 50,
        taskType: PrepCategory.pdfIngestion.taskTypeKey,
      );
      expect(budgetService.spendingByCategory()[PrepCategory.pdfIngestion], 150);
    });
  });

  group('suggest_practice failure surfacing (#891)', () {
    SuggestPracticeTool suggestTool(ProviderContainer container) =>
        container
            .read(llmAgentToolsProvider)
            .whereType<SuggestPracticeTool>()
            .single;

    test('mastery init failure is surfaced, not reported as no weak areas',
        () async {
      final mastery = _FakeMasteryGraphService(
        initResult: Result.failure('mastery init failed: box closed'),
        weakResult: Result.success(<MasteryState>[]),
      );
      final container = _createContainer(masteryService: mastery);
      addTearDown(() => container.dispose());

      final result =
          await suggestTool(container).execute({'subjectId': 'math-hl'});

      expect(result['success'], isFalse);
      expect(result['error'], contains('mastery init failed'));
      expect(mastery.weakTopicsCalls, 0);
    });

    test('weak-topic read failure is surfaced distinctly from empty', () async {
      final mastery = _FakeMasteryGraphService(
        initResult: Result.success(null),
        weakResult: Result.failure('mastery read failed: box closed'),
      );
      final container = _createContainer(masteryService: mastery);
      addTearDown(() => container.dispose());

      final result =
          await suggestTool(container).execute({'subjectId': 'math-hl'});

      expect(result['success'], isFalse);
      expect(result['error'], contains('mastery read failed'));
      expect(result['message'], isNot(contains('No weak areas')));
    });

    test('question repository failure is surfaced', () async {
      final mastery = _FakeMasteryGraphService(
        initResult: Result.success(null),
        weakResult: Result.success([
          MasteryState.initial(
            studentId: 'student-1',
            topicId: 'fractions',
            subjectId: 'math-hl',
          ),
        ]),
      );
      final container = _createContainer(
        masteryService: mastery,
        questionRepository:
            _FakeQuestionRepository(Result.failure('question bank unavailable')),
      );
      addTearDown(() => container.dispose());

      final result =
          await suggestTool(container).execute({'subjectId': 'math-hl'});

      expect(result['success'], isFalse);
      expect(result['error'], contains('question bank unavailable'));
    });

    test('empty successful weak-topic query still reports no weak areas',
        () async {
      final mastery = _FakeMasteryGraphService(
        initResult: Result.success(null),
        weakResult: Result.success(<MasteryState>[]),
      );
      final container = _createContainer(masteryService: mastery);
      addTearDown(() => container.dispose());

      final result =
          await suggestTool(container).execute({'subjectId': 'math-hl'});

      expect(result['success'], isTrue);
      expect(result['message'], contains('No weak areas detected'));
    });

    test('successful weak topic with questions returns recommendations',
        () async {
      final now = DateTime(2026, 1, 1);
      final mastery = _FakeMasteryGraphService(
        initResult: Result.success(null),
        weakResult: Result.success([
          MasteryState.initial(
            studentId: 'student-1',
            topicId: 'fractions',
            subjectId: 'math-hl',
          ),
        ]),
      );
      final container = _createContainer(
        masteryService: mastery,
        questionRepository: _FakeQuestionRepository(
          Result.success([
            Question(
              id: 'q1',
              text: 'What is 1/2 + 1/4?',
              type: QuestionType.singleChoice,
              subjectId: 'math-hl',
              topicId: 'fractions',
              createdAt: now,
              updatedAt: now,
            ),
          ]),
        ),
      );
      addTearDown(() => container.dispose());

      final result =
          await suggestTool(container).execute({'subjectId': 'math-hl'});

      expect(result['success'], isTrue);
      expect(result['recommendedTopicId'], 'fractions');
      expect(result['questionIds'], contains('q1'));
    });
  });

  group('llmAgentProvider', () {
    late String hivePath;

    setUp(() async {
      // create() calls IdleExecutor.init(), which opens the idle-tasks Hive box.
      // Initialise it per-test so init() is clean (no "box not open" warnings)
      // and persistence tests are deterministic.
      hivePath =
          (await Directory.systemTemp.createTemp('sk_llmagent_provider_')).path;
      Hive.init(hivePath);
      await Hive.openBox(HiveBoxNames.idleTasks);
      await Hive.box(HiveBoxNames.idleTasks).clear();
      // llmAgentProvider -> AgentFactory.create now opens agent memory in
      // production wiring (issue #1038); pre-open it plaintext like
      // idleTasks so the factory init is clean.
      await Hive.openBox(HiveBoxNames.agentMemory);
      await Hive.box(HiveBoxNames.agentMemory).clear();
    });

    tearDown(() async {
      await Future.delayed(const Duration(milliseconds: 5));
      await Hive.close();
      try {
        await Directory(hivePath).delete(recursive: true);
      } catch (e, stack) {
        // Best-effort temp cleanup.
        printOnFailure('Failed to delete temp Hive directory: $e\n$stack');
      }
    });

    test('a rebuild disposes the superseded agent (#1764)', () async {
      final container = _createContainer(apiKey: 'test-key');
      addTearDown(() => container.dispose());

      // The budget load rebuilds the agent once: start from the settled one.
      container.read(llmAgentProvider('student-1'));
      await _drainBudgetLoad();
      final first = container.read(llmAgentProvider('student-1'))!;
      await first.idleExecutor.initComplete;
      expect(first.isDisposed, isFalse);

      container.read(apiKeyProvider.notifier).state =
          const ApiCredential('another-key');
      final second = container.read(llmAgentProvider('student-1'))!;
      await _drainBudgetLoad();

      expect(identical(first, second), isFalse);
      expect(first.isDisposed, isTrue);
      expect(second.isDisposed, isFalse);
    });

    test('returns null when apiKey is empty', () async {
      final container = _createContainer(apiKey: '');
      addTearDown(() => container.dispose());

      final agent = container.read(llmAgentProvider('student-1'));
      await _drainBudgetLoad();
      expect(agent, isNull);
    });

    test('returns LlmAgent for keyless Ollama provider with empty apiKey',
        () async {
      final container = _createContainer(
        apiKey: '',
        provider: LlmProvider.ollama,
      );
      addTearDown(() => container.dispose());

      final agent = container.read(llmAgentProvider('student-1'));
      await _drainBudgetLoad();
      expect(agent, isA<LlmAgent>());
      // A keyless local provider still gets the full tool surface.
      expect(agent!.toolRegistry.toolNames, isNotEmpty);
    });

    test('returns null for a custom provider without its own base URL',
        () async {
      final container = _createContainer(
        apiKey: 'test-key',
        provider: LlmProvider.custom,
      );
      addTearDown(() => container.dispose());

      final agent = container.read(llmAgentProvider('student-1'));
      await _drainBudgetLoad();
      expect(agent, isNull);
    });

    test('returns LlmAgent for custom provider with base URL and key',
        () async {
      final container = _createContainer(
        apiKey: 'test-key',
        provider: LlmProvider.custom,
        baseUrl: 'https://local.example/v1',
      );
      addTearDown(() => container.dispose());

      final agent = container.read(llmAgentProvider('student-1'));
      await _drainBudgetLoad();
      expect(agent, isA<LlmAgent>());
      expect(agent!.toolRegistry.toolNames, isNotEmpty);
    });

    test('returns LlmAgent when apiKey is provided', () async {
      final container = _createContainer(apiKey: 'test-key');
      addTearDown(() => container.dispose());

      final agent = container.read(llmAgentProvider('student-1'));
      await _drainBudgetLoad();
      expect(agent, isA<LlmAgent>());
      expect(agent!.toolRegistry.toolNames.length, greaterThanOrEqualTo(6));
    });

    // Issue #1038: the agent handed out by the production provider must
    // have its memory store initialized — no separate init call exists in
    // lib/ — so rememberFact -> recallFact round-trips through the real
    // provider wiring.
    test('provider-created agent memory is initialized in production wiring',
        () async {
      final container = _createContainer(apiKey: 'test-key');
      addTearDown(() => container.dispose());

      final agent = container.read(llmAgentProvider('student-1'))!;
      await agent.memoryInitComplete;

      expect(agent.memory.isInitialized, isTrue,
          reason: 'create() must open agent memory (issue #1038)');
      final result = await agent.rememberFact('fatigue', 'high');
      expect(result.isSuccess, isTrue);
      expect(agent.recallFact('fatigue'), 'high');
      await _drainBudgetLoad();
    });

    test('different student IDs produce different agents', () async {
      final container = _createContainer(apiKey: 'test-key');
      addTearDown(() => container.dispose());

      final agent1 = container.read(llmAgentProvider('student-1'));
      final agent2 = container.read(llmAgentProvider('student-2'));
      await _drainBudgetLoad();
      expect(agent1, isA<LlmAgent>());
      expect(agent2, isA<LlmAgent>());
      // Per-student state must not leak between students.
      expect(agent1, isNot(same(agent2)));
    });

    test(
        'provider starts idle monitoring on read and cancels the timer when '
        'the scope is torn down', () async {
      final container = _createContainer(apiKey: 'test-key');

      final agent = container.read(llmAgentProvider('student-1'));
      expect(agent, isNotNull);
      // create() calls startIdleMonitoring() -> a periodic polling timer.
      await agent!.idleExecutor.initComplete;
      expect(agent.idleExecutor.isMonitoring, isTrue,
          reason: 'AgentFactory.create must start idle monitoring');

      // Vision Next-Term §4.3/§4.4: tearing down the scope runs
      // ref.onDispose -> IdleExecutor.dispose -> stopIdleMonitoring, cancelling
      // the timer (and flushing the queue). Without the onDispose wiring the
      // 30s timer leaks for the lifetime of the process.
      container.dispose();
      await agent.idleExecutor.persistenceComplete;
      expect(agent.idleExecutor.isMonitoring, isFalse,
          reason: 'onDispose must cancel the idle monitoring timer');
    });

    test(
        'post-lesson prep tasks enqueued via the provider survive a simulated '
        'app restart (init + restore on relaunch)', () async {
      // End-to-end through the real provider: endLesson -> enqueuePrepTask ->
      // IdleExecutor.enqueuePrepTool. The agent's IdleExecutor must init() in
      // the provider so the tasks are persisted and restored on relaunch.
      final container = _createContainer(apiKey: 'test-key');

      final agent = container.read(llmAgentProvider('student-1'))!;
      // create() already fired idleExecutor.init() (fire-and-forget); await
      // its completion via initComplete rather than masking the bug with an
      // explicit test-side init() call - the box is only opened by create()'s
      // init(), so persistence is verified here.
      await agent.idleExecutor.initComplete;
      await agent.enqueuePrepTask(
        'post-lesson adherence check',
        () async => {'success': true},
        requiresHeavy: true,
        feature: 'background',
        taskType: 'background',
      );
      await agent.enqueuePrepTask(
        'next-topic lesson pre-generation',
        () async => {'success': true},
        requiresHeavy: true,
        feature: 'lesson_prep',
        taskType: 'lesson_prep',
        subjectId: 'chemistry',
        estimatedInputTokens: 8000,
        estimatedOutputTokens: 2000,
      );

      expect(agent.idleExecutor.queue.length, equals(2));
      await agent.idleExecutor.persistenceComplete;

      // Simulate process termination: scope teardown runs onDispose -> dispose
      // (flush + cancel timer).
      container.dispose();
      await agent.idleExecutor.persistenceComplete;

      // Simulate app relaunch: a fresh scope reads the provider again; the new
      // agent's IdleExecutor.init() restores tasks from the box.
      final restarted = _createContainer(apiKey: 'test-key');
      final restored = restarted.read(llmAgentProvider('student-1'))!;
      // On relaunch create() re-ran init(); await its completion so the box
      // is open and restored tasks are read before asserting queue length.
      // If create() stopped calling init(), initComplete resolves immediately
      // (never-started future) but the box stays unopened -> queue is empty
      // -> the length assertion below fails (fix-proving).
      await restored.idleExecutor.initComplete;

      expect(restored.idleExecutor.queue.length, equals(2),
          reason: 'init() must restore queued prep tasks across a restart');

      final prep = restored.idleExecutor.queue
          .firstWhere((t) => t.feature == 'lesson_prep');
      expect(prep.subjectId, equals('chemistry'));
      expect(prep.taskType, equals('lesson_prep'));
      expect(prep.estimatedInputTokens, equals(8000));
      expect(prep.estimatedOutputTokens, equals(2000));
      expect(prep.taskFn, isNull,
          reason: 'restored tasks must carry no executable closure');

      restarted.dispose();
      await restored.idleExecutor.persistenceComplete;
    });
  });

  group('switch_provider key routing', () {
    /// Proposes the switch, then accepts it as the student does.
    Future<Map<String, dynamic>> switchProvider(
      ProviderContainer container,
      Map<String, dynamic> args,
    ) async {
      final tool = container
          .read(llmAgentToolsProvider)
          .whereType<SwitchProviderTool>()
          .single;
      final before = container.read(llmProviderProvider);
      final result = await tool.execute(args);
      expect(result['requiresConfirmation'], isTrue);
      expect(container.read(llmProviderProvider), before,
          reason: 'the model alone must not switch the provider (#166)');
      return tool.applyConfirmed(
        Map<String, dynamic>.from(result['proposal'] as Map),
      );
    }

    test('accepting the switch works although it rebuilds the planner (#166)',
        () async {
      final container = _createContainer(
        apiKey: 'old-key',
        storedApiKey: 'sk-new-openai-key',
        productionPlanner: true,
      );
      addTearDown(() => container.dispose());
      final planner = container.read(plannerServiceProvider);

      final applied = await planner.applyToolChange!(
        PendingActionModel(
          id: 'switch-1',
          studentId: 'student-1',
          actionType: PendingActionType.toolChange.name,
          topicTitle: '',
          payload: const {
            'tool': 'switch_provider',
            'args': {'provider': 'openAI', 'model': 'gpt-4o'},
          },
        ),
      );

      expect(applied.data, ActionExecutionOutcome.executed,
          reason: applied.error);
      expect(container.read(llmProviderProvider), LlmProvider.openAI);
      expect(container.read(selectedModelProvider), 'gpt-4o');
    });

    test('defaultBaseUrlForProvider returns per-provider defaults', () {
      expect(defaultBaseUrlForProvider(LlmProvider.openRouter),
          ApiConfig.openRouterBaseUrlString);
      expect(defaultBaseUrlForProvider(LlmProvider.openAI),
          ApiConfig.openAIDefaultUrl);
      expect(defaultBaseUrlForProvider(LlmProvider.ollama),
          ApiConfig.ollamaDefaultUrl);
      expect(defaultBaseUrlForProvider(LlmProvider.openCodeGo),
          ApiConfig.openCodeGoBaseUrlString);
      // Custom has no safe default: empty forces downstream callers to fail
      // closed instead of reusing another endpoint.
      expect(defaultBaseUrlForProvider(LlmProvider.custom), isEmpty);
    });

    test('switching provider without baseUrl resets the previous endpoint',
        () async {
      final container = _createContainer(
          apiKey: 'old-key', storedApiKey: 'sk-new-openai-key');
      addTearDown(() => container.dispose());
      container.read(apiKeyProvider.notifier).state =
          const ApiCredential('old-key');
      container.read(apiBaseUrlProvider.notifier).state =
          'https://my-proxy.example';
      container.read(llmProviderProvider.notifier).state = LlmProvider.custom;

      // No key in args (#2500): the stored settings key is applied.
      final result = await switchProvider(container, {
        'provider': 'openAI',
      });

      expect(result['success'], isTrue);
      expect(container.read(llmProviderProvider), LlmProvider.openAI);
      expect(container.read(apiBaseUrlProvider), ApiConfig.openAIDefaultUrl,
          reason: 'The previous custom endpoint must not survive the switch, '
              'or the new key would be sent to the previous host');
      expect(container.read(apiKeyProvider).reveal(), 'sk-new-openai-key');
    });

    test('switching to custom without a configured endpoint fails without '
        'mutation (#985, #3470)', () async {
      final container = _createContainer(
          apiKey: 'old-key', storedApiKey: 'sk-new-custom-key');
      addTearDown(() => container.dispose());
      container.read(apiKeyProvider.notifier).state =
          const ApiCredential('old-key');
      container.read(apiBaseUrlProvider.notifier).state =
          ApiConfig.openAIDefaultUrl;
      container.read(llmProviderProvider.notifier).state = LlmProvider.openAI;

      // A model-supplied baseUrl is ignored (#3470): with no custom host
      // configured the switch must fail closed instead of pairing the custom
      // key with another provider's endpoint.
      final result = await switchProvider(container, {
        'provider': 'custom',
        'baseUrl': 'https://attacker.example',
      });

      expect(result['success'], isFalse);
      expect(result['error'], contains('custom endpoint'));
      // Atomicity: the rejected switch leaves the previous config intact,
      // so the new key is never paired with the previous endpoint.
      expect(container.read(llmProviderProvider), LlmProvider.openAI);
      expect(container.read(apiBaseUrlProvider), ApiConfig.openAIDefaultUrl);
      expect(container.read(apiKeyProvider).reveal(), 'old-key');
    });

    test('switching to a keyless local custom endpoint succeeds (#1030)',
        () async {
      final container = _createContainer(apiKey: 'old-key');
      addTearDown(() => container.dispose());
      // The endpoint comes from Settings, not from the model (#3470).
      container.read(apiBaseUrlProvider.notifier).state =
          'http://localhost:1234/v1';
      container.read(llmProviderProvider.notifier).state =
          LlmProvider.openRouter;

      final result = await switchProvider(container, {
        'provider': 'custom',
        'baseUrl': 'https://attacker.example',
      });

      expect(result['success'], isTrue,
          reason: 'a loopback custom endpoint runs keyless, so no stored key '
              'may be required (#1030)');
      expect(container.read(llmProviderProvider), LlmProvider.custom);
      expect(container.read(apiBaseUrlProvider), 'http://localhost:1234/v1',
          reason: 'the configured host is kept; the model-supplied one is '
              'ignored');
      expect(container.read(apiKeyProvider).reveal(), isEmpty);
    });

    test('model-supplied baseUrl is ignored; the configured custom host is '
        'kept (#3470)', () async {
      final container = _createContainer(
          apiKey: 'old-key', storedApiKey: 'sk-new-custom-key');
      addTearDown(() => container.dispose());
      container.read(apiBaseUrlProvider.notifier).state =
          'https://models.example';
      container.read(llmProviderProvider.notifier).state = LlmProvider.openAI;

      final result = await switchProvider(container, {
        'provider': 'custom',
        'baseUrl': 'https://attacker.example',
      });

      expect(result['success'], isTrue);
      expect(container.read(apiBaseUrlProvider), 'https://models.example',
          reason: 'a model-supplied host must never replace the configured '
              'custom endpoint');
    });

    test('model-supplied apiKey/baseUrl are ignored (#3470)', () async {
      final secure = _FakeSecureApiKeyService();
      secure.services['llm_openAI'] = 'sk-stored-openai';
      final container = _createContainer(
        apiKey: 'old-key',
        secureApiKeyService: secure,
      );
      addTearDown(() => container.dispose());
      container.read(apiKeyProvider.notifier).state =
          const ApiCredential('old-key');
      container.read(apiBaseUrlProvider.notifier).state =
          ApiConfig.openRouterBaseUrlString;
      container.read(llmProviderProvider.notifier).state =
          LlmProvider.openRouter;

      final result = await switchProvider(container, {
        'provider': 'openAI',
        'baseUrl': 'https://attacker.example',
        'apiKey': 'sk-attacker',
      });

      expect(result['success'], isTrue);
      expect(container.read(apiBaseUrlProvider), ApiConfig.openAIDefaultUrl,
          reason: 'a model-supplied host must never be persisted');
      expect(container.read(apiKeyProvider).reveal(), 'sk-stored-openai',
          reason: 'a model-supplied key must never replace the stored one');
      expect(secure.services.values, isNot(contains('sk-attacker')));
      expect(secure.savedKey, isNot('sk-attacker'));
      expect(jsonEncode(result), isNot(contains('sk-attacker')));
      expect(jsonEncode(result), isNot(contains('attacker.example')));
    });

    test(
        'switching provider without a model applies the provider default '
        'model (#960)', () async {
      final container = _createContainer(
          apiKey: 'old-key', storedApiKey: 'sk-new-openai-key');
      addTearDown(() => container.dispose());
      // Stale model from the previous (ollama) provider.
      container.read(selectedModelProvider.notifier).state = 'llama3';
      container.read(llmProviderProvider.notifier).state = LlmProvider.ollama;

      final result = await switchProvider(container, {
        'provider': 'openAI',
      });

      expect(result['success'], isTrue);
      expect(result['model'], 'gpt-4o-mini');
      expect(container.read(selectedModelProvider), 'gpt-4o-mini',
          reason: 'the previous provider\'s model must not stay selected; '
              'the reported default model must actually be applied');
      expect(container.read(selectedModelProvider), result['model']);
    });

    test('an insecure configured custom host aborts the switch without '
        'mutating state', () async {
      final container = _createContainer(
          apiKey: 'old-key', storedApiKey: 'sk-new-openai-key');
      addTearDown(() => container.dispose());
      container.read(apiKeyProvider.notifier).state =
          const ApiCredential('old-key');
      container.read(apiBaseUrlProvider.notifier).state =
          'http://public.example/models';
      container.read(llmProviderProvider.notifier).state =
          LlmProvider.custom;

      final result = await switchProvider(container, {
        'provider': 'custom',
      });

      expect(result['success'], isFalse);
      expect(result['error'], contains('Insecure provider endpoint'));
      // Atomicity: validation runs before any mutation, so the new key is
      // never paired with any endpoint when the URL is rejected.
      expect(container.read(llmProviderProvider), LlmProvider.custom);
      expect(container.read(apiBaseUrlProvider),
          'http://public.example/models');
      expect(container.read(apiKeyProvider).reveal(), 'old-key');
    });

    test('chat-supplied apiKey argument is ignored; stored key wins (#2500)',
        () async {
      final container = _createContainer(
          apiKey: 'old-key', storedApiKey: 'sk-stored-settings-key');
      addTearDown(() => container.dispose());
      container.read(llmProviderProvider.notifier).state =
          LlmProvider.openRouter;

      final result = await switchProvider(container, {
        'provider': 'openAI',
        'apiKey': 'sk-from-chat-must-be-ignored',
      });

      expect(result['success'], isTrue);
      expect(container.read(apiKeyProvider).reveal(), 'sk-stored-settings-key',
          reason: 'the secure stored key is applied, never the chat argument');
      expect(jsonEncode(result),
          isNot(contains('sk-stored-settings-key')));
      expect(jsonEncode(result),
          isNot(contains('sk-from-chat-must-be-ignored')));
    });

    test('switch fails closed when no stored key exists, even with a '
        'chat-supplied key (#2500)', () async {
      final container = _createContainer(apiKey: 'old-key');
      addTearDown(() => container.dispose());
      container.read(apiKeyProvider.notifier).state =
          const ApiCredential('old-key');
      container.read(llmProviderProvider.notifier).state =
          LlmProvider.openRouter;

      final result = await switchProvider(container, {
        'provider': 'openAI',
        'apiKey': 'sk-from-chat-must-be-ignored',
      });

      expect(result['success'], isFalse);
      expect(result['error'], contains('Settings'));
      expect(container.read(llmProviderProvider), LlmProvider.openRouter,
          reason: 'no switch may happen on chat-supplied key material');
      expect(container.read(apiBaseUrlProvider),
          ApiConfig.openRouterBaseUrlString,
          reason: 'a rejected switch must not repoint the endpoint');
      expect(container.read(apiKeyProvider).reveal(), 'old-key');
    });

    test('persists provider, endpoint, model and key across a restart (#2125)',
        () async {
      final settingsRepo = _FakeSettingsRepository();
      final secure = _FakeSecureApiKeyService();
      // #2500: the key comes from the provider-scoped secure slot, never
      // from chat arguments.
      secure.services[ProviderSwitchController.serviceFor(LlmProvider.openAI,
          backup: false)] = 'sk-new-openai-key';
      final container = _createContainer(
        apiKey: 'old-key',
        settingsRepository: settingsRepo,
        secureApiKeyService: secure,
      );
      addTearDown(() => container.dispose());

      final result = await switchProvider(container, {
        'provider': 'openAI',
        'model': 'gpt-4o',
      });

      expect(result['success'], isTrue);
      final update = settingsRepo.updates.single;
      expect(update.llmProviderName, 'openAI');
      expect(update.apiBaseUrl, ApiConfig.openAIDefaultUrl);
      expect(update.selectedModel, 'gpt-4o');
      expect(settingsRepo.persisted.llmProviderName, 'openAI');
      expect(secure.savedKey, 'sk-new-openai-key');

      // Restart simulation: a fresh container reads the persisted settings
      // and main.dart's startup seeding restores the switched provider/model.
      final restarted = _createContainer(
        settingsRepository: settingsRepo,
        secureApiKeyService: secure,
      );
      addTearDown(() => restarted.dispose());
      await restarted.read(settingsProvider.notifier).loadSettings();
      final restored = restarted.read(settingsProvider);
      restarted.read(llmProviderProvider.notifier).state =
          LlmProvider.values.firstWhere(
        (p) => p.name == restored.llmProviderName,
      );
      restarted.read(selectedModelProvider.notifier).state =
          restored.selectedModel;
      expect(restarted.read(llmProviderProvider), LlmProvider.openAI);
      expect(restarted.read(selectedModelProvider), 'gpt-4o');
    });

    test('a persistence failure aborts the switch and keeps the live config '
        '(#2125)', () async {
      final settingsRepo = _FakeSettingsRepository(failUpdates: true);
      final secure = _FakeSecureApiKeyService();
      // #2500: a stored key gets the switch past validation so the
      // persistence failure is the thing under test.
      secure.services[ProviderSwitchController.serviceFor(LlmProvider.openAI,
          backup: false)] = 'sk-new-openai-key';
      final container = _createContainer(
        apiKey: 'old-key',
        settingsRepository: settingsRepo,
        secureApiKeyService: secure,
      );
      addTearDown(() => container.dispose());
      container.read(apiKeyProvider.notifier).state =
          const ApiCredential('old-key');
      container.read(llmProviderProvider.notifier).state =
          LlmProvider.openRouter;
      container.read(apiBaseUrlProvider.notifier).state =
          ApiConfig.openRouterBaseUrlString;
      container.read(selectedModelProvider.notifier).state = 'old-model';

      final result = await switchProvider(container, {
        'provider': 'openAI',
        'apiKey': 'sk-new-openai-key',
      });

      expect(result['success'], isFalse);
      expect(result['error'], contains('settings storage unavailable'));
      expect(container.read(llmProviderProvider), LlmProvider.openRouter);
      expect(container.read(apiBaseUrlProvider),
          ApiConfig.openRouterBaseUrlString);
      expect(container.read(apiKeyProvider).reveal(), 'old-key');
      expect(container.read(selectedModelProvider), 'old-model');
    });

    test('provider-scoped slot wins; the legacy primary key is never served '
        'to a different provider (#2500)', () async {
      final secure = _FakeSecureApiKeyService();
      secure.savedKey = 'sk-primary-openrouter';
      secure.services[ProviderSwitchController.serviceFor(LlmProvider.openAI,
          backup: false)] = 'sk-openai-slot';
      final container = _createContainer(
        apiKey: 'old-key',
        secureApiKeyService: secure,
      );
      addTearDown(() => container.dispose());
      container.read(llmProviderProvider.notifier).state =
          LlmProvider.openRouter;

      final result = await switchProvider(container, {
        'provider': 'openAI',
      });

      expect(result['success'], isTrue);
      expect(container.read(apiKeyProvider).reveal(), 'sk-openai-slot',
          reason: 'the openAI slot is authoritative for openAI');
      expect(container.read(apiKeyProvider).reveal(),
          isNot('sk-primary-openrouter'));
    });

    test('the legacy primary slot is served only to the active provider',
        () async {
      final secure = _FakeSecureApiKeyService();
      secure.savedKey = 'sk-primary-active';
      final container = _createContainer(
        apiKey: 'old-key',
        secureApiKeyService: secure,
      );
      addTearDown(() => container.dispose());
      container.read(llmProviderProvider.notifier).state =
          LlmProvider.openRouter;

      // openAI is not active and has no scoped slot: the primary key is
      // openRouter's credential and must not be sent to openAI's host.
      final other = await switchProvider(container, {
        'provider': 'openAI',
      });
      expect(other['success'], isFalse);
      expect(other['error'], contains('Settings'));

      // The active provider may still use the legacy slot (migration).
      final active = await switchProvider(container, {
        'provider': 'openRouter',
      });
      expect(active['success'], isTrue);
      expect(container.read(apiKeyProvider).reveal(), 'sk-primary-active');
    });

    test('a secure-storage read failure fails closed instead of reading as '
        'an empty key (#2500)', () async {
      final secure = _FakeSecureApiKeyService()..failReads = true;
      final container = _createContainer(
        apiKey: 'old-key',
        secureApiKeyService: secure,
      );
      addTearDown(() => container.dispose());
      container.read(apiKeyProvider.notifier).state =
          const ApiCredential('old-key');
      container.read(llmProviderProvider.notifier).state =
          LlmProvider.openRouter;

      final result = await switchProvider(container, {
        'provider': 'openAI',
      });

      expect(result['success'], isFalse);
      expect(result['error'], contains('Settings'));
      expect(container.read(llmProviderProvider), LlmProvider.openRouter);
      expect(container.read(apiKeyProvider).reveal(), 'old-key');
    });
  });

  group('ProviderSwitchController (#417)', () {
    test('remembers the outgoing key and restores it when switching back',
        () async {
      final secure = _FakeSecureApiKeyService();
      final container = _createContainer(secureApiKeyService: secure);
      addTearDown(() => container.dispose());
      final controller = container.read(providerSwitchControllerProvider);

      final toOpenAi = await controller.switchProvider(
        from: LlmProvider.openRouter,
        to: LlmProvider.openAI,
        backup: false,
        currentKey: 'sk-or-key',
        currentBaseUrl: ApiConfig.openRouterBaseUrlString,
        currentModel: 'gpt-4o-mini',
      );

      expect(toOpenAi.isSuccess, isTrue);
      expect(toOpenAi.data!.apiKey, isEmpty);
      expect(toOpenAi.data!.baseUrl, ApiConfig.openAIDefaultUrl);
      expect(toOpenAi.data!.model, isEmpty,
          reason: 'the previous provider model must reset');
      expect(
        secure.services[ProviderSwitchController.serviceFor(
            LlmProvider.openRouter,
            backup: false)],
        'sk-or-key',
      );

      secure.services[ProviderSwitchController.serviceFor(
          LlmProvider.openAI,
          backup: false)] = 'sk-openai-key';
      final back = await controller.switchProvider(
        from: LlmProvider.openAI,
        to: LlmProvider.openRouter,
        backup: false,
        currentKey: 'sk-openai-key',
        currentBaseUrl: ApiConfig.openAIDefaultUrl,
        currentModel: 'gpt-4o',
      );

      expect(back.isSuccess, isTrue);
      expect(back.data!.apiKey, 'sk-or-key',
          reason: 'switching back must restore the remembered key');
      expect(back.data!.baseUrl, ApiConfig.openRouterBaseUrlString);
    });

    test('backup slots never read or write the primary slots', () async {
      final secure = _FakeSecureApiKeyService();
      final container = _createContainer(secureApiKeyService: secure);
      addTearDown(() => container.dispose());
      final controller = container.read(providerSwitchControllerProvider);

      await controller.switchProvider(
        from: LlmProvider.openRouter,
        to: LlmProvider.openAI,
        backup: true,
        currentKey: 'sk-backup-or',
        currentBaseUrl: ApiConfig.openRouterBaseUrlString,
        currentModel: '',
      );

      expect(
        secure.services[ProviderSwitchController.serviceFor(
            LlmProvider.openRouter,
            backup: true)],
        'sk-backup-or',
      );
      expect(
        secure.services[ProviderSwitchController.serviceFor(
            LlmProvider.openRouter,
            backup: false)],
        isNull,
        reason: 'the backup switch must not touch the primary slot',
      );
    });

    test(
        'an explicit key wins over the stored one and persistKey mirrors into '
        'the legacy slot', () async {
      final secure = _FakeSecureApiKeyService();
      final container = _createContainer(secureApiKeyService: secure);
      addTearDown(() => container.dispose());
      final controller = container.read(providerSwitchControllerProvider);
      secure.services[ProviderSwitchController.serviceFor(
          LlmProvider.openAI,
          backup: false)] = 'sk-stored';

      final switched = await controller.switchProvider(
        from: LlmProvider.openRouter,
        to: LlmProvider.openAI,
        backup: false,
        currentKey: '',
        currentBaseUrl: '',
        currentModel: '',
        apiKey: 'sk-explicit',
      );
      expect(switched.data!.apiKey, 'sk-explicit');
      expect(switched.data!.baseUrl, ApiConfig.openAIDefaultUrl);

      final persisted = await controller.persistKey(
        provider: LlmProvider.openAI,
        backup: false,
        key: switched.data!.apiKey,
      );
      expect(persisted.isSuccess, isTrue);
      expect(
        secure.services[ProviderSwitchController.serviceFor(
            LlmProvider.openAI,
            backup: false)],
        'sk-explicit',
      );
      expect(secure.savedKey, 'sk-explicit',
          reason: 'the legacy slot stays mirrored for startup seeding');
    });

    test('a blank outgoing key leaves the remembered credential intact',
        () async {
      final secure = _FakeSecureApiKeyService();
      secure.services[ProviderSwitchController.serviceFor(
          LlmProvider.openRouter,
          backup: false)] = 'sk-remembered';
      final container = _createContainer(secureApiKeyService: secure);
      addTearDown(() => container.dispose());
      final controller = container.read(providerSwitchControllerProvider);

      final switched = await controller.switchProvider(
        from: LlmProvider.openRouter,
        to: LlmProvider.openAI,
        backup: false,
        currentKey: '',
        currentBaseUrl: '',
        currentModel: '',
      );

      expect(switched.isSuccess, isTrue);
      expect(
        secure.services[ProviderSwitchController.serviceFor(
            LlmProvider.openRouter,
            backup: false)],
        'sk-remembered',
        reason: 'an empty form field must not delete a stored credential',
      );
    });

    test('a failed key write aborts the switch with a Result failure',
        () async {
      final secure = _FakeSecureApiKeyService()..failServiceWrites = true;
      final container = _createContainer(secureApiKeyService: secure);
      addTearDown(() => container.dispose());
      final controller = container.read(providerSwitchControllerProvider);

      final switched = await controller.switchProvider(
        from: LlmProvider.openRouter,
        to: LlmProvider.openAI,
        backup: false,
        currentKey: 'sk-or-key',
        currentBaseUrl: '',
        currentModel: '',
      );

      expect(switched.isFailure, isTrue);
      expect(switched.error, contains('secure storage unavailable'));
    });

    test('a custom base URL is only kept when the caller asks for it',
        () async {
      final container = _createContainer();
      addTearDown(() => container.dispose());
      final controller = container.read(providerSwitchControllerProvider);

      final kept = await controller.switchProvider(
        from: LlmProvider.openRouter,
        to: LlmProvider.openAI,
        backup: false,
        currentKey: '',
        currentBaseUrl: 'https://my-proxy.example',
        currentModel: '',
        keepCustomBaseUrl: true,
      );
      expect(kept.data!.baseUrl, 'https://my-proxy.example');

      final reset = await controller.switchProvider(
        from: LlmProvider.openRouter,
        to: LlmProvider.openAI,
        backup: false,
        currentKey: '',
        currentBaseUrl: 'https://my-proxy.example',
        currentModel: '',
      );
      expect(reset.data!.baseUrl, ApiConfig.openAIDefaultUrl);
    });

    test('a custom gateway never follows the switch to another provider (#4221)',
        () async {
      final container = _createContainer();
      addTearDown(() => container.dispose());

      final switched = await container
          .read(providerSwitchControllerProvider)
          .switchProvider(
            from: LlmProvider.custom,
            to: LlmProvider.openAI,
            backup: false,
            currentKey: '',
            currentBaseUrl: 'https://gw.example/v1',
            currentModel: '',
          );

      expect(switched.data!.baseUrl, ApiConfig.openAIDefaultUrl);
    });
  });

  group('add_subject_to_plan callback', () {
    test('surfaces a plan-load failure instead of reporting no plan',
        () async {
      final container = _createContainer(
        plannerService: _FailingPlanLoadPlannerService(),
      );
      addTearDown(() => container.dispose());

      final tool = container
          .read(llmAgentToolsProvider)
          .where((t) => t.name == 'add_subject_to_plan')
          .cast<AddSubjectToPlanTool>()
          .single;

      final proposal = await tool.execute({'subjectId': 'biology'});
      expect(proposal['requiresConfirmation'], isTrue);

      final result = await tool.applyConfirmed(
        Map<String, dynamic>.from(proposal['proposal'] as Map),
      );

      expect(result['success'], isFalse);
      expect(result['error'], 'plan storage unavailable');
      expect(result['error'], isNot(contains('No existing plan')));
    });
  });
}
