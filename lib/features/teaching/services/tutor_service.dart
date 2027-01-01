// ignore_for_file: discarded_futures, unawaited_futures
import 'dart:async';
import 'dart:convert';
import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:uuid/uuid.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/core/data/database_service.dart';
import 'package:studyking/core/services/settings_service.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/markscheme_model.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/core/utils/date_utils.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/features/teaching/data/models/conversation_message_model.dart';
import 'package:studyking/features/teaching/data/models/evaluated_exercise_model.dart';
import 'package:studyking/features/teaching/data/models/tutor_session_model.dart';
import 'package:studyking/features/teaching/data/repositories/conversation_repository.dart';
import 'package:studyking/features/teaching/data/repositories/lesson_feedback_repository.dart';
import 'package:studyking/features/lessons/data/models/lesson_model.dart';
import 'package:studyking/features/lessons/data/models/lesson_block_model.dart';
import 'package:studyking/features/lessons/data/repositories/lesson_repository.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/features/teaching/data/models/lesson_plan_model.dart';
import 'package:studyking/features/teaching/services/lesson_recap_service.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/services/llm_agent/llm_agent.dart';
import 'package:studyking/core/services/llm_agent/idle_executor.dart'
    show IdleTask, TaskReconstructor;
import 'package:studyking/core/services/prep_budget.dart' show PrepCategory;
import 'package:studyking/features/mentor/services/tools/pre_generate_lesson_tool.dart';
import 'package:studyking/core/utils/study_utils.dart';
import 'package:studyking/core/utils/active_elapsed.dart';
import 'package:studyking/core/services/learning_method_analytics_service.dart';
import 'package:studyking/core/services/long_term_memory.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/data/models/learning_preference_model.dart';
import 'package:studyking/core/services/plan_adherence_orchestrator.dart';
import 'package:studyking/core/services/vision_interpretation_service.dart';
import 'package:studyking/core/services/voice_service.dart';
import 'package:studyking/features/practice/services/spaced_repetition_service.dart';
import 'package:studyking/features/practice/services/mastery_recorder.dart';
import 'package:studyking/features/teaching/data/models/evaluation_result.dart';
import 'package:studyking/features/planner/services/planner_service.dart';
import 'conversation_manager.dart';
import 'exercise_evaluator.dart';
import 'feedback_analyzer.dart';
import 'lesson_plan_context_builder.dart';
import 'mastery_context_builder.dart';

class TutorService {
  static final Logger _logger = const Logger('TutorService');

  /// Difficulty stored on questions persisted from tutor exercises.
  /// The exercise carries no intrinsic difficulty metadata, so a neutral
  /// default is used instead of deriving it from the student's score.
  static const int _defaultQuestionDifficulty = 3;
  final DatabaseService _database;
  final LlmService _llmService;
  final MasteryGraphService _masteryService;
  final SpacedRepetitionService _spacedRepetitionService;
  final String _modelId;

  /// Model for the per-turn conversation-intent call (#3471). Cheap
  /// structured judgement, so it runs on the classification model instead of
  /// the tutor model; null keeps the tutor model (tests/offline).
  final String? _intentModelId;
  final PlanAdherenceOrchestrator _planOrchestrator;
  final ExerciseEvaluator _exerciseEvaluator;
  final Clock _clock;
  final ConversationRepository _conversationRepository;
  final LessonRepository _lessonRepository;
  final TopicRepository _topicRepository;
  /// Wired from `lessonRecapServiceProvider` in production, so generation and
  /// reads share the summarization model, the student's locale and the
  /// injected clock. Null means no recap service was configured: recap
  /// generation is skipped rather than silently defaulting to the tutor model,
  /// a hard-coded `en` locale and the system clock (#2255).
  final LessonRecapService? _lessonRecapService;
  final VoiceService? _voiceService;
  /// Optional OCR/vision service forwarded to the [ConversationManager] so
  /// image answers to exercises can be read and graded (#2099).
  final VisionInterpretationService? _visionInterpretationService;
  final LongTermMemory? _longTermMemory;
  final LessonFeedbackRepository _feedbackRepository;
  final PlannerService? _plannerService;
  final PreGenerateLessonTool? _preGenerateLessonTool;
  /// Records one `StudentAttempt` per in-lesson exercise so class answers
  /// update SM-2, per-question mastery, and topic mastery exactly like
  /// practice-screen answers (agent_must_read.md §14, §86-96). Null keeps the
  /// legacy single aggregate attempt, used by tests that do not exercise the
  /// attempt pipeline.
  final MasteryRecorder? _masteryRecorder;

  /// Records which learning method (visual slides vs text) produced a lesson's
  /// exercise outcome, and supplies the persisted preference to the tutor
  /// prompt so teaching style adapts across lessons
  /// (agent_must_read.md §7 "what learning methods work best for them").
  final LearningMethodAnalyticsService? _learningAnalytics;
  late final FeedbackAnalyzer _feedbackAnalyzer;
  LlmAgent? _llmAgent;
  /// Removes this service's [TaskReconstructor] from the [IdleExecutor] it was
  /// registered on. Replaced on every re-attach and released by [dispose]
  /// (issue #2214), so a torn-down TutorService is never consulted again.
  VoidCallback? _taskReconstructorDisposer;
  ConversationManager? _currentManager;

  /// Missed question ids for exercises already flushed mid-lesson by the
  /// exercise-history cap (#2572), so lesson-end priority review sees the
  /// whole lesson, not just the last 60 answers.
  final Set<String> _flushedMissedQuestionIds = {};

  /// The running [endLesson] call, shared by every overlapping caller.
  ///
  /// The lesson outcome (session save, per-exercise mastery attempts, recap,
  /// prep tasks) must be recorded exactly once even when the End-Lesson
  /// dialog, the closing grace timer and the back-navigation save overlap:
  /// [_currentManager] is only cleared at the very end of the flow, so a
  /// second call entering during its awaits would otherwise re-run all of it
  /// and double-record mastery and recaps (#643).
  Future<Result<void>>? _endLessonInFlight;
  String? _scheduledSessionId;
  String? _currentLessonId;
  List<LessonBlock>? _currentLessonBlocks;
  String _localeName;
  /// Canonical active-elapsed measurement for the running lesson, shared with
  /// focus and practice (#2451). Session id of the lesson it measures.
  late final ActiveElapsed _lessonElapsed;
  String? _elapsedSessionId;

  /// Reads the current app locale at use time when wired (from
  /// `localeProvider` via `tutorServiceProvider`). Restored prep tasks run
  /// without a live lesson, so a field only [startLesson] writes would stay
  /// at its `en` default and generate English content for non-English
  /// students (#2098).
  final String Function()? _localeNameResolver;

  /// Locale to use right now: the injected resolver (current app locale)
  /// when wired, otherwise the last locale passed to [startLesson].
  String get _effectiveLocaleName =>
      _localeNameResolver?.call() ?? _localeName;

  TutorService({
    required DatabaseService database,
    required LlmService llmService,
    required MasteryGraphService masteryService,
    required SpacedRepetitionService spacedRepetitionService,
    required String modelId,
    String? intentModelId,
    required ExerciseEvaluator exerciseEvaluator,
    required ConversationRepository conversationRepository,
    LessonRepository? lessonRepository,
    LessonRecapService? lessonRecapService,
    PlanAdherenceOrchestrator? planOrchestrator,
    VoiceService? voiceService,
    LlmAgent? llmAgent,
    LongTermMemory? longTermMemory,
    LessonFeedbackRepository? feedbackRepository,
    PlannerService? plannerService,
    PreGenerateLessonTool? preGenerateLessonTool,
    MasteryRecorder? masteryRecorder,
    LearningMethodAnalyticsService? learningAnalytics,
    TopicRepository? topicRepository,
    Clock? clock,
    VisionInterpretationService? visionInterpretationService,
    String localeName = 'en',
    String Function()? localeNameResolver,
  })  : _localeName = localeName,
        _localeNameResolver = localeNameResolver,
        _database = database,
        _llmService = llmService,
        _masteryService = masteryService,
        _spacedRepetitionService = spacedRepetitionService,
        _modelId = modelId,
        _intentModelId = intentModelId,
        _exerciseEvaluator = exerciseEvaluator,
        _conversationRepository = conversationRepository,
        _lessonRepository = lessonRepository ?? LessonRepository(),
        _lessonRecapService = lessonRecapService,
        _planOrchestrator = planOrchestrator ?? PlanAdherenceOrchestrator(),
        _voiceService = voiceService,
        _visionInterpretationService = visionInterpretationService,
        _longTermMemory = longTermMemory,
        _feedbackRepository = feedbackRepository ?? LessonFeedbackRepository(),
        _plannerService = plannerService,
        _preGenerateLessonTool = preGenerateLessonTool,
        _masteryRecorder = masteryRecorder,
        _learningAnalytics = learningAnalytics,
        _topicRepository = topicRepository ?? TopicRepository(),
        _clock = clock ?? SystemClock() {
    _lessonElapsed = ActiveElapsed(clock: _clock);
    _attachLlmAgent(llmAgent);
    _feedbackAnalyzer = FeedbackAnalyzer(_feedbackRepository);
  }

  ConversationManager? get currentManager => _currentManager;

  /// The recap service used at lesson end (see [_lessonRecapService]); exposed
  /// so provider tests can assert `lessonRecapServiceProvider` is wired in.
  LessonRecapService? get lessonRecapService => _lessonRecapService;

  List<LessonBlock>? get currentLessonBlocks => _currentLessonBlocks;

  /// Id of the lesson currently being taught, or null when none is active.
  ///
  /// Cleared by the end-of-lesson reset, so callers that need it after
  /// [endLesson] (e.g. the summary dialog's feedback widget) must capture it
  /// before ending.
  String? get currentLessonId => _currentLessonId;

  LlmAgent? get llmAgent => _llmAgent;

  set llmAgent(LlmAgent? agent) => _attachLlmAgent(agent);

  /// Stores the [LlmAgent] and, when non-null, registers a
  /// [TaskReconstructor] on its [IdleExecutor] so that post-lesson prep tasks
  /// restored from persistence (which arrive with `taskFn == null`) are
  /// re-attached to their executable closures instead of being silently
  /// drained as no-ops (Vision Next-Term §4.1/§4.2 "Prepare while I'm away").
  ///
  /// Called both from the constructor (when [LlmAgent] is injected at
  /// construction time) and from the [llmAgent] setter (when TutorScreen
  /// wires the agent after provider creation). Mirrors the IngestionProvider
  /// pattern at `bulk_ingestion_service.dart:328-349`.
  void _attachLlmAgent(LlmAgent? agent) {
    _llmAgent = agent;
    if (agent != null) {
      _registerPrepTaskReconstructor(agent);
    } else {
      _taskReconstructorDisposer?.call();
      _taskReconstructorDisposer = null;
    }
  }

  /// Builds and registers a [TaskReconstructor] on [agent]'s [IdleExecutor]
  /// that re-attaches executable closures for the three post-lesson prep task
  /// kinds encoded in each task's `payload` JSON:
  /// - `adherence_check` → [_planOrchestrator.checkAdherence]
  /// - `weak_topic_reanalysis` → [_masteryService.getWeakTopics]
  /// - `next_topic_lesson_prep` → [generateNextTopicLesson]
  ///
  /// Each task carries a `studentId` (and `subjectId` for lesson_prep) in its
  /// payload, so the reconstructed closure can re-run the same service method
  /// that originally enqueued the task — without the original `TutorSession`,
  /// which cannot survive process termination.
  void _registerPrepTaskReconstructor(LlmAgent agent) {
    // Re-attaching (constructor + every TutorScreen visit) must not grow the
    // executor's registry: release the previous registration first, and tag
    // this one with `owner: this` so the executor also replaces it on
    // re-register (issue #2214).
    _taskReconstructorDisposer?.call();
    _taskReconstructorDisposer =
        agent.idleExecutor.addTaskReconstructor((IdleTask task) {
      final payload = task.payload;
      if (payload == null) return null;

      String? kind;
      String? studentId;
      try {
        final json = jsonDecode(payload) as Map<String, dynamic>;
        kind = json['kind'] as String?;
        studentId = json['studentId'] as String?;
      } catch (e) {
        _logger.w('Failed to parse prep task payload: $payload', e);
        return null;
      }

      if (kind == null || studentId == null) return null;

      final sid = studentId;
      final orchestrator = _planOrchestrator;
      final mastery = _masteryService;

      switch (kind) {
        case 'adherence_check':
          return () => orchestrator.checkAdherence(sid);
        case 'weak_topic_reanalysis':
          return () => mastery.getWeakTopics(sid);
        case 'next_topic_lesson_prep':
          final subjectId = task.subjectId;
          if (subjectId == null) return null;
          final self = this;
          // Entity ids use the shared Uuid mechanism, not wall time: two
          // restored tasks under the same clock tick must not collide
          // (#2257 architect rework). The start time still reads the
          // injected Clock so it stays deterministic under a fake clock.
          final restoredAt = _clock.now();
          final session = TutorSession(
            id: const Uuid().v4(),
            studentId: studentId,
            subjectId: subjectId,
            topicId: '',
            topicTitle: '',
            startTime: restoredAt,
          );
          return () => IdleTask.runPrep(() => self.generateNextTopicLesson(session));
        default:
          return null;
      }
    }, owner: this);
  }

  /// Releases this service's [TaskReconstructor] registration from the
  /// [IdleExecutor] (issue #2214). Called by the owning provider when it is
  /// rebuilt or disposed; a disposed service must never reconstruct tasks.
  void dispose() {
    _taskReconstructorDisposer?.call();
    _taskReconstructorDisposer = null;
  }

  int _getDefaultDurationMinutes() {
    try {
      return SettingsService.getTeachingDurationMinutes();
    } catch (e) {
      _logger.w('Failed to read default teaching duration', e);
      return 45;
    }
  }

  Future<Result<ConversationManager>> startLesson({
    required String studentId,
    required String subjectId,
    required String topicId,
    required String topicTitle,
    int durationMinutes = 0,
    String? scheduledSessionId,
    String? openedLessonId,
    required String localeName,
  }) async {
    // A previous lesson may still be active when startLesson is called
    // again (e.g. TutorScreen retrying after an init/greeting failure).
    // Cancel its TutorSession first so it is not left `inProgress` in
    // storage as an orphan while `_currentManager` is overwritten (#1011).
    // If that cancel cannot persist, keep the old session and fail instead
    // of silently orphaning it (#1583, #2398).
    if (_currentManager != null) {
      final cancelResult = await cancelActiveSession();
      if (cancelResult.isFailure) {
        _logger.w(
          'Failed to cancel the previous tutor session before starting a '
          'new lesson',
          cancelResult.error,
        );
        return Result.failure(cancelResult.error);
      }
    }
    _flushedMissedQuestionIds.clear();
    final actualDuration = durationMinutes > 0 ? durationMinutes : _getDefaultDurationMinutes();
    final sessionId = 'tutor_${_clock.now().millisecondsSinceEpoch}';

    final session = TutorSession(
      id: sessionId,
      studentId: studentId,
      subjectId: subjectId,
      topicId: topicId,
      topicTitle: topicTitle,
      status: SessionStatus.inProgress,
      startTime: _clock.now(),
      plannedDurationMinutes: actualDuration,
    );
    // The in-progress row is the only durable trace of a running lesson: the
    // startup orphan recovery reads it, so teaching must not begin without it
    // (#4077). Retry once (the repository overwrites by id, so a retry is
    // idempotent), then fail closed like focus mode and lesson persistence.
    var initialSaveResult =
        await _database.tutorSessionRepository.saveSession(session);
    if (initialSaveResult.isFailure) {
      _logger.w(
        'Failed to persist tutor session ${session.id} at lesson start; '
        'retrying once',
        initialSaveResult.error,
      );
      initialSaveResult =
          await _database.tutorSessionRepository.saveSession(session);
    }
    if (initialSaveResult.isFailure) {
      _logger.w(
        'Failed to persist tutor session ${session.id} at lesson start',
        initialSaveResult.error,
      );
      return Result.failure(
        initialSaveResult.error ??
            'Failed to persist tutor session at lesson start',
      );
    }
    _localeName = localeName;
    _scheduledSessionId = scheduledSessionId;

    // Capture the scheduled session so startLesson can check whether a
    // pre-generated lesson is ready to consume (Vision Next-Term §4.3).
    Session? scheduledSession;
    if (scheduledSessionId != null) {
      try {
        final existingResult = await _database.sessionRepository.get(scheduledSessionId);
        if (existingResult.isSuccess && existingResult.data != null) {
          scheduledSession = existingResult.data;
          // Persist the link to the tutor session that is starting (#3662):
          // if the process dies mid-lesson, startup recovery finds the
          // booked row by tutorSessionId and can restore it to planned
          // instead of leaving it inProgress forever.
          final updatedSession = scheduledSession!.copyWith(
            status: SessionStatus.inProgress,
            tutorSessionId: session.id,
          );
          final scheduledSaveResult = await _database.sessionRepository
              .save(updatedSession.id, updatedSession);
          if (scheduledSaveResult.isFailure) {
            _logger.w(
              'Failed to update scheduled session $scheduledSessionId to inProgress',
              scheduledSaveResult.error,
            );
          }
        }
      } catch (e) {
        _logger.w('Failed to update scheduled session to inProgress', e);
      }
    }

    // Fetch the student's active syllabus goals so the tutor can switch
    // syllabi mid-lesson (agent_must_read.md §100: "Student can dynamically
    // switch syllabi"). Without these, SyllabusSwitchParser has an empty
    // title list and can never match a switch intent.
    final planResult = await _plannerService?.loadExistingPlan();
    if (planResult != null && planResult.isFailure) {
      _logger.w(
        'Failed to load existing plan for syllabus switching: ${planResult.error}',
      );
    }
    final availableSyllabi = planResult?.data?.syllabusGoals ?? [];

    // Load the persisted learning-method preference so the tutor can adapt its
    // explanation style to what has actually worked for this student
    // (agent_must_read.md §7). Null analytics (tests/offline) keeps the old
    // behaviour and injects nothing.
    final learningPreferences =
        await _loadLearningPreference(studentId);

    // late final so the overflow sink can hand evicted answers back with the
    // manager they were evicted from (the closure runs only after this
    // assignment, never during construction).
    late final ConversationManager manager;
    manager = ConversationManager(
      llmService: _llmService,
      modelId: _modelId,
      intentModelId: _intentModelId,
      sessionId: sessionId,
      studentId: studentId,
      topicTitle: topicTitle,
      subjectId: subjectId,
      topicId: topicId,
      scheduledSessionId: scheduledSessionId,
      availableSyllabi: availableSyllabi,
      plannedDurationMinutes: actualDuration,
      exerciseEvaluator: _exerciseEvaluator,
      persistenceRepo: _conversationRepository,
      clock: _clock,
      localeName: localeName,
      voiceService: _voiceService,
      visionInterpretationService: _visionInterpretationService,
      // Route live teaching turns through the AgentLoop tool-calling loop so
      // the LLM can invoke teaching tools (explain_differently, suggest_practice,
      // read_source_content, review_mistakes, …) — Vision Next-Term §3.1.
      // Sourced from the LlmAgent TutorScreen already injected via llmAgent;
      // null (no API key) keeps teaching working offline via direct chat.
      agentLoop: _llmAgent?.loop,
      learningPreferences: learningPreferences,
      // Flush answers evicted by the history cap through the lesson-end
      // write-through instead of losing them before mastery/SM-2 sees them
      // (#2572, architect redirect: capped-buffer-silent-drop).
      onExerciseBufferOverflow: (evicted, resolved) =>
          _flushExercisesPastHistoryCap(manager, session, evicted, resolved),
    );

    String? lessonPlanError;
    try {
      await manager.initialize();

      final noteResult = await _feedbackAnalyzer.buildTutorContextNote(studentId);
      noteResult.fold(
        (note) {
          if (note.isNotEmpty) manager.feedbackContext = note;
        },
        (error) => _logger.w('Failed to build tutor feedback context', error),
      );

      // Inject the student's weak topics + recent lesson history into the
      // lesson prompt so the tutor adapts to actual progress rather than only
      // the current topic (agent_must_read.md §32-45, §86-96). Both reads
      // return Result: successful-but-empty reads degrade to an empty
      // context (no recorded mastery data yet), while read failures are
      // logged in _injectMasteryContext so they stay distinguishable from
      // "no data" (#1747). Either way this never blocks lesson start.
      // Awaited so the context is set before the lesson is handed off to
      // the tutor UI.
      await _injectMasteryContext(manager, studentId, subjectId);

      // #1853: when the student opened an existing lesson (lesson detail
      // screen) and started the tutor from it, reuse that lesson instead of
      // creating a duplicate. endLesson keys the recap to _currentLessonId,
      // so the detail screen can read the recap back under the id it knows.
      Lesson? openedLesson;
      if (openedLessonId != null) {
        try {
          final lessonInit = await _lessonRepository.init();
          if (lessonInit.isFailure) {
            _logger.w('Failed to open lessons box: ${lessonInit.error}');
          } else {
            final openedResult = await _lessonRepository.get(openedLessonId);
            if (openedResult.isSuccess && openedResult.data != null) {
              openedLesson = openedResult.data;
            } else {
              _logger.w(
                'Opened lesson $openedLessonId not found; falling back to plan generation',
                openedResult.error,
              );
            }
          }
        } catch (e) {
          _logger.w('Failed to load opened lesson $openedLessonId', e);
        }
      }

      // Vision Next-Term §4.3: live lessons consume pre-built plans, blocks,
      // and knowledge — not raw reasoning from scratch. When the scheduled
      // session already carries a pre-generated lesson (lessonReady +
      // lessonIds, populated by PlannerService.scheduleLesson and
      // PreGenerateLessonTool post-lesson), reuse its stored blocks and skip
      // the live plan-generation LLM call. When no pre-generated lesson is
      // available (lessonReady false, no ids, or lesson missing), fall back
      // to live generation below.
      final preGeneratedResult = openedLesson == null && scheduledSession != null
          ? await _loadPreGeneratedLesson(scheduledSession)
          : Result<Lesson?>.success(null);
      if (preGeneratedResult.isFailure) {
        final message =
            preGeneratedResult.error ?? 'Failed to load pre-generated lesson';
        _logger.w('Pre-generated lesson load failed for scheduled session', message);
        await _rollbackFailedLessonStart(session, scheduledSessionId, StateError(message));
        return Result.failure(message);
      }
      final preGenerated = preGeneratedResult.data;

      if (openedLesson != null) {
        // Reuse the lesson the student opened: no fresh LLM call and no
        // duplicate Lesson row. Its blocks feed the tutor prompt context.
        _currentLessonId = openedLesson.id;
        _currentLessonBlocks = openedLesson.blocks;
        _currentManager = manager;
      } else if (preGenerated != null) {
        // Reuse the pre-built lesson's blocks directly — no fresh LLM call.
        _currentLessonId = preGenerated.id;
        _currentLessonBlocks = preGenerated.blocks;
        _currentManager = manager;
      } else {
        final lessonPlanResult = await manager.generateLessonPlan(
          durationMinutes: actualDuration,
        );
        // generateLessonPlan falls back to a default plan on LLM failure, so
        // a failure here means no plan could be built at all.
        if (lessonPlanResult.isFailure) {
          lessonPlanError =
              lessonPlanResult.error ?? 'Lesson plan generation failed';
        } else {
          final lessonPlan = lessonPlanResult.data!;

          final planSaveResult =
              await _database.tutorSessionRepository.saveSession(
            session.copyWith(lessonPlanJson: lessonPlan.toJsonString()),
          );
          if (planSaveResult.isFailure) {
            _logger.w(
              'Failed to persist lesson plan JSON for session ${session.id}',
              planSaveResult.error,
            );
          }

          final lessonInitResult = await _lessonRepository.init();
          if (lessonInitResult.isFailure) {
            _logger.w(
              'Failed to initialize lesson repository',
              lessonInitResult.error,
            );
            lessonPlanError =
                lessonInitResult.error ?? 'Failed to initialize lesson repository';
          }
          final lesson = Lesson(
            id: const Uuid().v4(),
            subjectId: subjectId,
            title: topicTitle,
            topicId: topicId,
            blocks: _lessonPlanToBlocks(lessonPlan, subjectId, topicId),
            difficulty: 3,
            generatedBy: GeneratedBy.ai,
            createdAt: _clock.now(),
            // Plan-built lessons are AI-generated and unreviewed until
            // validated (vision_next_term.md §4.3).
            validationStatus: ValidationStatus.pending,
          );
          final createResult = await _lessonRepository.create(lesson);
          if (createResult.isFailure) {
            _logger.w(
              'Failed to persist lesson ${lesson.id}',
              createResult.error,
            );
            lessonPlanError = createResult.error ?? 'Failed to create lesson';
          } else {
            _currentLessonId = lesson.id;
            _currentLessonBlocks = lesson.blocks;

            _currentManager = manager;
          }
        }
      }
      // Vision Next-Term §4.3: inject the active lesson blocks into the tutor
      // prompt so the LLM consumes pre-built artefacts instead of synthesising
      // the course from scratch — a sibling injection to _injectMasteryContext.
      // Both the pre-generated path (preGenerated.blocks) and the live path
      // (lesson.blocks) populate _currentLessonBlocks, so this covers both and
      // lets the tutor cite "the example from my lesson" from pre-built content.
      if (_currentLessonBlocks != null) {
        _injectLessonPlanContext(manager, _currentLessonBlocks!);
      }
    } catch (e) {
      await _rollbackFailedLessonStart(session, scheduledSessionId, e);
      return Result.failure(e.toString());
    }
    if (lessonPlanError != null) {
      // No plan could be built or the lesson could not be
      // persisted; roll the session back and return the
      // failure to the caller.
      final error = StateError(lessonPlanError);
      await _rollbackFailedLessonStart(session, scheduledSessionId, error);
      return Result.failure(lessonPlanError);
    }
    // The lesson is live from here: measure active time through the shared
    // seam until endLesson (or a lifecycle pause) stops it.
    _elapsedSessionId = session.id;
    _lessonElapsed.start();
    return Result.success(manager);
  }

  /// Active study time of the running lesson (canonical active-elapsed,
  /// pause-folded). The tutor screen drives pause/resume from the app
  /// lifecycle exactly like the focus and practice screens (#2451).
  int get lessonElapsedMinutes => _lessonElapsed.elapsed.inMinutes;

  /// True while a started lesson clock is paused (app in background).
  bool get isLessonTimerPaused =>
      _elapsedSessionId != null &&
      _lessonElapsed.hasStarted &&
      !_lessonElapsed.isRunning;

  void pauseLessonTimer() {
    if (_elapsedSessionId == null) return;
    _lessonElapsed.pause();
  }

  void resumeLessonTimer() {
    if (_elapsedSessionId == null) return;
    _lessonElapsed.resume();
  }

  Future<void> _injectMasteryContext(
    ConversationManager manager,
    String studentId,
    String subjectId,
  ) async {
    final weakResult =
        await _masteryService.getWeakTopics(studentId, subjectId: subjectId);
    if (weakResult.isFailure) {
      _logger.w(
        'Failed to load weak topics for mastery context: ${weakResult.error}',
      );
    }
    final historyResult = await getLessonHistory(studentId);
    if (historyResult.isFailure) {
      _logger.w(
        'Failed to load lesson history for mastery context: ${historyResult.error}',
      );
    }
    final context = MasteryContextBuilder().build(
      weakTopics: weakResult.data ?? [],
      recentSessions: historyResult.data ?? [],
    );
    if (context != null && context.isNotEmpty) {
      manager.masteryContext = context;
    }
  }

  /// Builds a bounded "Current lesson plan" note from the active lesson's
  /// pre-built blocks and attaches it to manager.lessonPlanContext so
  /// ConversationPromptSet.tutorMessage serialises it into the tutor system
  /// prompt (Vision Next-Term section 4.3: live lessons consume pre-built
  /// artefacts, not raw reasoning from scratch). Pure, synchronous logic
  /// delegated to LessonPlanContextBuilder; mirrors _injectMasteryContext.
  void _injectLessonPlanContext(
    ConversationManager manager,
    List<LessonBlock> blocks,
  ) {
    final context = LessonPlanContextBuilder().build(blocks: blocks);
    if (context != null && context.isNotEmpty) {
      manager.lessonPlanContext = context;
    }
  }

  /// Rolls back a failed lesson start: marks the tutor session
  /// cancelled and restores a scheduled session to planned so its
  /// slot stays bookable. Shared by the lesson-plan failure path
  /// and the catch block in [startLesson].
  Future<void> _rollbackFailedLessonStart(
    TutorSession session,
    String? scheduledSessionId,
    Object error,
  ) async {
    _logger.w('Lesson initialization failed, rolling back session', error);
    final rollbackResult = await _database.tutorSessionRepository.saveSession(
      session.copyWith(status: SessionStatus.cancelled),
    );
    if (rollbackResult.isFailure) {
      _logger.w(
        'Failed to persist cancelled status for session ${session.id} during rollback',
        rollbackResult.error,
      );
    }
    if (scheduledSessionId != null) {
      try {
        final existingResult = await _database.sessionRepository.get(scheduledSessionId);
        if (existingResult.isSuccess && existingResult.data != null) {
          final restored = existingResult.data!.copyWith(
            status: SessionStatus.planned,
            completed: false,
          );
          final restoreResult = await _database.sessionRepository
              .save(restored.id, restored);
          if (restoreResult.isFailure) {
            _logger.w(
              'Failed to restore scheduled session $scheduledSessionId after rollback',
              restoreResult.error,
            );
          }
        }
      } catch (restoreErr) {
        _logger.w('Failed to restore scheduled session after rollback', restoreErr);
      }
    }
  }

  /// Ends the active lesson and persists its outcome.
  ///
  /// Returns a failure when the final tutor-session save does not persist —
  /// otherwise the lesson would silently stay `inProgress` (and keep showing
  /// up in `getActiveSession`) while the lesson flow proceeds as if saved.
  /// On that failure no downstream completion writes run (mastery attempts,
  /// Session record, scheduled-session completion, recap/prep) and the
  /// current manager is retained, so the caller can surface the failure and
  /// retry [endLesson] instead of losing the lesson outcome or recording it
  /// twice (#1008).
  ///
  /// Overlapping calls share one in-flight run (#643): the second caller
  /// awaits the first outcome instead of persisting and recording everything
  /// again.
  Future<Result<void>> endLesson() {
    final inFlight = _endLessonInFlight;
    if (inFlight != null) return inFlight;
    final future = _endLessonOnce().whenComplete(() {
      _endLessonInFlight = null;
    });
    _endLessonInFlight = future;
    return future;
  }

  Future<Result<void>> _endLessonOnce() async {
    final manager = _currentManager;
    if (manager == null) return Result.success(null);
    // Freeze active time first so a retry after a failed save measures the
    // same lesson, not the time spent retrying.
    _lessonElapsed.pause();

    final session = manager.toSession().copyWith(
      lessonId: _currentLessonId,
    );

    final saveResult = await _saveCurrentSession(session);
    if (saveResult.isFailure) {
      _logger.w(
        'Final tutor session save failed for ${session.id}; '
        'skipping downstream completion writes and keeping the manager '
        'so the caller can retry',
        saveResult.error,
      );
      return saveResult;
    }
    // Mastery/attempt attribution scope: this final scope is the fallback for
    // answers that did not capture their own identity and for the coarse
    // session-level attempt; every exercise is attributed to the
    // syllabus/topic active when it was answered (#3307). The persisted
    // TutorSession row keeps the original lesson identity (#1651).
    // A cap flush may still be awaiting its sink: it has not trimmed yet,
    // so reading evaluatedExercises now would persist the same entries again
    // or miss entries it trims afterwards. Wait for the serialized chain
    // before attributing or writing anything (#2572).
    await manager.pendingExerciseFlush;
    final attribution = session.copyWith(
      subjectId: manager.effectiveSubjectId,
      topicId: manager.effectiveTopicId,
    );
    // Exercises already flushed mid-lesson by the history cap contributed
    // their missed ids earlier; merge them so priority review sees the whole
    // lesson, not just the last 60 answers (#2572).
    final missedQuestionIds = <String>{..._flushedMissedQuestionIds};
    // Only graded exercises move mastery. An ungraded session records none:
    // a verdict is never inferred from its accuracy (AGENTS.md, #3589).
    // The bool is kept only to gate the checkpoint clear below: a checkpoint
    // must never be dropped when nothing was recorded (#3495).
    final recordedPerExercise = await _persistAndRecordExerciseAttempts(
      attribution,
      missedQuestionIds: missedQuestionIds,
    );
    // Priority review runs for every topic this lesson wrote into, not only
    // the scope active at lesson end (#3307): an answer given before a
    // syllabus switch is persisted - and possibly missed - under its own
    // topic, so that topic's due/missed questions must be promoted too.
    final touchedTopicIds = <String>{
      attribution.topicId,
      for (final exercise in manager.evaluatedExercises)
        if (exercise.evaluable && exercise.topicId != null) exercise.topicId!,
    };
    for (final topicId in touchedTopicIds) {
      await _markTopicForPriorityReview(
        topicId,
        missedQuestionIds: missedQuestionIds,
      );
    }
    await _recordLessonActivity(session);
    await _recordLearningMethodEffectiveness(session);
    final bookedRowMerged = await _saveAsSessionModel(session);
    await _updateScheduledSession(session, bookedRowMerged: bookedRowMerged);
    await _updateLessonRecord(session);
    // The attempts above are now recorded: drop the checkpointed exercise
    // list so a copy of this row can never write them through twice (#3495).
    // Best effort - the lesson outcome is already saved.
    if (recordedPerExercise) {
      final clearedResult = await _database.tutorSessionRepository.saveSession(
        session.copyWith(evaluatedExercisesJson: '[]'),
      );
      if (clearedResult.isFailure) {
        _logger.w(
          'Failed to clear checkpointed exercises for ${session.id}',
          clearedResult.error,
        );
      }
    }
    _enqueueBackgroundTasks(session);
    await _generateAndStoreSessionSummary(session);
    await _generateAndStoreLessonRecap(session);
    _resetState();
    return saveResult;
  }

  /// Persists the live lesson's progress on its `inProgress` [TutorSession]
  /// row: the evaluated exercises and the counters they produced. A process
  /// death mid-lesson then loses nothing the student already answered, and
  /// the orphan dialog can resume the lesson (#3495).
  ///
  /// Never resurrects an ended lesson: when the stored row is gone or no
  /// longer `inProgress`, the checkpoint is a no-op. [endLesson] stays the
  /// single mastery writer - the checkpoint only carries its input.
  Future<Result<void>> checkpointSession() async {
    final manager = _currentManager;
    if (manager == null) return Result.success(null);
    final storedResult =
        await _database.tutorSessionRepository.getSession(manager.sessionId);
    if (storedResult.isFailure) {
      _logger.w(
        'Failed to read tutor session before checkpoint',
        storedResult.error,
      );
      return Result.failure(
        storedResult.error ?? 'Failed to read tutor session',
      );
    }
    final row = storedResult.data;
    if (row == null || row.status != SessionStatus.inProgress) {
      // The lesson already ended (or the row is gone): writing here would
      // resurrect it as an orphan and let endLesson record again.
      return Result.success(null);
    }
    final session = manager
        .toSession(status: SessionStatus.inProgress)
        .copyWith(lessonId: _currentLessonId ?? row.lessonId);
    final saveResult =
        await _database.tutorSessionRepository.saveSession(session);
    if (saveResult.isFailure) {
      _logger.w(
        'Failed to checkpoint tutor session ${session.id}',
        saveResult.error,
      );
      return Result.failure(
        saveResult.error ?? 'Failed to checkpoint tutor session ${session.id}',
      );
    }
    return Result.success(null);
  }

  /// Re-adopts an orphaned `inProgress` lesson after a restart (#3495).
  ///
  /// Rebuilds the conversation from the persisted messages and restores the
  /// plan, counters and exercises checkpointed by [checkpointSession], so
  /// [endLesson] still records exactly one attempt per answer the student
  /// gave before the restart. A row that is missing or no longer `inProgress`
  /// is refused - a completed lesson must never be resurrected.
  Future<Result<ConversationManager>> resumeLesson({
    required String sessionId,
    required String localeName,
  }) async {
    final existing = _currentManager;
    if (existing != null && existing.sessionId == sessionId) {
      return Result.success(existing);
    }
    if (_currentManager != null) {
      await cancelActiveSession();
    }
    _localeName = localeName;

    final sessionResult =
        await _database.tutorSessionRepository.getSession(sessionId);
    if (sessionResult.isFailure) {
      _logger.w('Failed to load tutor session $sessionId', sessionResult.error);
      return Result.failure(
        sessionResult.error ?? 'Failed to load tutor session $sessionId',
      );
    }
    final session = sessionResult.data;
    if (session == null) {
      return Result.failure('Tutor session $sessionId not found');
    }
    if (session.status != SessionStatus.inProgress) {
      _logger.w(
        'Refusing to resume tutor session $sessionId in status '
        '${session.status.name}',
      );
      return Result.failure('Tutor session $sessionId is not in progress');
    }

    final learningPreferences =
        await _loadLearningPreference(session.studentId);
    // Same syllabus context as a fresh lesson so mid-lesson syllabus
    // switching keeps working after a resume.
    final planResult = await _plannerService?.loadExistingPlan();
    if (planResult != null && planResult.isFailure) {
      _logger.w(
        'Failed to load existing plan while resuming: ${planResult.error}',
      );
    }
    final availableSyllabi = planResult?.data?.syllabusGoals ?? [];
    final manager = ConversationManager(
      llmService: _llmService,
      modelId: _modelId,
      sessionId: session.id,
      studentId: session.studentId,
      topicTitle: session.topicTitle,
      subjectId: session.subjectId,
      topicId: session.topicId,
      availableSyllabi: availableSyllabi,
      plannedDurationMinutes: session.plannedDurationMinutes,
      exerciseEvaluator: _exerciseEvaluator,
      persistenceRepo: _conversationRepository,
      clock: _clock,
      localeName: localeName,
      voiceService: _voiceService,
      visionInterpretationService: _visionInterpretationService,
      agentLoop: _llmAgent?.loop,
      learningPreferences: learningPreferences,
      sessionStartedAt: session.startTime,
    );

    try {
      // Reloads the persisted conversation messages into memory.
      await manager.initialize();
      manager.lessonPlan = LessonPlan.fromJson(session.lessonPlanJson);
      manager.restoreEvaluatedExercises(
        _decodeEvaluatedExercises(session.evaluatedExercisesJson),
      );
      manager.exerciseCount = session.questionsAsked;
      manager.correctCount = session.questionsCorrect;
      manager.totalTokensUsed = session.totalTokensUsed;
      await _injectMasteryContext(manager, session.studentId, session.subjectId);
    } catch (e) {
      _logger.w('Failed to resume tutor session $sessionId', e);
      return Result.failure(e.toString());
    }

    _currentLessonId = session.lessonId;
    _currentLessonBlocks = null;
    _scheduledSessionId = null;
    final lessonId = session.lessonId;
    if (lessonId != null) {
      try {
        await _lessonRepository.init();
        final lessonResult = await _lessonRepository.get(lessonId);
        if (lessonResult.isSuccess && lessonResult.data != null) {
          _currentLessonBlocks = lessonResult.data!.blocks;
          _injectLessonPlanContext(manager, _currentLessonBlocks!);
        }
      } catch (e) {
        _logger.w('Failed to load lesson blocks for resumed lesson', e);
      }
    }
    _currentManager = manager;
    return Result.success(manager);
  }

  /// Decodes the checkpointed exercise list, dropping entries that no longer
  /// parse so one corrupt entry cannot block the whole resume (#3495).
  List<EvaluatedExercise> _decodeEvaluatedExercises(String json) {
    if (json.isEmpty) return const [];
    try {
      final raw = jsonDecode(json);
      if (raw is! List) return const [];
      final exercises = <EvaluatedExercise>[];
      for (final entry in raw) {
        if (entry is! Map) continue;
        try {
          exercises.add(
            EvaluatedExercise.fromJson(Map<String, dynamic>.from(entry)),
          );
        } catch (e) {
          _logger.w('Skipping corrupt checkpointed exercise', e);
        }
      }
      return exercises;
    } catch (e) {
      _logger.w('Failed to decode checkpointed exercises', e);
      return const [];
    }
  }

  Future<void> _generateAndStoreLessonRecap(TutorSession session) async {
    final manager = _currentManager;
    final recapService = _lessonRecapService;
    if (manager == null || recapService == null) {
      if (recapService == null) {
        _logger.w(
          'No lesson recap service configured; skipping recap for session '
          '${session.id}',
        );
      }
      return;
    }
    try {
      final recapResult = await recapService.generateAndStoreRecap(
        session: session,
        messages: manager.messages,
        localeName: _effectiveLocaleName,
      );
      if (recapResult.isFailure) {
        _logger.w(
          'Failed to generate and store lesson recap for session ${session.id}',
          recapResult.error,
        );
      }
    } catch (e) {
      _logger.w('Failed to generate lesson recap', e);
    }
  }

  /// Loads the student's persisted [LearningPreference] for the tutor prompt.
  ///
  /// Returns null when analytics is not wired or the read fails; the lesson
  /// then starts exactly as before. Never throws.
  Future<LearningPreference?> _loadLearningPreference(String studentId) async {
    final analytics = _learningAnalytics;
    if (analytics == null) return null;
    try {
      await analytics.init();
      final result = await analytics.getPreference(studentId);
      if (result.isSuccess) return result.data;
      _logger.w('Failed to load learning preference: ${result.error}');
      return null;
    } catch (e) {
      _logger.w('Failed to load learning preference', e);
      return null;
    }
  }

  /// Records which teaching modality produced this lesson's exercise outcome
  /// so StudyKing can learn the student's most effective learning method
  /// (agent_must_read.md §7). Only lessons with at least one answered exercise
  /// carry a meaningful signal; empty lessons are skipped.
  ///
  /// The outcome is the mean graded score of the lesson's exercises rather than
  /// the pass/fail session accuracy: a visual explanation that moves a student
  /// from 0.70 to 0.85 must register as more effective, and binary accuracy
  /// would flatten both to 1.0. Falls back to session accuracy when per-exercise
  /// grades are unavailable.
  ///
  /// Public-facing behaviour is unchanged: every failure is logged with
  /// [Logger.w] and the lesson end still completes.
  Future<void> _recordLearningMethodEffectiveness(TutorSession session) async {
    final analytics = _learningAnalytics;
    final manager = _currentManager;
    if (analytics == null || manager == null) return;
    if (session.questionsAsked <= 0) return;

    final outcome = _lessonOutcomeScore(session);
    final usedSlides = manager.slidesUsed;

    try {
      final blockResult = await analytics.recordBlockTypeEngagement(
        studentId: session.studentId,
        blockType: usedSlides ? 'visual' : 'text',
        quizScore: outcome,
      );
      if (blockResult.isFailure) {
        _logger.w(
          'Failed to record learning method engagement: ${blockResult.error}',
        );
      }

      final visualResult = await analytics.recordVisualPreference(
        studentId: session.studentId,
        usedSlides: usedSlides,
        quizScore: outcome,
      );
      if (visualResult.isFailure) {
        _logger.w(
          'Failed to record visual preference: ${visualResult.error}',
        );
      }
    } catch (e) {
      _logger.w('Failed to record learning method effectiveness', e);
    }
  }

  /// Mean graded score of this lesson's evaluated exercises, clamped to 0–1.
  ///
  /// Only exercises the evaluator actually graded count: an evaluator failure
  /// is recorded with a neutral 0.5 placeholder and `evaluable: false`, and
  /// averaging that placeholder would drag the learning-method outcome toward
  /// a score the student never earned (#2183, #1010). Falls back to the binary
  /// session accuracy when no per-exercise grade exists (legacy/offline path),
  /// so the learning-method signal still records something meaningful.
  double _lessonOutcomeScore(TutorSession session) {
    final exercises = (_currentManager?.evaluatedExercises ?? const [])
        .where((exercise) => exercise.evaluable)
        .toList();
    if (exercises.isEmpty) {
      return session.accuracy.clamp(0.0, 1.0).toDouble();
    }
    final total = exercises.fold<double>(
      0.0,
      (sum, exercise) => sum + exercise.result.score,
    );
    return (total / exercises.length).clamp(0.0, 1.0).toDouble();
  }

  Future<Result<void>> _saveCurrentSession(TutorSession session) async {
    final result =
        await _database.tutorSessionRepository.saveSession(session);
    if (result.isFailure) {
      _logger.w(
        'Failed to persist final tutor session ${session.id}',
        result.error,
      );
      return Result.failure(
        result.error ?? 'Failed to save tutor session ${session.id}',
      );
    }
    return Result.success(null);
  }

  /// Only questions that are actually due — plus the exercises missed in this
  /// lesson — become priority-review targets. Rewriting every topic question
  /// (including ones scheduled weeks out, or recorded seconds ago by
  /// [_persistAndRecordExerciseAttempts] via the SM-2 engine) would discard
  /// the SM-2 schedule while leaving `srDataJson` untouched, flooding the
  /// review queue after every lesson.
  Future<void> _markTopicForPriorityReview(
    String topicId, {
    Set<String> missedQuestionIds = const {},
  }) async {
    try {
      final questionsResult =
          await _spacedRepetitionService.getTopicTimeDue(topicId);
      if (questionsResult.isFailure) {
        _logger.w(
          'Failed to load topic questions for priority review',
          questionsResult.error,
        );
        return;
      }
      final questions = questionsResult.data ?? [];
      if (questions.isEmpty) return;
      final now = _clock.now();
      final due = questions
          .where((q) =>
              SpacedRepetitionService.isDue(q.nextReview, now) ||
              missedQuestionIds.contains(q.id))
          .toList();
      if (due.isEmpty) return;
      for (final q in due) {
        final updated =
            q.copyWith(nextReview: now.subtract(const Duration(hours: 1)));
        final saveResult =
            await _database.questionRepository.save(q.id, updated);
        if (saveResult.isFailure) {
          _logger.w(
            'Failed to mark question ${q.id} for priority review',
            saveResult.error,
          );
        }
      }
    } catch (e) {
      _logger.w('Failed to mark topics for priority review', e);
    }
  }

  Future<void> _recordLessonActivity(TutorSession session) async {
    try {
      await _planOrchestrator.recordActivity(
        studentId: session.studentId,
        actualMinutes: _elapsedMinutes(session).clamp(1, 480),
        // Forwarding actualQuestions keeps tutor-session question participation
        // visible to the adherence score, matching the practice path and the
        // vision requirement that all study activities (tutoring, practice,
        // review) feed daily totals.
        actualQuestions: session.questionsAsked,
      );
    } catch (e) {
      _logger.w('Failed to record tutor session to plan adapter', e);
    }
  }

  /// Persists the lesson outcome as a Session record.
  ///
  /// Returns whether the booked planner row (when one was involved) was
  /// merged with the outcome. `false` means the outcome was saved as a
  /// standalone Session instead, so the booked row must not be completed as
  /// if the lesson had been recorded there (#3358).
  Future<bool> _saveAsSessionModel(TutorSession session) async {
    try {
      final now = _clock.now();
      final elapsedMs = _elapsedMinutes(session) * msPerMinute;
      final endTime = session.endTime ?? now;
      final tutorMetadata = TutorMetadata(
        topicTitle: session.topicTitle,
        lessonPlanJson: session.lessonPlanJson,
        confidenceRating: session.confidenceRating,
        tutorNotes: session.tutorNotes,
        topicsCovered: session.topicsCovered,
        totalMessages: session.totalMessages,
        totalTokensUsed: session.totalTokensUsed,
      );

      // One Session per lesson (#1445): when the lesson was opened from a
      // booked planner session, fold the tutor outcome into that record
      // instead of inserting a second row. Otherwise the booked row keeps its
      // wall-clock interval and `getTodayDurationMs` counts the lesson twice.
      // The booked record keeps its id (planner/reminder link);
      // `_updateScheduledSession` only completes it.
      final scheduledSessionId = _scheduledSessionId;
      if (scheduledSessionId != null) {
        final existingResult =
            await _database.sessionRepository.get(scheduledSessionId);
        final existing = existingResult.data;
        if (existing != null) {
          final merged = existing.copyWith(
            startTime: session.startTime,
            endTime: endTime,
            actualDurationMs: elapsedMs,
            questionsAnswered: session.questionsAsked,
            correctAnswers: session.questionsCorrect,
            tutorSessionId: session.id,
            tutorMetadata: tutorMetadata,
          );
          final mergeResult = await _database.sessionRepository
              .save(merged.id, merged);
          if (mergeResult.isSuccess) return true;
          _logger.w(
            'Failed to merge tutor session ${session.id} into booked '
            'session $scheduledSessionId; saving the tutor session as a '
            'standalone Session instead',
            mergeResult.error,
          );
          // Fall through to the standalone save below: a failed merge must
          // never lose the lesson outcome (#3358).
        } else {
          _logger.w(
            'Booked session $scheduledSessionId not found; saving tutor '
            'session ${session.id} as a standalone Session',
            existingResult.error,
          );
        }
      }

      final sessionToSave = Session(
        id: session.id,
        studentId: session.studentId,
        subjectId: session.subjectId,
        topicId: session.topicId,
        sourceId: session.id,
        type: SessionType.tutoring,
        startTime: session.startTime,
        endTime: endTime,
        actualDurationMs: elapsedMs,
        questionsAnswered: session.questionsAsked,
        correctAnswers: session.questionsCorrect,
        completed: session.status == SessionStatus.completed,
        tutorMetadata: tutorMetadata,
      );
      final saveAsResult = await _database.sessionRepository
          .save(sessionToSave.id, sessionToSave);
      if (saveAsResult.isFailure) {
        _logger.w(
          'Failed to save tutor session ${session.id} as Session',
          saveAsResult.error,
        );
      }
      return false;
    } catch (e) {
      _logger.w('Failed to save tutor session as Session', e);
      return false;
    }
  }

  Future<void> _updateScheduledSession(
    TutorSession session, {
    bool bookedRowMerged = true,
  }) async {
    if (_scheduledSessionId == null) return;
    if (!bookedRowMerged) {
      // The lesson outcome was not merged into the booked row (it lives in
      // the standalone Session saved by `_saveAsSessionModel`), so completing
      // the row here would mark a lesson done that holds none of its data and
      // disarm a reminder for a record that still needs reconciling (#3358).
      _logger.w(
        'Not completing booked session $_scheduledSessionId: the tutor '
        'outcome could not be merged into it; its reminder stays armed',
      );
      return;
    }
    try {
      final existingResult = await _database.sessionRepository.get(_scheduledSessionId!);
      if (existingResult.isSuccess && existingResult.data != null) {
        final existing = existingResult.data!;
        // The lesson is over: its OS reminder must not fire afterwards, and
        // the engagement scheduler must stop skipping it as "already
        // reminded". Capture the armed flag before clearing it so the OS
        // one-shot is cancelled only when it was actually scheduled (#2175).
        final hadReminder = existing.reminderScheduled;
        // `_saveAsSessionModel` already merged the lesson outcome (start/end
        // time, duration, tutor metadata) into this record (#1445); here the
        // booked row is only marked complete and its reminder disarmed.
        final completedSession = existing.copyWith(
          status: SessionStatus.completed,
          completed: true,
          reminderScheduled: false,
        );
        final completedSaveResult = await _database.sessionRepository
            .save(completedSession.id, completedSession);
        if (completedSaveResult.isFailure) {
          _logger.w(
            'Failed to mark scheduled session ${completedSession.id} completed',
            completedSaveResult.error,
          );
        }
        if (hadReminder) {
          final planner = _plannerService;
          if (planner == null) {
            _logger.w(
              'Cannot cancel OS lesson reminder for ${completedSession.id}: '
              'no PlannerService is wired',
            );
          } else {
            final cancelResult =
                await planner.cancelLessonReminderFor(completedSession.id);
            if (cancelResult.isFailure) {
              _logger.w(
                'Failed to cancel OS lesson reminder for ${completedSession.id}',
                cancelResult.error,
              );
            }
          }
        }
      }
    } catch (e) {
      _logger.w('Failed to update scheduled session to completed', e);
    }
  }

  Future<void> _updateLessonRecord(TutorSession session) async {
    if (_currentLessonId == null) return;
    try {
      final lessonResult = await _lessonRepository.get(_currentLessonId!);
      if (lessonResult.isSuccess && lessonResult.data != null) {
        final existing = lessonResult.data!;
        final notesBlock = LessonBlock(
          id: const Uuid().v4(),
          subjectId: session.subjectId,
          lessonId: _currentLessonId!,
          type: LessonBlockType.text,
          content: 'Session completed: ${session.topicTitle}\n'
              'Duration: ${_elapsedMinutes(session)} min\n'
              'Questions: ${session.questionsAsked}\n'
              'Correct: ${session.questionsCorrect}\n'
              'Tutor notes: ${session.tutorNotes ?? "N/A"}',
          order: existing.blocks.length,
        );
        final updated = existing.copyWith(
          blocks: [...existing.blocks, notesBlock],
        );
        final createResult = await _lessonRepository.create(updated);
        if (createResult.isFailure) {
          _logger.w(
            'Failed to update lesson record $_currentLessonId after tutor session',
            createResult.error,
          );
        }
      }
    } catch (e) {
      _logger.w('Failed to update lesson record after tutor session', e);
    }
  }

  void _enqueueBackgroundTasks(TutorSession session) {
    if (_llmAgent == null) return;
    _enqueueAdherenceCheck(session.studentId);
    _enqueueWeakTopicAnalysis(session.studentId);
    _enqueueNextTopicPrep(session);
  }

  void _enqueueAdherenceCheck(String studentId) {
    _llmAgent!.enqueuePrepTask(
      'Post-lesson adherence update',
      () async {
        try {
          await _planOrchestrator.checkAdherence(studentId);
          return {'success': true};
        } catch (e) {
          _logger.w('Post-lesson adherence update failed', e);
          return {'success': false, 'error': e.toString()};
        }
      },
      requiresHeavy: true,
      // Plan adherence update is off-period maintenance — attribute to the
      // generic background prep bucket so the task manager + budget reflect it.
      feature: PrepCategory.background.taskTypeKey,
      taskType: PrepCategory.background.taskTypeKey,
      // Vision Next-Term §4.1: payload carries the task kind + studentId so the
      // TaskReconstructor can rebuild this closure after a restart (closures
      // are not serialised to Hive).
      payload: jsonEncode({'kind': 'adherence_check', 'studentId': studentId}),
    ).then((result) {
      if (result.isFailure) {
        _logger.w(
          'Post-lesson adherence prep task could not be persisted: '
          '${result.error}',
        );
      }
    });
  }

  void _enqueueWeakTopicAnalysis(String studentId) {
    _llmAgent!.enqueuePrepTask(
      'Post-lesson weak topic reanalysis',
      () async {
        try {
          await _masteryService.getWeakTopics(studentId);
          return {'success': true};
        } catch (e) {
          _logger.w('Post-lesson weak topic reanalysis failed', e);
          return {'success': false, 'error': e.toString()};
        }
      },
      requiresHeavy: true,
      feature: PrepCategory.background.taskTypeKey,
      taskType: PrepCategory.background.taskTypeKey,
      // Vision Next-Term §4.1: payload carries the task kind + studentId so the
      // TaskReconstructor can rebuild this closure after a restart.
      payload: jsonEncode({'kind': 'weak_topic_reanalysis', 'studentId': studentId}),
    ).then((result) {
      if (result.isFailure) {
        _logger.w(
          'Weak-topic reanalysis prep task could not be persisted: '
          '${result.error}',
        );
      }
    });
  }

  /// Generates a pre-built lesson as an off-period prep task (Vision
  /// Next-Term §4.1: "Lesson pre-generation ahead of each scheduled lesson").
  ///
  /// The soonest upcoming scheduled tutoring session is prepared first and
  /// linked back to that [Session] (`lessonIds` + `lessonReady`), so
  /// [startLesson] consumes the artefact instead of synthesising the course
  /// live. When the student has no upcoming booking (or it is already
  /// prepared), this falls back to the student's next weak topic so ad-hoc
  /// study still gets fresh material.
  ///
  /// When [_preGenerateLessonTool] is wired, this invokes the prep tool so
  /// the lesson receives real structured blocks (slides, examples, exercises,
  /// recap) instead of a one-line placeholder. When the tool is absent, a
  /// minimal placeholder is created so the lesson list is never empty.
  @visibleForTesting
  Future<Map<String, dynamic>> generateNextTopicLesson(TutorSession session) async {
    try {
      final scheduledResult = await _prepareScheduledLesson(session);
      if (scheduledResult != null) return scheduledResult;

      final weakResult = await _masteryService.getWeakTopics(session.studentId);
      if (weakResult.isSuccess && weakResult.data!.isNotEmpty) {
        final nextTopic = weakResult.data!.first;
        final subjectId =
            nextTopic.subjectId.isNotEmpty ? nextTopic.subjectId : session.subjectId;

        // Resolve a human-readable topic title from the TopicRepository so
        // pre-generated lessons never surface with an opaque machine ID as
        // their title. Falls back to a labeled form when the topic is absent.
        final topicTitle = await _resolveTopicTitle(nextTopic.topicId, subjectId);

        if (_preGenerateLessonTool != null) {
          final result = await _preGenerateLessonTool.execute({
            'subjectId': subjectId,
            'topicId': nextTopic.topicId,
            'topicTitle': topicTitle,
            'localeName': _effectiveLocaleName,
          });
          return result;
        }

        // Fallback: minimal placeholder when the prep tool is not wired
        // (e.g. no API key). Ensures the lesson list always has content.
        // The lesson belongs to the weak topic's subject, not the session's:
        // storing it under the session subject hides it from
        // getBySubject/getBySubjectAndTopic for the topic's real subject
        // (#2573). Blocks carry the lesson's own id, not the topic id.
        final lessonId = const Uuid().v4();
        final lesson = Lesson(
          id: lessonId,
          subjectId: subjectId,
          title: topicTitle,
          topicId: nextTopic.topicId,
          blocks: [
            LessonBlock(
              id: const Uuid().v4(),
              subjectId: subjectId,
              lessonId: lessonId,
              type: LessonBlockType.text,
              content: 'Pre-generated lesson for $topicTitle. Open to start learning.',
              order: 0,
            ),
          ],
          difficulty: 3,
          generatedBy: GeneratedBy.ai,
          createdAt: _clock.now(),
          // Placeholder lesson (prep tool not wired) is gappy/unreviewed
          // content — flag for validation rather than silently trusted.
          validationStatus: ValidationStatus.pending,
        );
        final lessonInitResult = await _lessonRepository.init();
        if (lessonInitResult.isFailure) {
          _logger.w(
            'Failed to initialize lesson repository for prep',
            lessonInitResult.error,
          );
          return {
            'success': false,
            'error': lessonInitResult.error ?? 'Failed to initialize lesson repository',
          };
        }
        final createResult = await _lessonRepository.create(lesson);
        if (createResult.isFailure) {
          // Never announce a lesson id that was not persisted: the caller
          // (idle prep) would record a successful prep and startLesson would
          // then find nothing and pay for live generation again (#1582).
          _logger.w(
            'Failed to persist pre-generated lesson ${lesson.id}',
            createResult.error,
          );
          return {'success': false, 'error': createResult.error};
        }
        return {'success': true, 'lessonId': lesson.id};
      }
      return {'success': true};
    } catch (e) {
      _logger.w('Next topic lesson prep failed', e);
      return {'success': false, 'error': e.toString()};
    }
  }

  /// Prepares the student's soonest upcoming scheduled lesson and links the
  /// generated artefact to that session.
  ///
  /// Returns `null` when there is nothing schedule-shaped to do (no upcoming
  /// booking, no upcoming booking with a topicId, or no prep tool wired so
  /// real blocks cannot be built), letting the caller fall back to
  /// weak-topic prep. Returns a result map when the schedule was handled —
  /// including the already-prepared skip case, so no duplicate tokens are
  /// spent on the same lesson.
  Future<Map<String, dynamic>?> _prepareScheduledLesson(
    TutorSession fallbackSession,
  ) async {
    Session? scheduled;
    String? scheduledTopicId;
    try {
      final scheduledLessons =
          await _database.sessionRepository.getScheduledLessons(fallbackSession.studentId);
      if (scheduledLessons.isFailure) {
        _logger.w(
          'Failed to load scheduled lessons for prep',
          scheduledLessons.error,
        );
        return null;
      }
      final now = _clock.now();
      final upcoming = (scheduledLessons.data ?? [])
          .where((s) =>
              s.studentId == fallbackSession.studentId &&
              s.type == SessionType.tutoring &&
              !s.completed &&
              s.startTime.isAfter(now))
          .toList()
        ..sort((a, b) => a.startTime.compareTo(b.startTime));
      if (upcoming.isEmpty) return null;
      // Pick the first booking that can actually be prepared. A booking
      // without a topicId is skipped and the scan continues: ending prep for
      // the whole cycle on the first topic-less booking starves the later,
      // valid one (#2192). When none is eligible, fall through to the
      // weak-topic fallback in [generateNextTopicLesson].
      for (final candidate in upcoming) {
        // Already prepared ahead of time - do not pay for it twice. This is
        // the only skip that is genuinely handled.
        if (candidate.lessonReady && candidate.lessonIds.isNotEmpty) {
          _logger.d(
            'Next scheduled lesson ${candidate.id} is already prepared; skipping',
          );
          return {
            'success': true,
            'skipped': true,
            'reason': 'lesson_already_prepared',
          };
        }
        final candidateTopicId = candidate.topicId;
        if (candidateTopicId == null || candidateTopicId.isEmpty) {
          _logger.w(
            'Scheduled lesson ${candidate.id} has no topicId; skipping prep',
          );
          continue;
        }
        scheduled = candidate;
        scheduledTopicId = candidateTopicId;
        break;
      }
    } catch (e) {
      _logger.w('Failed to resolve the next scheduled lesson for prep', e);
      return null;
    }

    final topicId = scheduledTopicId;
    if (scheduled == null || topicId == null) return null;

    // Without the prep tool there are only placeholder blocks, which would
    // suppress the live lesson's default plan. Leave the booking to live
    // generation in that degraded (no API key) environment.
    final prepTool = _preGenerateLessonTool;
    if (prepTool == null) return null;

    final subjectId = (scheduled.subjectId?.isNotEmpty ?? false)
        ? scheduled.subjectId!
        : fallbackSession.subjectId;
    final scheduledTitle = scheduled.tutorMetadata?.topicTitle;
    final topicTitle = (scheduledTitle != null && scheduledTitle.isNotEmpty)
        ? scheduledTitle
        : await _resolveTopicTitle(topicId, subjectId);

    final result = await prepTool.execute({
      'subjectId': subjectId,
      'topicId': topicId,
      'topicTitle': topicTitle,
      'localeName': _effectiveLocaleName,
    });

    final lessonId = result['lessonId'];
    if (result['success'] != true || lessonId is! String || lessonId.isEmpty) {
      return result;
    }

    // The generation call above can take minutes: the student may have
    // started, finished or rescheduled the booked lesson meanwhile. Re-read
    // before linking and never save the pre-call snapshot back over a live
    // row (#4003) - the planner's linker guards the same way.
    final currentResult = await _database.sessionRepository.get(scheduled.id);
    final current = currentResult.data;
    if (currentResult.isFailure ||
        current == null ||
        current.status != SessionStatus.planned ||
        current.completed ||
        current.endTime != null) {
      _logger.w(
        'Skipping link of prepared lesson $lessonId to scheduled session '
        '${scheduled.id}: the session is no longer planned '
        '(${currentResult.error ?? current?.status.name ?? 'missing'})',
      );
      return result;
    }
    final lessonIds = [...current.lessonIds];
    if (!lessonIds.contains(lessonId)) lessonIds.add(lessonId);
    final linked = current.copyWith(
      lessonIds: lessonIds,
      lessonReady: true,
    );
    final saveResult =
        await _database.sessionRepository.save(linked.id, linked);
    if (saveResult.isFailure) {
      _logger.w(
        'Failed to link prepared lesson $lessonId to scheduled session '
        '${scheduled.id}',
        saveResult.error,
      );
      // The lesson exists but is not linked to its booking: reporting success
      // would mark the prep task done, orphan the lesson and force the next
      // run to regenerate it at full token cost. Surface the failure instead
      // and carry the orphan id in the error so the portal/retry can see it
      // (#2101).
      return {
        'success': false,
        'error': 'Failed to link prepared lesson $lessonId to scheduled '
            'session ${scheduled.id}: '
            '${saveResult.error ?? 'unknown error'}',
        'lessonId': lessonId,
      };
    }
    return result;
  }

  /// Resolves a human-readable topic title for [topicId] by looking it up in
  /// [_topicRepository]. Returns the topic's `title` when available; otherwise
  /// falls back to a labeled form (`subjectId/topicId`) so pre-generated
  /// lessons never surface with a bare machine identifier as their title.
  ///
  /// The fallback still carries the subject context so a reader can tell which
  /// syllabus the topic belongs to, rather than seeing an opaque ID alone.
  Future<String> _resolveTopicTitle(String topicId, String subjectId) async {
    try {
      final result = await _topicRepository.get(topicId);
      if (result.isSuccess &&
          result.data != null &&
          result.data!.title.isNotEmpty) {
        return result.data!.title;
      }
    } catch (e) {
      _logger.w('Failed to resolve topic title for $topicId', e);
    }
    return '$subjectId/$topicId';
  }

  void _enqueueNextTopicPrep(TutorSession session) {
    if (_llmAgent == null) return;
    _llmAgent!.enqueuePrepTask(
      'Next topic lesson prep',
      () => generateNextTopicLesson(session),
      requiresHeavy: true,
      // Lesson pre-generation is §4.1 prep work — attribute to the lesson_prep
      // budget bucket so the task manager + PrepBudgetService surface the
      // correct category (Vision Next-Term §4.1/§4.2).
      feature: PrepCategory.lessonPrep.taskTypeKey,
      taskType: PrepCategory.lessonPrep.taskTypeKey,
      // Vision §4.2: bind the task to the lesson's subject so the
      // IdleExecutor can skip prep when the student has paused that syllabus.
      subjectId: session.subjectId,
      // Pre-run estimate so the executor's prep-budget gate can check the
      // lesson_prep cap before generation starts (issue #884). Aligned
      // with PreGenerateLessonTool / planner lesson prep (8k in / 3k out).
      // (The adherence and weak-topic tasks above make no LLM calls, so
      // they correctly carry no estimate; the master switch still gates
      // them.)
      estimatedInputTokens: 8000,
      estimatedOutputTokens: 3000,
      // Vision Next-Term §4.1: payload carries the task kind + studentId so
      // the TaskReconstructor can rebuild this closure after a restart (the
      // TutorSession cannot survive process termination).
      payload: jsonEncode({
        'kind': 'next_topic_lesson_prep',
        'studentId': session.studentId,
      }),
    ).then((result) {
      if (result.isFailure) {
        _logger.w(
          'Next-topic lesson prep task could not be persisted: '
          '${result.error}',
        );
      }
    });
  }

  void _resetState() {
    // Unregister the ended lesson's session-scoped LLM listeners (#888) so
    // a disposed manager no longer receives token-usage callbacks.
    _currentManager?.dispose();
    _currentManager = null;
    _scheduledSessionId = null;
    _currentLessonId = null;
    _currentLessonBlocks = null;
    _elapsedSessionId = null;
    _lessonElapsed.reset();
    _flushedMissedQuestionIds.clear();
  }

  Future<void> _generateAndStoreSessionSummary(TutorSession session) async {
    final ltm = _longTermMemory;
    final manager = _currentManager;
    if (ltm == null || manager == null) return;
    try {
      // TutorService never initialized LongTermMemory (only MentorService did),
      // so lesson summaries were silently discarded. init() is idempotent.
      final initResult = await ltm.init();
      if (initResult.isFailure) {
        _logger.w(
          'Long-term memory init failed; skipping session summary',
          initResult.error,
        );
        return;
      }
      final messages = ConversationMemory.fromConversationMessages(
        manager.messages,
      );
      if (messages.length < 2) return;
      final summaryResult = await ltm.generateAndStoreSummary(
        llmService: _llmService,
        modelId: _modelId,
        studentId: session.studentId,
        sessionId: session.id,
        conversationMessages: messages,
        topicTitle: session.topicTitle,
        exerciseCount: session.questionsAsked,
        correctCount: session.questionsCorrect,
        confidenceRating: session.confidenceRating / 5.0,
      );
      if (summaryResult.isFailure) {
        _logger.w('Failed to generate session summary', summaryResult.error);
      }
    } catch (e) {
      _logger.w('Failed to generate session summary', e);
    }
  }

  /// Loads the pre-generated [Lesson] for a scheduled session, when one exists.
  ///
  /// The planner ([PlannerService.scheduleLesson]) and post-lesson prep
  /// ([PreGenerateLessonTool]) store a pre-built lesson ahead of the
  /// scheduled time and record its id on [Session.lessonIds] with
  /// [Session.lessonReady] true. This reads the first available lesson back
  /// from the [LessonRepository] so [startLesson] can reuse its blocks
  /// instead of synthesising a plan from scratch (Vision Next-Term §4.3).
  ///
  /// Returns [Result.success] with null when the session is not lesson-ready,
  /// has no lesson ids, or the lesson cannot be found - signalling the caller
  /// to fall back to live generation. A storage/init failure is a
  /// [Result.failure]: silently regenerating would pay for a live lesson the
  /// persisted prep was supposed to avoid (architect marker
  /// init-throws-contract).
  Future<Result<Lesson?>> _loadPreGeneratedLesson(Session scheduledSession) async {
    if (!scheduledSession.lessonReady || scheduledSession.lessonIds.isEmpty) {
      return Result.success(null);
    }
    try {
      final initResult = await _lessonRepository.init();
      if (initResult.isFailure) {
        _logger.w(
          'Failed to initialize lesson repository for pre-generated lesson',
          initResult.error,
        );
        return Result.failure(
          initResult.error ?? 'Failed to initialize lesson repository',
        );
      }
      for (final lessonId in scheduledSession.lessonIds) {
        final result = await _lessonRepository.get(lessonId);
        if (result.isSuccess && result.data != null) {
          return Result.success(result.data);
        }
      }
      _logger.w(
        'Pre-generated lesson not found for session '
        '${scheduledSession.id} (ids: ${scheduledSession.lessonIds.join(', ')})',
      );
      return Result.success(null);
    } catch (e) {
      _logger.w(
        'Failed to load pre-generated lesson for session ${scheduledSession.id}',
        e,
      );
      return Result.failure(e.toString());
    }
  }

  /// Converts a generated [LessonPlan] into persistable [LessonBlock]s without
  /// round-tripping through JSON: one block per plan section carrying its
  /// title, duration and mapped type, preceded by a goals-overview block when
  /// the plan has goals. Falls back to a placeholder only for genuinely empty
  /// plans (no goals and no sections).
  List<LessonBlock> _lessonPlanToBlocks(LessonPlan lessonPlan, String subjectId, String topicId) {
    try {
      final l10n = lookupAppLocalizations(Locale(_effectiveLocaleName));
      final blocks = <LessonBlock>[];
      if (lessonPlan.goals.isNotEmpty) {
        blocks.add(LessonBlock(
          id: const Uuid().v4(),
          subjectId: subjectId,
          lessonId: topicId,
          type: LessonBlockType.text,
          content: lessonPlan.goals.join('\n'),
          order: blocks.length,
        ));
      }
      for (final section in lessonPlan.sections) {
        blocks.add(LessonBlock(
          id: const Uuid().v4(),
          subjectId: subjectId,
          lessonId: topicId,
          type: _blockTypeForSection(section.type),
          content:
              '${section.title}\n${l10n.durationMinutes(section.durationMinutes)}',
          order: blocks.length,
          sectionTitle: section.title,
        ));
      }
      if (blocks.isEmpty) return _fallbackBlocks(subjectId, topicId);
      return blocks;
    } catch (e) {
      _logger.w('Failed to convert lesson plan to blocks', e);
      return _fallbackBlocks(subjectId, topicId);
    }
  }

  LessonBlockType _blockTypeForSection(LessonSectionType type) {
    switch (type) {
      case LessonSectionType.exercise:
        return LessonBlockType.exercise;
      case LessonSectionType.quiz:
        return LessonBlockType.quiz;
      case LessonSectionType.review:
      case LessonSectionType.summary:
        return LessonBlockType.summary;
      case LessonSectionType.explanation:
        return LessonBlockType.text;
    }
  }

  List<LessonBlock> _fallbackBlocks(String subjectId, String topicId) {
    final l10n = lookupAppLocalizations(Locale(_effectiveLocaleName));
    return [
      LessonBlock(
        id: const Uuid().v4(),
        subjectId: subjectId,
        lessonId: topicId,
        type: LessonBlockType.text,
        content: l10n.lessonPlanFallbackTitle,
        order: 0,
      ),
    ];
  }

  int _elapsedMinutes(TutorSession session) {
    // The running lesson measures canonical active elapsed time (suspended
    // time folded out). Historical/restored sessions have no live measurement
    // and fall back to the canonical study-time rule (#448, #2451): endTime
    // wins, a running row uses the injected clock, and a negative span never
    // leaks out.
    if (session.id == _elapsedSessionId && _lessonElapsed.hasStarted) {
      return _lessonElapsed.elapsed.inMinutes;
    }
    return session.durationAt(_clock.now()).inMinutes;
  }

  /// Persists every exercise answered this lesson as a question and records a
  /// real [StudentAttempt] for each through [MasteryRecorder], so in-class
  /// answers update SM-2 next review, per-question mastery, and topic mastery
  /// exactly like practice-screen answers (agent_must_read.md §14, §86-96).
  ///
  /// Exercises the evaluator could not grade ([EvaluatedExercise.evaluable]
  /// false) are skipped entirely: no bank question is created and no attempt
  /// is recorded, so an evaluator/LLM infrastructure failure never mutates
  /// SM-2 or mastery. Their neutral placeholder score still drives pacing and
  /// the in-lesson UI via the session counters.
  ///
  /// Returns true when at least one attempt was recorded, or when exercises
  /// exist but none were gradable (handled — the caller must not fall back to
  /// the legacy session-level aggregate, which would record the unevaluable
  /// answers as incorrect). False means the caller should keep the legacy
  /// session-level aggregate attempt.
  ///
  /// Question ids of missed (incorrect) gradable exercises with a persisted
  /// attempt are added to [missedQuestionIds] so the caller can route them to
  /// priority review even when the SM-2 engine scheduled them in the future.
  Future<bool> _persistAndRecordExerciseAttempts(
    TutorSession session, {
    Set<String>? missedQuestionIds,
  }) async {
    final manager = _currentManager;
    if (manager == null || manager.exerciseCount == 0) return false;

    final recorder = _masteryRecorder;
    final exercises = manager.evaluatedExercises;
    final gradable =
        exercises.where((exercise) => exercise.evaluable).toList();
    if (gradable.isEmpty) {
      // Every answered exercise failed evaluation: nothing may reach the
      // mastery pipeline, and the legacy single-question path must not run
      // either — report handled so the aggregate fallback is skipped.
      if (exercises.isNotEmpty) {
        _logger.w(
          'Skipping mastery write-through for ${exercises.length} '
          'unevaluable exercise(s) in session ${session.id}',
        );
        return true;
      }
      // Legacy path: keep at least the last exercise in the bank even when we
      // cannot record attempts for it.
      await _persistLastExerciseAsQuestion(session);
      return false;
    }
    if (recorder == null) {
      // Legacy path: keep at least the last exercise in the bank even when we
      // cannot record attempts for it.
      await _persistLastExerciseAsQuestion(session);
      return false;
    }

    var recorded = 0;
    var failed = 0;
    for (final exercise in gradable) {
      final questionId = await _persistAndRecordExerciseAttempt(
        manager,
        session,
        exercise,
      );
      if (questionId == null) {
        failed++;
        continue;
      }
      if (!exercise.isCorrect) {
        missedQuestionIds?.add(questionId);
      }
      recorded++;
    }

    if (failed > 0) {
      _logger.w(
        'Exercise attempt write-through for session ${session.id} was '
        'partial: $recorded recorded, $failed failed out of '
        '${gradable.length} gradable exercise(s)',
      );
    }

    return recorded > 0;
  }

  /// Persists one evaluated exercise as a bank question and records its
  /// [StudentAttempt] through [MasteryRecorder].
  ///
  /// Returns the created question id when both writes succeed, otherwise null;
  /// each failure is logged and skipped so one bad answer never aborts the rest
  /// of the lesson's write-through. Time spent and confidence follow the
  /// lesson-end rules (#3312): the manager-measured active interval (explicit
  /// 0 when unmeasured) and no self-report (0), never an equal share of the
  /// class hour or a score-derived confidence.
  Future<String?> _persistAndRecordExerciseAttempt(
    ConversationManager manager,
    TutorSession session,
    EvaluatedExercise exercise,
  ) async {
    final recorder = _masteryRecorder;
    if (recorder == null) return null;
    // Attribute each answer to the syllabus/topic scope it was answered in,
    // not to whatever scope is active at lesson end: a mid-lesson switch
    // must never re-attribute earlier answers (#3307).
    final exerciseSubjectId = exercise.subjectId ?? session.subjectId;
    final exerciseTopicId = exercise.topicId ?? session.topicId;
    final exerciseSession =
        exerciseSubjectId == session.subjectId &&
                exerciseTopicId == session.topicId
            ? session
            : session.copyWith(
                subjectId: exerciseSubjectId,
                topicId: exerciseTopicId,
              );
    final questionText = exercise.questionText.isNotEmpty
        ? exercise.questionText
        : _findExerciseQuestionFromMessages(manager, session.topicTitle);
    final question = _buildExerciseQuestion(
      session: exerciseSession,
      questionText: questionText,
      evalResult: exercise.result,
    );

    final createResult = await _database.questionRepository.create(question);
    if (createResult.isFailure) {
      _logger.w(
        'Failed to persist lesson exercise question ${question.id}',
        createResult.error,
      );
      return null;
    }

    // Time on the exercise itself, measured by the conversation manager
    // (#3312), not an equal share of the class hour. An unmeasured interval
    // is recorded as an explicit 0 - a missing observation, not a guess.
    final activeMs = exercise.activeDurationMs;
    final timeSpentMs = activeMs == null
        ? 0
        : activeMs.clamp(msPerMinute ~/ 60, 60 * msPerMinute).toInt();
    // Confidence is self-reported, never derived from the correctness score
    // (#3312). Teaching collects no per-attempt self-report, so 0.
    const confidence = 0;
    final attemptResult = await recorder.recordAttempt(
      studentId: session.studentId,
      questionId: question.id,
      subjectId: exerciseSubjectId,
      topicId: exerciseTopicId,
      isCorrect: exercise.isCorrect,
      timeSpentMs: timeSpentMs,
      confidence: confidence,
      userAnswer: exercise.studentAnswer,
      timestamp: exercise.evaluatedAt,
    );
    if (attemptResult.isFailure) {
      _logger.w(
        'Failed to record lesson exercise attempt for ${question.id}',
        attemptResult.error,
      );
      // The recorder needs the question to exist while it records, so the
      // question was persisted first. Compensate the failed attempt by
      // deleting it: an orphan bank question has no attempt, no SM-2 data
      // and no mastery state, and it silently drops the answer from the
      // learning record (#2109).
      final deleteResult =
          await _database.questionRepository.delete(question.id);
      if (deleteResult.isFailure) {
        _logger.w(
          'Failed to remove orphan exercise question ${question.id} after '
          'attempt failure',
          deleteResult.error,
        );
      }
      return null;
    }
    return question.id;
  }

  /// Persists exercises evicted by the manager's exercise-history cap through
  /// the same question + attempt write-through used at lesson end, so a long
  /// lesson never loses its earliest in-class answers before mastery/SM-2 sees
  /// them (#2572, architect redirect `capped-buffer-silent-drop`: a trim must
  /// never drop an unpersisted answer; logging is only the secondary signal).
  ///
  /// Each entry is added to [resolved] only once it is persisted (or skipped
  /// as unevaluable, which can never be persisted); failed writes stay
  /// unresolved so the manager keeps them buffered and retries them instead of
  /// dropping them - and entries already persisted are still reported when a
  /// later write throws, so a partial batch is not flushed twice.
  ///
  /// Unevaluable answers are skipped exactly like lesson end: an evaluator
  /// failure must never mutate mastery. Per-answer failures are logged and do
  /// not abort the rest of the batch. Missed question ids are kept so
  /// [endLesson] still routes them to priority review.
  Future<void> _flushExercisesPastHistoryCap(
    ConversationManager manager,
    TutorSession session,
    List<EvaluatedExercise> evicted,
    Set<int> resolved,
  ) async {
    if (evicted.isEmpty) return;
    if (_masteryRecorder == null) {
      _logger.w(
        'Exercise history cap evicted ${evicted.length} answer(s) in '
        'session ${session.id} but no mastery recorder is wired; they '
        'cannot be persisted',
      );
      return;
    }
    final attribution = session.copyWith(
      subjectId: manager.effectiveSubjectId,
      topicId: manager.effectiveTopicId,
    );
    var skippedUnevaluable = 0;
    for (var i = 0; i < evicted.length; i++) {
      final exercise = evicted[i];
      if (!exercise.evaluable) {
        // Never persisted by design, so it is resolved: keeping it buffered
        // would retry it forever and block the entries behind it.
        resolved.add(i);
        skippedUnevaluable++;
        continue;
      }
      final questionId = await _persistAndRecordExerciseAttempt(
        manager,
        attribution,
        exercise,
      );
      if (questionId == null) continue;
      resolved.add(i);
      if (!exercise.isCorrect) {
        _flushedMissedQuestionIds.add(questionId);
      }
    }
    if (skippedUnevaluable > 0) {
      _logger.w(
        'Exercise history cap evicted $skippedUnevaluable unevaluable '
        'answer(s) in session ${session.id}; nothing to persist',
      );
    }
  }

  /// Legacy fallback: persists only the most recent evaluated exercise.
  ///
  /// Skips exercises the evaluator could not grade so an infrastructure
  /// failure is not persisted as a bank question either.
  Future<void> _persistLastExerciseAsQuestion(TutorSession session) async {
    final manager = _currentManager;
    if (manager == null || manager.exerciseCount == 0) return;

    final exercises = manager.evaluatedExercises;
    if (exercises.isEmpty) return;
    final lastExercise = exercises.last;
    if (!lastExercise.evaluable) {
      _logger.w(
        'Skipping bank persistence for unevaluable exercise in session ${session.id}',
      );
      return;
    }

    final evalResult = manager.lastEvaluationResult;
    if (evalResult == null) return;

    final questionText = manager.capturedExerciseQuestion.isNotEmpty
        ? manager.capturedExerciseQuestion
        : _findExerciseQuestionFromMessages(manager, session.topicTitle);
    // File the question under the scope the answer was given in (#3307).
    final questionSession = session.copyWith(
      subjectId: lastExercise.subjectId ?? session.subjectId,
      topicId: lastExercise.topicId ?? session.topicId,
    );
    final question = _buildExerciseQuestion(
      session: questionSession,
      questionText: questionText,
      evalResult: evalResult,
    );

    final createResult = await _database.questionRepository.create(question);
    if (createResult.isFailure) {
      _logger.w(
        'Failed to persist last lesson exercise as question',
        createResult.error,
      );
    }
  }

  Question _buildExerciseQuestion({
    required TutorSession session,
    required String questionText,
    required EvaluationResult evalResult,
  }) {
    final now = _clock.now();
    final qId = const Uuid().v4();
    final questionType = _parseTutorQuestionType(evalResult.exerciseType);
    final options = evalResult.options ?? <String>[];

    return Question(
      id: qId,
      text: questionText,
      type: questionType,
      difficulty: _defaultQuestionDifficulty,
      subjectId: session.subjectId,
      topicId: session.topicId,
      sourceIds: ['tutor_${session.id}'],
      // A null model means "written by the student" (#3836).
      model: _modelId,
      createdAt: now,
      updatedAt: now,
      options: options,
      markscheme: evalResult.correctAnswer != null
          ? Markscheme(
              questionId: qId,
              correctAnswer: evalResult.correctAnswer!,
              explanation: evalResult.explanation,
              acceptableAnswers: [evalResult.correctAnswer!],
            )
          : null,
      explanation: evalResult.explanation,
    );
  }

  String _findExerciseQuestionFromMessages(
      ConversationManager manager, String topicTitle) {
    try {
      final messages = manager.messages;
      for (var i = messages.length - 1; i >= 0; i--) {
        final msg = messages[i];
        if (msg.role == MessageRole.tutor && msg.content.isNotEmpty) {
          return msg.content;
        }
      }
    } catch (e) {
      _logger.w('Failed to find exercise question in messages', e);
    }
    return 'Tutor exercise: $topicTitle';
  }

  QuestionType _parseTutorQuestionType(String? typeStr) {
    if (typeStr == null) return QuestionType.typedAnswer;
    for (final t in QuestionType.values) {
      if (t.name == typeStr) return t;
    }
    return QuestionType.typedAnswer;
  }

  Future<Result<List<TutorSession>>> getLessonHistory(String studentId) async {
    final result =
        await _database.tutorSessionRepository.getStudentSessions(studentId);
    if (result.isFailure) {
      _logger.w('Failed to load lesson history for $studentId', result.error);
      return Result.failure(result.error);
    }
    return Result.success(result.data ?? []);
  }

  Future<Result<List<ConversationMessage>>> getSessionMessages(
      String sessionId) async {
    final result =
        await _database.conversationRepository.getSessionMessages(sessionId);
    if (result.isFailure) {
      _logger.w('Failed to load session messages for $sessionId', result.error);
      return Result.failure(result.error);
    }
    return Result.success(result.data ?? []);
  }

  Future<Result<Map<String, dynamic>>> getStats(String studentId) async {
    final result =
        await _database.tutorSessionRepository.getSessionStats(studentId);
    if (result.isFailure) {
      _logger.w('Failed to load tutor stats for $studentId', result.error);
      return Result.failure(result.error);
    }
    return Result.success(result.data ?? {});
  }

  Future<Result<void>> saveMessage(ConversationMessage message) async {
    final result =
        await _database.conversationRepository.saveMessage(message);
    if (result.isFailure) {
      _logger.w('Failed to save conversation message', result.error);
      return Result.failure(result.error);
    }
    return Result.success(null);
  }

  /// The most recent in-progress tutor session for [studentId], if any.
  ///
  /// Student-scoped and deterministic (newest first) so resuming never picks
  /// another profile's session from the shared box (#2659).
  Future<Result<TutorSession?>> getActiveSession(String studentId) async {
    final result =
        await _database.tutorSessionRepository.getActiveSessions(studentId);
    if (result.isFailure) {
      _logger.w('Failed to load active session', result.error);
      return Result.failure(result.error);
    }
    final sessions = result.data ?? [];
    // The repository sorts newest first, but the "most recent" pick must not
    // depend on that: use the one shared latest-row rule (box order is
    // insertion order).
    return Result.success(newestBy(sessions, at: (s) => s.startTime));
  }

  /// Cancels the active tutor session and restores a booked scheduled
  /// session to `planned`.
  ///
  /// [sessionId] scopes the cancel to one lesson: when it is provided and the
  /// active manager belongs to a different session (a newer lesson may have
  /// started while an abandoned start was still resolving), nothing is
  /// cancelled (#1449).
  ///
  /// Returns a failure when the cancelled status (or the restore of the
  /// booked scheduled session) does not persist. In that case the in-memory
  /// state (manager, scheduled session, lesson) is retained so the caller can
  /// surface the error and retry, instead of dropping the only handle while
  /// the TutorSession stays `inProgress` in storage (#1583, #2398).
  Future<Result<void>> cancelActiveSession({String? sessionId}) async {
    final manager = _currentManager;
    if (manager == null) return Result.success(null);
    if (sessionId != null && manager.sessionId != sessionId) {
      _logger.i(
        'Skipping cancel of $sessionId: active session is ${manager.sessionId}',
      );
      return Result.success(null);
    }
    final session = manager.toSession();
    final cancelled = session.copyWith(
      status: SessionStatus.cancelled,
    );
    final cancelResult =
        await _database.tutorSessionRepository.saveSession(cancelled);
    if (cancelResult.isFailure) {
      _logger.w(
        'Failed to persist cancelled status for session ${session.id}; '
        'keeping the tutor state so the cancel can be retried',
        cancelResult.error,
      );
      return Result.failure(cancelResult.error);
    }

    if (_scheduledSessionId != null) {
      final scheduledId = _scheduledSessionId!;
      try {
        final existingResult =
            await _database.sessionRepository.get(scheduledId);
        if (existingResult.isFailure) {
          _logger.w(
            'Failed to load scheduled session $scheduledId for restore '
            'after discard',
            existingResult.error,
          );
          return Result.failure(existingResult.error);
        }
        final existing = existingResult.data;
        if (existing != null) {
          final restored = existing.copyWith(
            status: SessionStatus.planned,
            completed: false,
          );
          final restoreResult = await _database.sessionRepository
              .save(restored.id, restored);
          if (restoreResult.isFailure) {
            _logger.w(
              'Failed to restore scheduled session $scheduledId after '
              'discard; keeping the tutor state so the cancel can be retried',
              restoreResult.error,
            );
            return Result.failure(restoreResult.error);
          }
        }
      } catch (e) {
        _logger.w('Failed to restore scheduled session after discard', e);
        return Result.failure(e.toString());
      }
    }

    // Unregister the cancelled lesson's session-scoped LLM listeners (#888).
    _currentManager?.dispose();
    _resetState();
    return Result.success(null);
  }
}
