import 'package:studyking/core/constants/app_api_config.dart';
import 'package:studyking/core/services/secure_api_key_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/providers/app_providers.dart';
import 'package:studyking/core/providers/secure_api_key_provider.dart';
import 'package:studyking/features/settings/data/models/settings_update.dart';
import 'package:studyking/core/providers/idle_executor_providers.dart'
    show idleExecutorProvider;
import 'package:studyking/core/constants/llm_defaults.dart'
    show defaultModelForProvider;
import 'package:studyking/core/providers/llm_providers.dart';
import 'package:studyking/core/providers/prep_budget_providers.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm_agent/llm_agent.dart';
import 'package:studyking/core/services/llm_agent/agent_tool.dart';
import 'package:studyking/core/services/llm_agent/confirmation_gate.dart';
import 'package:studyking/core/services/settings_service.dart';
import 'package:studyking/core/services/long_term_memory.dart';
import 'package:studyking/core/services/student_id_service.dart';
import 'package:studyking/features/planner/providers/planner_providers.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import 'package:studyking/features/practice/providers/practice_providers.dart';
import 'package:studyking/features/questions/providers/question_providers.dart'
    show questionRepositoryProvider, questionVariantServiceProvider,
        sourceRepositoryProvider;
import 'package:studyking/features/mentor/services/tools/ingest_pdf_to_kb_tool.dart';
import 'package:studyking/features/mentor/services/tools/explain_differently_tool.dart';
import 'package:studyking/features/mentor/services/tools/reconstruct_chart_tool.dart';
import 'package:studyking/features/mentor/services/tools/enqueue_question_variants_tool.dart';
import 'package:studyking/features/mentor/services/tools/pre_generate_lesson_tool.dart';
import 'package:studyking/features/mentor/services/tools/refresh_mastery_tool.dart';
import 'package:studyking/features/mentor/services/tools/schedule_lesson_tool.dart';
import 'package:studyking/features/mentor/services/tools/schedule_rest_day_tool.dart';
import 'package:studyking/features/mentor/services/tools/wellbeing_adjust_schedule_tool.dart';
import 'package:studyking/features/mentor/services/tools/switch_syllabus_focus_tool.dart';
import 'package:studyking/features/mentor/services/tools/search_questions_tool.dart';
import 'package:studyking/features/mentor/services/tools/get_student_stats_tool.dart';
import 'package:studyking/features/mentor/services/tools/generate_lesson_blocks_tool.dart';
import 'package:studyking/features/mentor/services/tools/create_plan_tool.dart';
import 'package:studyking/features/mentor/services/tools/modify_plan_tool.dart';
import 'package:studyking/features/mentor/services/tools/add_subject_to_plan_tool.dart';
import 'package:studyking/features/mentor/services/tools/get_weak_topics_tool.dart';
import 'package:studyking/features/mentor/services/tools/get_adherence_trends_tool.dart';
import 'package:studyking/features/mentor/services/tools/get_lesson_history_tool.dart';
import 'package:studyking/features/mentor/services/tools/create_practice_session_tool.dart';
import 'package:studyking/features/mentor/services/tools/get_syllabus_structure_tool.dart';
import 'package:studyking/features/mentor/services/tools/read_source_content_tool.dart';
import 'package:studyking/features/mentor/services/tools/search_sources_tool.dart';
import 'package:studyking/features/mentor/services/tools/revisit_sources_tool.dart';
import 'package:studyking/features/mentor/services/tools/review_mistakes_tool.dart';
import 'package:studyking/features/mentor/services/tools/suggest_practice_tool.dart';
import 'package:studyking/features/mentor/services/tools/switch_provider_tool.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart' show LlmProvider;
import 'package:studyking/features/mentor/providers/mentor_providers.dart';
import 'package:studyking/features/lessons/providers/lesson_providers.dart';
import 'package:studyking/features/subjects/providers/subject_repository_provider.dart';
import 'package:studyking/features/subjects/providers/topic_repository_provider.dart';

/// Default base URL applied when a provider switch carries no explicit
/// `baseUrl`. Custom providers have no safe default: an empty string forces
/// downstream callers (e.g. model listing) to fail closed instead of reusing
/// the previous endpoint or another provider's host.
String defaultBaseUrlForProvider(LlmProvider provider) {
  switch (provider) {
    case LlmProvider.openRouter:
      return ApiConfig.openRouterBaseUrlString;
    case LlmProvider.openAI:
      return ApiConfig.openAIDefaultUrl;
    case LlmProvider.ollama:
      return ApiConfig.ollamaDefaultUrl;
    case LlmProvider.custom:
      return '';
  }
}

/// Shared, long-lived [ConfirmationGate] for all gated agent tools (#1681).
///
/// Deliberately watches nothing: the tools registry is rebuilt whenever the
/// LLM provider/config changes (it watches [llmServiceProvider]), and a
/// per-tool gate would lose the pending proposal created before the rebuild.
/// Keeping the gate here lets a proposal made by one registry generation be
/// confirmed by the next.
final confirmationGateProvider = Provider<ConfirmationGate>((ref) {
  return ConfirmationGate();
});

final llmAgentToolsProvider = Provider<List<AgentTool>>((ref) {  final plannerService = ref.watch(plannerServiceProvider);
  final questionRepo = ref.watch(questionRepositoryProvider);
  final progressTracker = ref.watch(mentorProgressTrackerProvider);
  final masteryService = ref.watch(masteryGraphServiceProvider);
  final planOrchestrator = ref.watch(planOrchestratorProvider);
  final studentIdService = StudentIdService.shared;
  final lessonAgentService = ref.watch(lessonAgentServiceProvider);
  final lessonRepository = ref.watch(lessonRepositoryProvider);
  final tutorSessionRepository = ref.watch(tutorSessionRepositoryProvider);
  final locale = ref.watch(localeProvider);
  final localeName = locale.languageCode;
  final srService = ref.watch(spacedRepetitionServiceProvider);
  final scorer = ref.watch(readinessScorerProvider);
  final examSessionService = ref.watch(examSessionServiceProvider);
  final subjectRepo = ref.watch(subjectRepositoryProvider);
  final topicRepo = ref.watch(topicRepositoryProvider);
  final sourceRepo = ref.watch(sourceRepositoryProvider);
  // One shared gate for every gated tool (#1681): a provider/config rebuild
  // recreates the tools, but a pending confirmation must survive it.
  final confirmationGate = ref.watch(confirmationGateProvider);

  // Vision Next-Term §4.3 LLM prep toolbox dependencies. These are watched so
  // the prep tools can record spend against the correct [PrepCategory.taskTypeKey]
  // and consult [PrepBudgetService.canSpend] before spending — closing the
  // production disconnect where off-period prep was always stamped as 'background'.
  final llmService = ref.watch(llmServiceProvider);
  final modelId = ref.watch(mentorModelIdProvider);
  final taskManager = ref.watch(llmTaskManagerProvider);
  final usageMeter = ref.watch(llmUsageMeterProvider);
  final budgetService = ref.watch(prepBudgetServiceProvider);
  final systemMonitor = ref.watch(systemMonitorServiceProvider);
  final notificationService = ref.watch(notificationServiceProvider);
  final questionVariantService = ref.watch(questionVariantServiceProvider);
  final focusService = ref.watch(syllabusFocusServiceProvider);
  final mistakeReviewService = ref.watch(mistakeReviewServiceProvider);

  // Vision Next-Term §3.1 (scenario_confused_student_fractions): teaching-mode
  // explanation-variation tools. explain_differently is LLM-backed (generates an
  // alternative explanation); suggest_practice is callback-based (delegates to
  // MasteryGraphService + QuestionRepository for a weak-topic-driven practice
  // recommendation). Both are now registered so the agent can invoke them via
  // the AgentLoop tool-calling infrastructure.
  return [
    ExplainDifferentlyTool(llmService: llmService, modelId: modelId),
    // Vision Next-Term §24 / agent_must_read.md §24: reconstruct described charts
    // and diagrams into renderable Mermaid specs so lessons can surface visual
    // content even when the original figure bytes are unavailable.
    ReconstructChartTool(llmService: llmService, modelId: modelId),
    SuggestPracticeTool(
      onSuggestPractice: ({
        required String subjectId,
        String? topicId,
      }) async {
        // Surface every failure (#891): substituting empty results turned
        // mastery/repository errors into a false "no weak areas" success.
        final sidResult = studentIdService.getStudentId();
        if (sidResult.isFailure) {
          return Result.failure(
            sidResult.error ?? 'Failed to determine student ID',
          );
        }
        final sid = sidResult.data ?? '';
        if (sid.isEmpty) {
          return Result.failure('Failed to determine student ID');
        }
        final initResult = await masteryService.init();
        if (initResult.isFailure) {
          return Result.failure(
            initResult.error ?? 'Failed to initialise mastery service',
          );
        }
        final weakResult = await masteryService.getWeakTopics(
          sid,
          subjectId: subjectId,
        );
        if (weakResult.isFailure) {
          return Result.failure(
            weakResult.error ?? 'Failed to load weak topics',
          );
        }
        final weakTopics = weakResult.data ?? [];

        if (weakTopics.isEmpty) {
          return Result.success(PracticeRecommendation(
            topicId: topicId ?? '',
            message: 'No weak areas detected in $subjectId — great job! '
                'Keep practicing to build mastery.',
            questionIds: [],
          ));
        }

        final selected = topicId != null
            ? weakTopics.where((t) => t.topicId == topicId).toList()
            : weakTopics;
        final target =
            (selected.isNotEmpty ? selected : weakTopics).first;

        final questionsResult = await questionRepo.getBySubject(subjectId);
        if (questionsResult.isFailure) {
          return Result.failure(
            questionsResult.error ?? 'Failed to load practice questions',
          );
        }
        final topicQuestions = (questionsResult.data ?? [])
            .where((q) => q.topicId == target.topicId)
            .toList();
        final questionIds = topicQuestions
            .take(10)
            .map((q) => q.id)
            .toList();

        final topicLabel = target.topicId;
        return Result.success(PracticeRecommendation(
          topicId: target.topicId,
          questionIds: questionIds,
          message: 'I found $questionIds.length practice questions on '
              '$topicLabel ($subjectId). Let\'s start there.',
        ));
      },
    ),
    // Same pending-action box as the Planner UI (like CreatePlanTool), so the
    // proposal the tool records is exactly the one the student confirms.
    ScheduleLessonTool(
      plannerService: plannerService,
      localeName: localeName,
      pendingActionRepo: plannerService.pendingActionRepo,
    ),
    ScheduleRestDayTool(
      plannerService: plannerService,
      localeName: localeName,
      confirmationGate: confirmationGate,
    ),
    WellbeingAdjustScheduleTool(
      localeName: localeName,
      onAdjust: ({
        required String reminderType,
        required String time,
        required bool enabled,
        String? note,
      }) async {
        final ok = await SettingsService.saveWellbeingReminder({
          'reminderType': reminderType,
          'time': time,
          'enabled': enabled,
          if (note != null) 'note': note,
        });
        return ok
            ? Result.success(null)
            : Result.failure('Failed to persist wellbeing reminder');
      },
    ),
    SearchQuestionsTool(questionRepo: questionRepo),
    GetStudentStatsTool(
      progressTracker: progressTracker,
      studentIdService: studentIdService,
    ),
    GenerateLessonBlocksTool(lessonAgentService: lessonAgentService, localeName: localeName),
    // The proposal is persisted as a PendingAction the student confirms in the
    // Planner UI; sharing the planner's repository keeps it in the same box.
    CreatePlanTool(
      plannerService: plannerService,
      localeName: localeName,
      pendingActionRepo: plannerService.pendingActionRepo,
    ),
    // Shared gate (#1681): the pending proposal survives a provider/config
    // rebuild of the tool registry instead of living in a throwaway instance.
    ModifyPlanTool(
      plannerService: plannerService,
      localeName: localeName,
      confirmationGate: confirmationGate,
    ),
    // Vision Next-Term §3.1 (scenario_longterm_user_accelerates Step 2): add a
    // new subject to the student's existing plan. The callback loads the active
    // plan and delegates to PlannerService.addSubjectToPlan, which merges the
    // SyllabusGoal list, regenerates the plan, and preserves the plan id and
    // prior date ranges (carrying forward mastered topics and relevant plan
    // fragments). Failure when no existing plan exists, directing the student to
    // create_plan first.
    AddSubjectToPlanTool(
      confirmationGate: confirmationGate,
      onAddSubject: ({required SyllabusGoal newGoal}) async {
        final existingResult = await plannerService.loadExistingPlan();
        // A failed load is NOT an empty planner (#2131): surfacing it as
        // "no plan" steered the agent into create_plan and would have
        // replaced the student's active plan instead of merging into it.
        if (existingResult.isFailure) {
          return Result.failure(
            existingResult.error ?? 'Failed to load existing plan',
          );
        }
        final existingPlan = existingResult.data;
        if (existingPlan == null) {
          return Result.failure(
            'No existing plan found. Use create_plan first to establish a study plan.',
          );
        }
        return plannerService.addSubjectToPlan(
          newGoal: newGoal,
          existingPlan: existingPlan,
        );
      },
    ),
    // Vision Next-Term §3.1: explicit syllabus focus so the mentor can honor a
    // "switch focus to Math" request from the student and scope subsequent tool
    // calls. The callback writes to the shared SyllabusFocusService that
    // MentorContextBuilder reads on the next context rebuild.
    SwitchSyllabusFocusTool(
      onFocusChanged: ({
        required String subjectId,
        String? subjectTitle,
        int? days,
      }) async {
        // Only focus on a subject that exists in the current plan: a focus
        // that does not resolve is stale by definition and would make the
        // mentor (and review_mistakes) claim a syllabus that is not active
        // (#1260).
        final planResult = await plannerService.loadExistingPlan();
        if (planResult.isFailure) {
          return Result.failure(
            planResult.error ?? 'Failed to load existing plan',
          );
        }
        final goals =
            planResult.data?.syllabusGoals ?? const <SyllabusGoal>[];
        if (!goals.any((g) => g.subjectId == subjectId)) {
          return Result.failure(
            'Subject "$subjectId" is not part of the current study plan. '
            'Use get_syllabus_structure to list valid subjectIds.',
          );
        }
        focusService.setFocus(
          subjectId,
          subjectTitle: subjectTitle,
          days: days,
        );
        return Result.success(null);
      },
    ),
    // Vision Next-Term §3.1 (scenario_longterm_user_accelerates Step 3):
    // the mentor agent can switch AI provider at runtime. The callback
    // persists the new provider/endpoint/model and API key (#2125) and then
    // updates the Riverpod StateProviders so the switch takes effect for
    // subsequent LlmService reads AND survives the next launch.
    SwitchProviderTool(
      onSwitch: ({
        required LlmProvider provider,
        required String? apiKey,
        required String? baseUrl,
        required String? model,
      }) async {
        // Resolve the endpoint for the NEW provider before mutating any
        // state: a switch without an explicit baseUrl resets to the new
        // provider's default instead of keeping the previous host, so the
        // new key is never sent to the previous endpoint.
        final effectiveBaseUrl = (baseUrl != null && baseUrl.isNotEmpty)
            ? baseUrl
            : defaultBaseUrlForProvider(provider);
        if (effectiveBaseUrl.isNotEmpty &&
            !isAllowedEndpoint(effectiveBaseUrl,
                ollama: provider == LlmProvider.ollama)) {
          return Result.failure('Insecure provider endpoint');
        }
        // Always apply the resolved model: keeping the previous provider's
        // model would send an incompatible model id to the new provider.
        final effectiveModel = (model != null && model.isNotEmpty)
            ? model
            : defaultModelForProvider(provider);
        final newApiKey = apiKey ?? '';

        // Persist BEFORE mutating the in-memory providers (#2125):
        // main.dart seeds apiKey/llmProvider/apiBaseUrl/selectedModel from
        // the settings box at startup, so a memory-only switch (and its key)
        // was silently reverted on the next launch. If persistence fails,
        // report the real failure and leave the live config untouched.
        final settingsResult =
            await ref.read(settingsProvider.notifier).updateSettings(
                  SettingsUpdate(
                    apiBaseUrl: effectiveBaseUrl,
                    selectedModel: effectiveModel,
                    llmProviderName: provider.name,
                  ),
                  llmProvider: provider,
                );
        if (settingsResult.isFailure) {
          return Result.failure(
            settingsResult.error ?? 'Failed to persist provider switch',
          );
        }
        if (newApiKey.isNotEmpty) {
          final keyResult = await ref
              .read(secureApiKeyServiceProvider)
              .saveApiKey(newApiKey);
          if (keyResult.isFailure) {
            return Result.failure(
              keyResult.error ?? 'Failed to persist API key',
            );
          }
        }

        // Persistence succeeded: apply the switch atomically so the new key
        // is only ever paired with the new endpoint.
        ref.read(apiKeyProvider.notifier).state = ApiCredential(newApiKey);
        ref.read(llmProviderProvider.notifier).state = provider;
        ref.read(apiBaseUrlProvider.notifier).state = effectiveBaseUrl;
        ref.read(selectedModelProvider.notifier).state = effectiveModel;
        return Result.success(null);
      },
    ),
    GetWeakTopicsTool(
      masteryService: masteryService,
      studentIdService: studentIdService,
    ),
    GetAdherenceTrendsTool(
      orchestrator: planOrchestrator,
      studentIdService: studentIdService,
    ),
    GetLessonHistoryTool(
      lessonRepository: lessonRepository,
      tutorSessionRepository: tutorSessionRepository,
      studentIdService: studentIdService,
    ),
    CreatePracticeSessionTool(
      questionRepo: questionRepo,
      srService: srService,
      masteryService: masteryService,
      scorer: scorer,
      examSessionService: examSessionService,
      studentIdService: studentIdService,
    ),
    GetSyllabusStructureTool(
      subjectRepo: subjectRepo,
      topicRepo: topicRepo,
      masteryService: masteryService,
      dependencyRepo: ref.watch(topicDependencyRepositoryProvider),
      studentIdService: studentIdService,
    ),
    // Off-period preparation toolbox (Vision Next-Term §4.3). Previously these
    // four tools existed but were never registered, so the mentor agent could
    // not invoke them and their spend was never attributed to a prep category.
    // Now the agent can call them and they stamp the correct taskTypeKey that
    // [PrepBudgetService.spendingByCategory] reads live.
    IngestPdfToKbTool(
      jev: ref.watch(jevDocumentServiceProvider),
      llmService: llmService,
      modelId: modelId,
      taskManager: taskManager,
      usageMeter: usageMeter,
      budgetService: budgetService,
      systemMonitor: systemMonitor,
      sourceRepository: sourceRepo,
      studentIdService: studentIdService,
    ),
    EnqueueQuestionVariantsTool(
      variantService: questionVariantService,
      questionRepo: questionRepo,
      taskManager: taskManager,
      usageMeter: usageMeter,
      budgetService: budgetService,
    ),
    PreGenerateLessonTool(
      lessonAgentService: lessonAgentService,
      taskManager: taskManager,
      usageMeter: usageMeter,
      budgetService: budgetService,
      notificationService: notificationService,
    ),
    RefreshMasteryTool(
      masteryService: masteryService,
      studentIdService: studentIdService,
      taskManager: taskManager,
      usageMeter: usageMeter,
      budgetService: budgetService,
    ),
    // Vision Next-Term §3.1 / §4.1: source-content reader. Lets the mentor agent
    // open an ingested source and read its page-cited chunks so lessons and
    // question banks are grounded in the student's material, not metadata alone.
    ReadSourceContentTool(
      sourceRepo: sourceRepo,
      studentIdService: studentIdService,
    ),
    // Vision Next-Term §3.1 / scenario_ingestion_pdf_to_knowledge_base Step 3:
    // conversational search across ingested source chunks so the mentor can
    // answer "where does my textbook discuss X?" with page-cited results.
    SearchSourcesTool(
      sourceRepo: sourceRepo,
      studentIdService: studentIdService,
    ),
    // Vision Next-Term §3.1 / scenario_ingestion_pdf_to_knowledge_base Step 5:
    // paged, recency-ordered revisit of ingested materials so the mentor can
    // surface "the sources you uploaded last week" conversationally.
    RevisitSourcesTool(
      sourceRepo: sourceRepo,
      studentIdService: studentIdService,
    ),
    // Vision Next-Term §3.1 (scenario_practice_mistake_review /
    // scenario_practice_review_adaptive): exposes recent wrong answers with
    // markscheme explanations and linked concepts so the mentor can review
    // mistakes conversationally instead of redirecting to a separate UI.
    ReviewMistakesTool(
      mistakeReviewService: mistakeReviewService,
      studentIdService: studentIdService,
      focusService: focusService,
    ),
  ];
});

final llmAgentProvider = Provider.family<LlmAgent?, String>((ref, studentId) {
  final llmService = ref.watch(llmServiceProvider);
  final modelId = ref.watch(mentorModelIdProvider);
  final tools = ref.watch(llmAgentToolsProvider);
  final systemMonitor = ref.watch(systemMonitorServiceProvider);
  final prepBudget = ref.watch(prepBudgetSettingsProvider);

  // The one capability decision from the configuration: keyless local
  // providers (Ollama) build an agent without an API key so offline/
  // local-first students still reach CreatePlanTool and the mentor loop
  // (dry-run scenario_new_user_learn_chemistry step 3); cloud providers
  // still require a key.
  if (!llmService.config.canUseProvider) return null;

  final taskManager = ref.watch(llmTaskManagerProvider);
  final usageMeter = ref.watch(llmUsageMeterProvider);
  
  // Vision §4.2: quiet-hours + per-subject opt-in — the shared off-period
  // prep queue (idleExecutorProvider) defers prep tasks when (a) the student
  // has configured a quiet window (e.g. 22:00–08:00) or (b) a syllabus has
  // been paused via the per-subject prep toggle. Both predicates are derived
  // from the persisted [PrepBudget] so the executor stays free of a direct
  // budget-model dependency at the service layer (mirrors the existing
  // quiet-hours injection pattern).
  // The PrepBudgetService is also injected so the IdleExecutor can consult
  // canSpend() before creating the parent LlmTask (Vision Next-Term §4.2/§4.4),
  // deferring over-budget prep instead of starting it and failing at the tool level.
  //
  // Vision Next-Term §4.2: the queue is SHARED with bulk ingestion and with
  // the task-manager portal, so prep the mentor defers through AgentLoop is
  // visible as queued → running → done/failed instead of vanishing into a
  // private executor. The provider owns the queue's lifecycle
  // (init/monitor/dispose); the agent must not dispose it.
  final agent = AgentFactory.create(
    llmService: llmService,
    // #2168: a switch_provider tool call rebuilds llmServiceProvider and
    // disposes the previous LlmService (closing its HTTP client) while this
    // agent turn is still running. Resolve the live service from the container
    // before every LLM call so the next loop iteration never uses the closed
    // instance. The container is used instead of this ref because applying the
    // switch invalidates this very provider mid-turn.
    llmServiceResolver: () => ref.container.read(llmServiceProvider),
    modelId: modelId,
    studentId: studentId,
    taskManager: taskManager,
    tools: tools,
    systemMonitor: systemMonitor,
    shouldDeferForQuietHours: (now) => prepBudget.shouldDeferForQuietHours(now),
    isPrepEnabledForSubject: (subjectId) =>
        prepBudget.isPrepEnabledForSubject(subjectId),
    usageMeter: usageMeter,
    prepBudgetService: ref.watch(prepBudgetServiceProvider),
    idleExecutor: ref.watch(idleExecutorProvider),
  );

  return agent;
});

final longTermMemoryProvider = Provider<LongTermMemory>((ref) {
  return LongTermMemory();
});
