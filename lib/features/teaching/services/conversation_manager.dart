import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:studyking/core/utils/string_extensions.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/features/teaching/data/models/conversation_message_model.dart';
import 'package:studyking/features/teaching/data/models/tutor_session_model.dart';
import 'package:studyking/features/teaching/data/repositories/conversation_repository.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/services/llm_agent/agent_loop.dart';
import 'package:studyking/core/services/vision_interpretation_service.dart';
import 'package:studyking/core/services/voice_service.dart';
import 'package:studyking/core/constants/timeouts.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/number_format_utils.dart';
import 'package:studyking/core/data/models/learning_preference_model.dart';
import '../data/models/evaluation_result.dart';
import '../data/models/evaluated_exercise_model.dart';
import '../data/models/lesson_plan_model.dart';
import 'conversation_phase.dart';
import 'exercise_evaluator.dart';
import 'prompts/prompts.dart';
import 'syllabus_switch_parser.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';

class ConversationManager {
  final LlmService _llmService;
  final String _modelId;
  final ConversationMemory _memory;
  final String sessionId;
  final ConversationRepository? _persistenceRepo;
  final ExerciseEvaluator _exerciseEvaluator;
  final ConversationPromptSet _prompts;
  final Clock _clock;
  final VoiceService? _voiceService;

  /// Optional OCR/vision service used to read the text out of an image answer
  /// so a hand-drawn or photographed exercise response can be graded like a
  /// typed one (#2099). Null disables image-answer grading.
  final VisionInterpretationService? _visionInterpretationService;

  /// Optional AgentLoop that drives live tutoring turns through the
  /// think→act→observe tool-calling loop (Vision Next-Term §3.1). When present,
  /// [sendMessage] / [processImage] route through it so the LLM can invoke
  /// teaching tools (explain_differently, suggest_practice, read_source_content,
  /// review_mistakes, …). When absent (no API key configured), teaching
  /// degrades to a direct chat stream so it still works offline.
  final AgentLoop? _agentLoop;

  bool enableVoiceOutput = false;
  bool reduceMotion = false;

  final String studentId;
  final String topicTitle;
  final String subjectId;
  final String topicId;
  final String? scheduledSessionId;

  /// The syllabus (subject) the student is currently scoped to in the tutor.
  /// `null` means all syllabi are in scope.
  String? get currentSyllabusId => _currentSyllabusId;
  String? get currentSyllabusTitle => _currentSyllabusTitle;

  /// Effective subject context for live tutoring turns. When the student has
  /// dynamically switched syllabi mid-lesson (agent_must_read.md §100), the
  /// tutor prompt/evaluation should reflect the active syllabus so the AI
  /// actually pivots; otherwise the original lesson subject is used. The
  /// persisted [TutorSession.subjectId] keeps the original lesson identity.
  String get _effectiveSubjectContext =>
      _currentSyllabusTitle ?? _currentSyllabusId ?? subjectId;

  /// Effective topic context for live tutoring turns. When switched to another
  /// syllabus we no longer have that syllabus's topic; keep the original topic
  /// label as a continuity hint while the prompt's subject context drives the
  /// pivot.
  String get _effectiveTopicContext => topicTitle;

  /// Subject id that mastery/attempt writes made after a mid-lesson syllabus
  /// switch must be attributed to. Falls back to the lesson's original subject
  /// when no switch happened. The persisted [TutorSession] keeps the original
  /// lesson identity.
  String get effectiveSubjectId => _switchedScopeId ?? subjectId;

  /// Topic scope for mastery/attempt writes made after a switch. The switched
  /// syllabus carries no topic selection, so the syllabus itself is the topic
  /// scope: its mastery row stays separate from the topic the student left
  /// instead of polluting it. Falls back to the lesson's original topic.
  String get effectiveTopicId => _switchedScopeId ?? topicId;

  /// Stable id of the switched syllabus focus, or null while the lesson still
  /// runs on its original subject (or the switch cleared the focus).
  String? get _switchedScopeId {
    final id = _currentSyllabusId;
    if (id != null && id.isNotEmpty) return id;
    final title = _currentSyllabusTitle;
    if (title != null && title.isNotEmpty) return title;
    return null;
  }

  /// The syllabus goals TutorService injected at lesson start (Vision Next-Term
  /// §3.1: the tutor must know which syllabi are available so the student can
  /// switch mid-lesson). Exposed so behaviour can be asserted in tests.
  List<SyllabusGoal> get availableSyllabi => List.unmodifiable(_availableSyllabi);

  /// Whether live tutoring turns are routed through the AgentLoop tool-calling
  /// infrastructure. Present only when a configured LlmAgent was injected;
  /// absent (null) lets teaching fall back to a direct chat stream so it still
  /// works without an API key.
  bool get usesAgentLoop => _agentLoop != null;
  String? _currentSyllabusId;
  String? _currentSyllabusTitle;
  final List<SyllabusGoal> _availableSyllabi;
  final DateTime sessionStartTime;

  /// Duration the student requested when starting this lesson, in minutes.
  /// Drives [remainingMinutes], which is injected into every live tutor prompt
  /// so the model can pace to the class hour (agent_must_read.md §32-47,
  /// §100). Clamped/defaulted at construction so it is never negative.
  final int plannedDurationMinutes;

  /// Minutes remaining in the student-requested class hour, derived from the
  /// injected [Clock] and [sessionStartTime]. Returns 0 once the budget is
  /// spent (never negative), so the prompt can tell the tutor to close rather
  /// than continue as if time were unbounded.
  int get remainingMinutes {
    if (plannedDurationMinutes <= 0) return 0;
    final elapsed = _clock.now().difference(sessionStartTime).inMinutes;
    final remaining = plannedDurationMinutes - elapsed;
    if (remaining <= 0) return 0;
    if (remaining >= plannedDurationMinutes) return plannedDurationMinutes;
    return remaining;
  }

  final LearningPreference? learningPreferences;

  /// Optional note built from the student's past lesson-quality feedback,
  /// injected into the tutor system prompt so the tutor can adapt its style.
  String? feedbackContext;

  /// Optional note built from the student's weak topics and recent lesson
  /// history, injected into the tutor system prompt so the tutor adapts to the
  /// learner's actual progress (agent_must_read.md §32-45: adapt to
  /// understanding; §86-96: progress feeds teaching). Null/empty means the
  /// student has no recorded mastery data yet, so nothing is injected.
  String? masteryContext;

  /// Optional note built from the active lesson's pre-built blocks
  /// (examples, exercises, analogies, …) and injected into the tutor system
  /// prompt so the live tutor reads prepared artefacts instead of
  /// synthesising the course from scratch (docs/vision_next_term.md §4.3).
  /// Null/empty means no pre-built lesson is loaded, so nothing is injected.
  String? lessonPlanContext;

  ConversationPhase phase = ConversationPhase.greeting;
  int exerciseCount = 0;
  int correctCount = 0;
  int _consecutiveIncorrect = 0;

  /// Number of consecutive incorrect answers in the current exercise streak.
  /// Exposed so behaviour (confusion detection, §4.1 prep triggers) can be
  /// asserted in tests without reaching into private state.
  int get consecutiveIncorrectCount => _consecutiveIncorrect;

  /// Consecutive free-text confusion signals ("I don't get it", "I'm confused",
  /// ...) expressed by the student during a teaching/feedback turn, independent
  /// of exercise-answer correctness. Combined with [_consecutiveIncorrect] so
  /// the confusion-adaptation directive (prompts.dart:89-92) fires for both
  /// pathways — realising agent_must_read.md §36 ("adapt explanations to student
  /// understanding") for the free-text confused-student journey
  /// (dry-run-test/scenario_confused_student_fractions.md Step 1).
  int _consecutiveConfusionSignals = 0;

  /// Number of consecutive free-text confusion signals in the current streak,
  /// exposed for assertion in tests without reaching into private state. Resets
  /// to zero when the student indicates understanding.
  int get confusionSignalCount => _consecutiveConfusionSignals;

  int _adaptiveReviewExchanges = 0;
  double adaptivePace = 1.0;
  LessonPlan? lessonPlan;
  EvaluationResult? lastEvaluationResult;
  String _lastExerciseQuestion = '';

  /// Every exercise answered this lesson, oldest first, bounded by
  /// [_maxRecordedExercises]. Lesson end persists one question + one
  /// `StudentAttempt` per entry so in-class mistakes feed mastery, spaced
  /// repetition, and adaptive practice instead of vanishing
  /// (agent_must_read.md §14, §86-96).
  final List<EvaluatedExercise> _evaluatedExercises = [];

  /// Hard cap so a very long lesson cannot grow this list without bound; the
  /// oldest entries are dropped first. Well above a realistic lesson's
  /// exercise count (one every few minutes for a 90-minute class).
  static const int _maxRecordedExercises = 60;

  /// Snapshot of the exercises answered this lesson (oldest first).
  List<EvaluatedExercise> get evaluatedExercises =>
      List<EvaluatedExercise>.unmodifiable(_evaluatedExercises);

  /// Whether the student opened the visual slide deck at any point in this
  /// lesson. Lesson end pairs this with exercise accuracy to record whether
  /// visual or textual explanations work better for the student
  /// (agent_must_read.md §7 "what learning methods work best for them").
  bool slidesUsed = false;

  /// Marks the visual slide deck as used for this lesson.
  void markSlidesUsed() {
    slidesUsed = true;
  }

  bool _pendingExerciseQuestionCapture = false;
  String localeName;
  int totalTokensUsed = 0;

  /// Set by [requestStop] while a live turn is streaming. The turn loop checks
  /// it after each chunk (and the cancellable wrapper closes the inner stream
  /// immediately) so the student can interrupt an explanation
  /// (agent_must_read.md §25-30: "interrupt explanations").
  bool _stopRequested = false;

  /// Cancels the inner LLM/AgentLoop stream for the turn currently in flight.
  /// Null between turns. Set by [_cancellableTurn].
  Future<void> Function()? _cancelActiveTurn;

  ConversationManager({
    required LlmService llmService,
    required String modelId,
    required this.sessionId,
    required this.studentId,
    required this.topicTitle,
    required this.subjectId,
    required this.topicId,
    this.scheduledSessionId,
    List<SyllabusGoal> availableSyllabi = const [],
    this.plannedDurationMinutes = Timeouts.defaultLessonDurationMinutes,
    required ExerciseEvaluator exerciseEvaluator,
    ConversationRepository? persistenceRepo,
    ConversationPromptSet? prompts,
    Clock? clock,
    required this.localeName,
    VoiceService? voiceService,
    VisionInterpretationService? visionInterpretationService,
    this.learningPreferences,
    AgentLoop? agentLoop,
  })  : _llmService = llmService,
        _modelId = modelId,
        _persistenceRepo = persistenceRepo,
        _exerciseEvaluator = exerciseEvaluator,
        _prompts = prompts ?? ConversationPromptSet(localeName: localeName),
        _clock = clock ?? SystemClock(),
        _voiceService = voiceService,
        _visionInterpretationService = visionInterpretationService,
        _agentLoop = agentLoop,
        sessionStartTime = (clock ?? SystemClock()).now(),
        _availableSyllabi = availableSyllabi,
        _memory = ConversationMemory(
          maxTurns: 30,
          sessionId: sessionId,
          repository: persistenceRepo,
          summarizer: (messages) => _summarizeMessages(messages, llmService, modelId),
        ) {
    // Wire the LLM service's token-usage callback so this session's
    // totalTokensUsed reflects actual API-returned counts (input + output)
    // rather than the previous chars/4 heuristic. The callback is invoked
    // from LlmService._recordCompletion on every completed LLM call —
    // streaming and non-streaming — so removing the per-line
    // `totalTokensUsed += content.length ~/ 4` increments below is safe.
    // (Vision Next-Term thesis §0: students must see where tokens go.)
    _llmService.onTokenUsage = (inputTokens, outputTokens, model) {
      totalTokensUsed += inputTokens + outputTokens;
    };
  }

  List<ConversationMessage> get messages => _memory.getHistory();
  String get capturedExerciseQuestion => _lastExerciseQuestion;

  static final Logger _logger = const Logger('ConversationManager');

  static const double _masteryThreshold = 0.7;
  static const double _struggleThreshold = 0.3;
  static const double _paceIncrement = 0.15;

  /// Step applied when the student explicitly asks to slow down / speed up.
  /// Larger than [_paceIncrement] so one clear request immediately crosses the
  /// prompt's 0.8 / 1.2 thresholds instead of needing two turns
  /// (agent_must_read.md §28-45 "interrupt explanations… adapt").
  static const double _explicitPaceStep = 0.3;
  static const double _maxPace = 1.5;
  static const double _minPace = 0.5;
  static const double _defaultConfidence = 0.5;
  static const double _chunkSizeFast = 10;
  static const int _chunkSizeNormal = 5;
  static const int _chunkSizeSlow = 3;
  static const double _paceFastThreshold = 1.2;
  static const double _paceSlowThreshold = 0.8;

  Future<void> initialize() async {
    phase = ConversationPhase.greeting;
    await _loadPersistedMessages();
  }

  Future<void> _loadPersistedMessages() async {
    if (_persistenceRepo == null) return;
    try {
      await _memory.loadFromRepository();
    } catch (e) {
      _logger.w('Failed to load persisted messages', e);
    }
  }

  Future<Result<LessonPlan>> generateLessonPlan({
    required int durationMinutes,
  }) async {
    final entry = _prompts.lessonPlan(
      subjectId: subjectId,
      topicTitle: topicTitle,
      durationMinutes: durationMinutes,
    );

    final result = await _llmService.chat(
      message: entry.userPrompt,
      modelId: _modelId,
      systemPrompt: entry.systemPrompt,
      feature: 'teaching_lesson_plan',
      sessionId: sessionId,
    );

    Future<Result<LessonPlan>> buildDefaultPlan() async {
      final l10n = lookupAppLocalizations(Locale(localeName));
      final plan = LessonPlan.defaultPlan(
        durationMinutes,
        goal: l10n.defaultLessonGoal,
        introTitle: l10n.sectionIntroduction,
        mainTitle: l10n.sectionMainContent,
        practiceTitle: l10n.sectionPractice,
        checkpointStarted: l10n.checkpointStarted,
        checkpointCovered: l10n.checkpointTopicCovered,
        checkpointCompleted: l10n.checkpointPracticeCompleted,
      );
      lessonPlan = plan;
      return Result.success(plan);
    }

    if (result.isFailure) {
      return buildDefaultPlan();
    }
    final response = result.data!;

    final plan = LessonPlan.fromJson(response);
    if (plan != null) {
      lessonPlan = plan;
      return Result.success(plan);
    }
    return buildDefaultPlan();
  }

  /// Ends the tutor turn currently streaming, keeping whatever text has
  /// already arrived. The partial assistant message is persisted by
  /// [sendMessage] / [processImage] when their loop exits, so the transcript
  /// stays honest and the student can immediately send a clarification
  /// (agent_must_read.md §25-30: "interrupt explanations", "ask follow-up
  /// questions"). Safe to call when no turn is active.
  void requestStop() {
    if (_stopRequested) return;
    _stopRequested = true;
    _voiceService?.stopSpeaking();
    final cancel = _cancelActiveTurn;
    _cancelActiveTurn = null;
    if (cancel != null) {
      unawaited(cancel());
    }
    _logger.d('Student interrupted the current tutor turn');
  }

  /// Sends a student message through a tutor turn.
  ///
  /// [isRetry] must be true only when re-running a turn whose stream failed:
  /// that attempt already persisted the student message and graded any
  /// pending exercise answer, so the retry just regenerates the tutor reply
  /// instead of duplicating the persisted message and the evaluation (#2251).
  Stream<String> sendMessage(String content, {bool isRetry = false}) async* {
    _stopRequested = false;
    if (phase == ConversationPhase.greeting) {
      _logTransition(phase, ConversationPhase.teaching, 'initial greeting');
      phase = ConversationPhase.teaching;
    }

    final switchResult = SyllabusSwitchParser.parse(
      content,
      availableTitles: _availableSyllabi.map((g) => g.subjectTitle).toList(),
    );
    if (switchResult.matched) {
      { final memResult = await _memory.addUserMessage(content); if (memResult.isFailure) _logger.w('Failed to persist message: ${memResult.error}'); }
      final l10n = lookupAppLocalizations(Locale(localeName));
      if (switchResult.syllabusTitle == null) {
        _currentSyllabusId = null;
        _currentSyllabusTitle = null;
        { final memResult = await _memory.addAssistantMessage(l10n.tutorSyllabusSwitchedAll); if (memResult.isFailure) _logger.w('Failed to persist message: ${memResult.error}'); }
        yield l10n.tutorSyllabusSwitchedAll;
      } else {
        final goal = _availableSyllabi.firstWhere(
          (g) => g.subjectTitle.normalized == switchResult.syllabusTitle!.normalized,
          orElse: () => SyllabusGoal(subjectId: '', subjectTitle: switchResult.syllabusTitle!),
        );
        _currentSyllabusId = goal.subjectId;
        _currentSyllabusTitle = goal.subjectTitle;
        final ack = l10n.tutorSyllabusSwitched(goal.subjectTitle);
        { final memResult = await _memory.addAssistantMessage(ack); if (memResult.isFailure) _logger.w('Failed to persist message: ${memResult.error}'); }
        yield ack;
      }
      return;
    }

    // Captured before any evaluation below mutates [phase] (#862): a turn
    // that STARTED in the exercise phase is an exercise ANSWER, so keyword
    // detection must not run on its text afterwards.
    final beganInExercisePhase = phase == ConversationPhase.exercise;
    // Phase this turn started from. Restored when a stopped/failed exercise
    // REQUEST never captured its question (#1446), so the tutor does not stay
    // in the exercise phase and grade the next chat message as an answer.
    final phaseAtTurnStart = phase;

    { final memResult = await _memory.addUserMessage(content); if (memResult.isFailure) _logger.w('Failed to persist message: ${memResult.error}'); }

    // Whether this turn's student message was graded as an exercise answer
    // (in the exercise phase or via a pending-question re-entry). A confusion
    // phrase inside an answer must not double-count with its score (#1453).
    var evaluatedAsAnswer = false;

    if (phase == ConversationPhase.exercise) {
      evaluatedAsAnswer = true;
      final result = await _evaluateExerciseResponse(content);
      await _persistEvaluationResult(result);
    } else if (phase == ConversationPhase.feedback) {
      final lower = content.normalized;
      final isUnderstandingSignal =
          _getContinueKeywords().any((k) => lower.contains(k));
      final isConfusionSignal =
          _getConfusionKeywords().any((k) => lower.contains(k));
      // While an exercise question is still pending, a further student
      // answer (not a continue/confusion signal, and not a request for a
      // new exercise) is another exercise answer: evaluate it against the
      // pending question instead of treating it as plain chat, so every
      // answer in the exercise block is recorded for lesson-end mastery/SM-2.
      // The pending question is cleared only when the student signals
      // understanding/continuation.
      if (_lastExerciseQuestion.isNotEmpty &&
          !isUnderstandingSignal &&
          !isConfusionSignal &&
          !_isExerciseRequest(content)) {
        _logTransition(
          phase,
          ConversationPhase.exercise,
          'pending exercise question re-entry',
        );
        phase = ConversationPhase.exercise;
        evaluatedAsAnswer = true;
        final result = await _evaluateExerciseResponse(content);
        await _persistEvaluationResult(result);
      } else {
        if (isUnderstandingSignal && !isConfusionSignal) {
          _lastExerciseQuestion = '';
        }
        if (_consecutiveIncorrect >= 2) {
          // #1452: a fresh adaptive-review block starts here. Resetting on
          // entry (not only on the branch's exits) keeps the full exchange
          // budget even when the previous block was left via an exercise
          // request / posed-exercise override.
          _adaptiveReviewExchanges = 0;
          _logTransition(phase, ConversationPhase.adaptiveReview, 'consecutive incorrect >= 2');
          phase = ConversationPhase.adaptiveReview;
        } else {
          _logTransition(phase, ConversationPhase.teaching, 'student answered correctly');
          phase = ConversationPhase.teaching;
        }
      }
    } else if (phase == ConversationPhase.adaptiveReview) {
      _adaptiveReviewExchanges++;
      final lower = content.normalized;
      final isUnderstandingSignal =
          _getContinueKeywords().any((k) => lower.contains(k));
      final isConfusionSignal =
          _getConfusionKeywords().any((k) => lower.contains(k));
      // #1451: a pending exercise question answered during adaptive review is
      // graded exactly like in the feedback branch. Leaving [phase] at
      // adaptiveReview while evaluating also makes the 'correct in adaptive
      // review' success branch reachable instead of dead code.
      if (_lastExerciseQuestion.isNotEmpty &&
          !isUnderstandingSignal &&
          !isConfusionSignal &&
          !_isExerciseRequest(content)) {
        evaluatedAsAnswer = true;
        final result = await _evaluateExerciseResponse(content);
        await _persistEvaluationResult(result);
      } else {
        if (isUnderstandingSignal) {
          _logTransition(phase, ConversationPhase.teaching, 'student indicates understanding');
          phase = ConversationPhase.teaching;
          _adaptiveReviewExchanges = 0;
        } else if (_adaptiveReviewExchanges >= 3) {
          _logTransition(phase, ConversationPhase.teaching, 'max adaptive review exchanges reached');
          phase = ConversationPhase.teaching;
          _adaptiveReviewExchanges = 0;
        }
        _consecutiveIncorrect = 0;
        _consecutiveConfusionSignals = 0;
      }
    }

    // Detect exercise requests BEFORE building the prompt so that:
    // (1) the request turn itself streams under the exercise-phase
    //     prompt, and (2) the capture block below runs with the flag
    //     already set, storing the generated exercise question (not the
    //     follow-up teaching reply) in _lastExerciseQuestion.
    //
    // Skipped when the turn began in the exercise phase (#862): that turn
    // was an answer to the pending exercise (already evaluated above), so
    // a keyword inside the answer text (e.g. "I practiced this before")
    // must not re-enter the exercise phase or overwrite
    // [_lastExerciseQuestion] with the tutor's feedback reply. Explicit
    // exercise requests from teaching/adaptiveReview/feedback turns still
    // run detection below as before.
    if (!beganInExercisePhase) {
      _detectExerciseRequest(content);
    }
    // #1453: a graded answer already drives the confusion directive through
    // its score; counting a confusion phrase inside it as well would
    // double-count the same turn.
    if (!evaluatedAsAnswer) {
      _updateConfusionSignal(content);
    }
    final paceFeedback = _updatePaceFeedback(content);

    final buffer = StringBuffer();
    var emittedLength = 0;
    final entry = _prompts.tutorMessage(
      subjectId: _effectiveSubjectContext,
      topicTitle: _effectiveTopicContext,
      adaptivePace: adaptivePace,
      phase: phase,
      scheduledSessionId: scheduledSessionId,
      learningPreferences: learningPreferences,
      feedbackContext: feedbackContext,
      confusionCount: max(_consecutiveIncorrect, _consecutiveConfusionSignals),
      masteryContext: masteryContext,
      lessonPlanContext: lessonPlanContext,
      paceFeedback: paceFeedback,
      remainingMinutes: remainingMinutes,
      totalMinutes: plannedDurationMinutes,
    );

    // A [StreamIterator] (rather than `await for`) lets [requestStop] cancel
    // the in-flight LLM/AgentLoop stream immediately, instead of waiting for
    // the next chunk to arrive (agent_must_read.md §25-30: "interrupt
    // explanations").
    final iterator = StreamIterator<String>(_turnStream(
      userMessage: content,
      systemPrompt: '${entry.systemPrompt}\n\n${entry.userPrompt}',
      // Live tutoring turns must be attributable in the LLM task-manager
      // portal (Vision Next-Term §0 thesis: students steer where tokens go).
      // 'teaching' maps to LlmTaskType.tutor via LlmTaskType.fromFeature.
      feature: 'teaching',
    ));
    _cancelActiveTurn = iterator.cancel;
    try {
      while (await iterator.moveNext()) {
        final chunk = iterator.current;
        buffer.write(chunk);
        final streamed = buffer.toString();
        if (streamed.length > emittedLength) {
          // Yield only the not-yet-emitted tail so consumers that append
          // chunks (e.g. TutorScreen) render each byte exactly once.
          yield* _buildAdaptiveChunks(streamed.substring(emittedLength));
          emittedLength = streamed.length;
        }
        // Fallback for a stop that raced stream cancellation: stop on the
        // next chunk even if cancellation was not observed.
        if (_stopRequested) break;
      }
    } catch (e) {
      final partialContent = buffer.toString();
      if (partialContent.isNotEmpty) {
        { final memResult = await _memory.addAssistantMessage(partialContent); if (memResult.isFailure) _logger.w('Failed to persist message: ${memResult.error}'); }
      }
      _cancelActiveTurn = null;
      _stopRequested = false;
      // #1446: a failed exercise-request turn never captured its question, so
      // return to the phase the turn started from instead of leaving the
      // tutor in exercise phase to grade the next chat message.
      if (_pendingExerciseQuestionCapture) {
        _pendingExerciseQuestionCapture = false;
        phase = phaseAtTurnStart;
      }
      rethrow;
    } finally {
      _cancelActiveTurn = null;
      // If the consumer cancelled this generator (e.g. the lesson route was
      // popped mid-stream), tear the provider stream down instead of leaving
      // it running. Idempotent after a normal completion or a student stop.
      unawaited(iterator.cancel());
    }

    final stopped = _stopRequested;
    _cancelActiveTurn = null;
    _stopRequested = false;
    final assistantContent = buffer.toString();
    if (assistantContent.isNotEmpty) {
      { final memResult = await _memory.addAssistantMessage(assistantContent); if (memResult.isFailure) _logger.w('Failed to persist message: ${memResult.error}'); }
    }

    if (stopped) {
      // Do not treat an interrupted exercise-request turn as the generated
      // question, and do not speak the truncated reply. The partial text is
      // already persisted above so the student sees where the tutor stopped.
      // #1446: restore the pre-request phase as well, otherwise the next
      // ordinary message is graded against an empty/stale question.
      if (_pendingExerciseQuestionCapture) {
        _pendingExerciseQuestionCapture = false;
        phase = phaseAtTurnStart;
      }
      _logger.d(
        'Tutor turn stopped by student after ${assistantContent.length} chars',
      );
      return;
    }

    if (_pendingExerciseQuestionCapture) {
      _lastExerciseQuestion = assistantContent;
      _pendingExerciseQuestionCapture = false;
    } else if (phase != ConversationPhase.closing &&
        _assistantReplyPosesExercise(assistantContent)) {
      // #1007: the tutor posed an exercise inline during a normal lesson
      // turn (the student never typed an exercise keyword). Enter the
      // exercise phase and capture the reply as the pending question so
      // the student's next message is graded against it — otherwise
      // exerciseCount/mastery never move in the normal lesson flow.
      _logTransition(
        phase,
        ConversationPhase.exercise,
        'tutor-posed inline exercise detected in assistant reply',
      );
      phase = ConversationPhase.exercise;
      _lastExerciseQuestion = assistantContent;
    }

    if (enableVoiceOutput) {
      _speakResponse(assistantContent);
    }
  }

  /// Runs the pre-stream half of a tutor turn for [content]: persists the
  /// student message, grades a pending exercise answer, and updates the
  /// phase, confusion and adaptive-pace signals.
  ///
  /// Returns the pace directive to inject into this turn's prompt. A retry of
  /// a failed turn skips this entirely, because the failed attempt already ran
  /// it: re-running would persist the same message twice and append a second
  /// `EvaluatedExercise` (plus a second mastery/SM-2 attempt) for one answer
  /// (#2251).
  Future<PaceFeedback?> _beginTurn(String content) async {
    // Captured before any evaluation below mutates [phase] (#862): a turn
    // that STARTED in the exercise phase is an exercise ANSWER, so keyword
    // detection must not run on its text afterwards.
    final beganInExercisePhase = phase == ConversationPhase.exercise;

    { final memResult = await _memory.addUserMessage(content); if (memResult.isFailure) _logger.w('Failed to persist message: ${memResult.error}'); }

    if (phase == ConversationPhase.exercise) {
      final result = await _evaluateExerciseResponse(content);
      await _persistEvaluationResult(result);
    } else if (phase == ConversationPhase.feedback) {
      final lower = content.normalized;
      final isUnderstandingSignal =
          _getContinueKeywords().any((k) => lower.contains(k));
      final isConfusionSignal =
          _getConfusionKeywords().any((k) => lower.contains(k));
      // While an exercise question is still pending, a further student
      // answer (not a continue/confusion signal, and not a request for a
      // new exercise) is another exercise answer: evaluate it against the
      // pending question instead of treating it as plain chat, so every
      // answer in the exercise block is recorded for lesson-end mastery/SM-2.
      // The pending question is cleared only when the student signals
      // understanding/continuation.
      if (_lastExerciseQuestion.isNotEmpty &&
          !isUnderstandingSignal &&
          !isConfusionSignal &&
          !_isExerciseRequest(content)) {
        _logTransition(
          phase,
          ConversationPhase.exercise,
          'pending exercise question re-entry',
        );
        phase = ConversationPhase.exercise;
        final result = await _evaluateExerciseResponse(content);
        await _persistEvaluationResult(result);
      } else {
        if (isUnderstandingSignal && !isConfusionSignal) {
          _lastExerciseQuestion = '';
        }
        if (_consecutiveIncorrect >= 2) {
          _logTransition(phase, ConversationPhase.adaptiveReview, 'consecutive incorrect >= 2');
          phase = ConversationPhase.adaptiveReview;
        } else {
          _logTransition(phase, ConversationPhase.teaching, 'student answered correctly');
          phase = ConversationPhase.teaching;
        }
      }
    } else if (phase == ConversationPhase.adaptiveReview) {
      _adaptiveReviewExchanges++;
      final lower = content.normalized;
      final continueKeywords = _getContinueKeywords();
      if (continueKeywords.any((k) => lower.contains(k))) {
        _logTransition(phase, ConversationPhase.teaching, 'student indicates understanding');
        phase = ConversationPhase.teaching;
        _adaptiveReviewExchanges = 0;
      } else if (_adaptiveReviewExchanges >= 3) {
        _logTransition(phase, ConversationPhase.teaching, 'max adaptive review exchanges reached');
        phase = ConversationPhase.teaching;
        _adaptiveReviewExchanges = 0;
      }
      _consecutiveIncorrect = 0;
      _consecutiveConfusionSignals = 0;
    }

    // Detect exercise requests BEFORE building the prompt so that:
    // (1) the request turn itself streams under the exercise-phase
    //     prompt, and (2) the capture block below runs with the flag
    //     already set, storing the generated exercise question (not the
    //     follow-up teaching reply) in _lastExerciseQuestion.
    //
    // Skipped when the turn began in the exercise phase (#862): that turn
    // was an answer to the pending exercise (already evaluated above), so
    // a keyword inside the answer text (e.g. "I practiced this before")
    // must not re-enter the exercise phase or overwrite
    // [_lastExerciseQuestion] with the tutor's feedback reply. Explicit
    // exercise requests from teaching/adaptiveReview/feedback turns still
    // run detection below as before.
    if (!beganInExercisePhase) {
      _detectExerciseRequest(content);
    }
    _updateConfusionSignal(content);
    return _updatePaceFeedback(content);
  }

  Future<void> _speakResponse(String text) async {
    final vs = _voiceService;
    if (enableVoiceOutput && vs != null && text.isNotEmpty) {
      await vs.speak(text, localeName: localeName);
    }
  }

  Stream<String> processImage(String base64Image) async* {
    _stopRequested = false;
    { final memResult = await _memory.addUserMessage('[Image submitted for analysis]'); if (memResult.isFailure) _logger.w('Failed to persist message: ${memResult.error}'); }

    if (phase == ConversationPhase.greeting) {
      _logTransition(phase, ConversationPhase.teaching, 'image submitted during greeting');
      phase = ConversationPhase.teaching;
    }

    final imageData = 'data:image/jpeg;base64,$base64Image';
    final l10n = lookupAppLocalizations(Locale(localeName));
    // The image travels as a real multimodal content part (#2427); the text
    // prompt must not embed the base64 payload. The localized template keeps
    // its (now empty) placeholder so no l10n regeneration is needed.
    final message = l10n.tutorImageAnalysisUserPrompt('').trim();

    final buffer = StringBuffer();
    // If the student dynamically switched syllabi mid-lesson, make the image
    // analysis prompt aware so the tutor responds in the active syllabus
    // context (agent_must_read.md §100).
    final baseImageSystemPrompt = _currentSyllabusTitle != null
        ? '${l10n.tutorImageAnalysisSystemPrompt}\n\nActive syllabus focus: $_effectiveSubjectContext (student switched during this lesson).'
        : l10n.tutorImageAnalysisSystemPrompt;
    // Image analysis is a live tutoring turn too: carry the same class-hour
    // budget as text turns so the tutor does not spend the last minutes
    // explaining a long handwritten answer instead of wrapping up
    // (agent_must_read.md §32-47).
    final imageSystemPrompt = plannedDurationMinutes > 0
        ? '$baseImageSystemPrompt\n\n${_prompts.timeBudgetDirective(
            remainingMinutes: remainingMinutes,
            totalMinutes: plannedDurationMinutes,
          )}'
        : baseImageSystemPrompt;
    try {
      // Image analysis is live visual tutoring; attribute its tokens under the
      // tutor task type so the LLM task-manager portal reflects visual-tutoring
      // spend (Vision Next-Term §0 thesis: students steer where tokens go).
      // 'teaching_image_analysis' maps to LlmTaskType.tutor via
      // LlmTaskType.fromFeature('teaching'), instead of leaking into 'unknown'.
      await for (final chunk in _cancellableTurn(_turnStream(
        userMessage: message,
        systemPrompt: imageSystemPrompt,
        feature: 'teaching_image_analysis',
        imageDataUrl: imageData,
      ))) {
        buffer.write(chunk);
        if (buffer.length > 0) {
          yield chunk;
        }
        if (_stopRequested) break;
      }
    } catch (e) {
      final partialContent = buffer.toString();
      if (partialContent.isNotEmpty) {
        { final memResult = await _memory.addAssistantMessage(partialContent); if (memResult.isFailure) _logger.w('Failed to persist message: ${memResult.error}'); }
      }
      _cancelActiveTurn = null;
      _stopRequested = false;
      rethrow;
    }

    final stopped = _stopRequested;
    _cancelActiveTurn = null;
    _stopRequested = false;
    final assistantContent = buffer.toString();
    if (assistantContent.isNotEmpty) {
      { final memResult = await _memory.addAssistantMessage(assistantContent); if (memResult.isFailure) _logger.w('Failed to persist message: ${memResult.error}'); }
    }
    if (stopped) {
      _logger.d(
        'Image turn stopped by student after ${assistantContent.length} chars',
      );
      return;
    }

    // An image submitted while an exercise is pending IS the student's
    // answer: route it through the same evaluation/recording path as a text
    // answer so it reaches mastery/SM-2 instead of only producing tutor
    // feedback (#2099).
    if (phase == ConversationPhase.exercise ||
        _lastExerciseQuestion.isNotEmpty) {
      await _evaluateImageAnswer(base64Image);
    }

    _speakResponse(assistantContent);
  }

  /// Evaluates an image answer submitted for the pending exercise.
  ///
  /// Recognizes the answer text with the injected vision service, then reuses
  /// the text-answer evaluation path. When no text can be recognized the
  /// attempt is still recorded, but as unevaluable with the neutral
  /// placeholder: a fabricated wrong grade would poison mastery.
  Future<void> _evaluateImageAnswer(String base64Image) async {
    final recognizedText = await _recognizeImageAnswerText(base64Image);
    if (recognizedText == null) {
      final l10n = lookupAppLocalizations(Locale(localeName));
      final placeholder = EvaluationResult(
        score: 0.5,
        explanation: l10n.couldNotEvaluateAnswer,
      );
      lastEvaluationResult = placeholder;
      _recordEvaluatedExercise(
        '[Image answer submitted]',
        placeholder,
        evaluable: false,
      );
      await _persistEvaluationResult(placeholder);
      phase = ConversationPhase.feedback;
      return;
    }
    final result = await _evaluateExerciseResponse(recognizedText);
    await _persistEvaluationResult(result);
  }

  /// Reads the text of a submitted image answer via the injected vision
  /// service, or returns null when OCR is unavailable or finds nothing.
  Future<String?> _recognizeImageAnswerText(String base64Image) async {
    final vision = _visionInterpretationService;
    if (vision == null) return null;
    try {
      final recognized = await vision.interpretImage(base64Decode(base64Image));
      if (recognized.isSuccess) {
        final text = recognized.data!.trim();
        if (text.isNotEmpty) return text;
        _logger.w('The image answer contained no recognizable text');
        return null;
      }
      _logger.w('Could not read the image answer: ${recognized.error}');
      return null;
    } catch (e) {
      _logger.w('Failed to interpret the image answer', e);
      return null;
    }
  }

  /// Wraps [source] so [requestStop] can end the turn immediately, even when
  /// the provider/agent stream is slow to notice subscription cancellation.
  /// Chunks are forwarded unchanged; the wrapper closes as soon as the student
  /// interrupts (agent_must_read.md §25-30: "interrupt explanations").
  Stream<String> _cancellableTurn(Stream<String> source) {
    late final StreamController<String> controller;
    StreamSubscription<String>? subscription;

    Future<void> stopInner() async {
      final sub = subscription;
      subscription = null;
      // Close first so the student's turn ends right away; the provider
      // stream is cancelled in the background.
      if (!controller.isClosed) {
        unawaited(controller.close());
      }
      await sub?.cancel();
    }

    controller = StreamController<String>(
      onListen: () {
        subscription = source.listen(
          controller.add,
          onError: controller.addError,
          onDone: () {
            subscription = null;
            if (!controller.isClosed) {
              unawaited(controller.close());
            }
          },
        );
        _cancelActiveTurn = stopInner;
      },
      onPause: () => subscription?.pause(),
      onResume: () => subscription?.resume(),
      onCancel: () async {
        _cancelActiveTurn = null;
        final sub = subscription;
        subscription = null;
        await sub?.cancel();
      },
    );
    return controller.stream;
  }

  /// Builds the reply stream for a single live-tutoring turn.
  ///
  /// When an [AgentLoop] is wired, the turn is routed through the think→act→
  /// observe loop so the LLM can invoke any of the tools registered for
  /// teaching mode (Vision Next-Term §3.1 / scenario_confused_student_fractions:
  /// `explain_differently`; §3.1 / scenario_practice_mistake_review:
  /// `review_mistakes`; source grounding via `read_source_content` /
  /// `search_sources`; weak-topic practice via `suggest_practice`). Tool-call
  /// syntax is buffered and stripped by the loop — only human-readable text is
  /// yielded to the caller, and tool results are recorded as system messages in
  /// conversation memory so subsequent turns see them (mirroring the mentor
  /// flow in mentor_service.dart).
  ///
  /// When no agent is configured (e.g. no API key), this falls back to a direct
  /// chat stream so teaching degrades gracefully offline.
  Stream<String> _turnStream({
    required String userMessage,
    required String systemPrompt,
    required String feature,
    String? imageDataUrl,
  }) {
    // #861: both downstream paths append [userMessage] to the request
    // themselves (AgentLoop.runStream builds `history + userMessage`, and
    // LlmService._buildMessages appends `message` after the memory
    // history). The current student message was already persisted into
    // [_memory] at the start of the turn, so it must be dropped from the
    // history snapshot or the LLM receives it twice on every turn.
    final history = _historyWithoutCurrentUserMessage(userMessage);
    final agentLoop = _agentLoop;
    // The agent loop's tool-calling stream cannot carry image content parts,
    // so an image turn goes straight to the multimodal LLM stream instead of
    // silently degrading to text-only (#2427).
    if (agentLoop != null && imageDataUrl == null) {
      return agentLoop.runStream(
        userMessage: userMessage,
        studentId: studentId,
        systemPrompt: systemPrompt,
        feature: feature,
        history: history,
        onToolCall: _recordToolCallInMemory,
        sessionId: sessionId,
      );
    }
    return _llmService.chatStream(
      message: userMessage,
      modelId: _modelId,
      history: history,
      systemPrompt: systemPrompt,
      feature: feature,
      sessionId: sessionId,
      imageDataUrl: imageDataUrl,
    );
  }

  /// Conversation history for one live turn with the just-persisted current
  /// student message removed (#861), so the single `userMessage` argument
  /// downstream is the only copy sent to the LLM.
  ///
  /// Scans from the end and removes only the LAST matching user entry: an
  /// exercise-evaluation system message appended after the student message
  /// must not hide it, and an identical message sent on an earlier turn
  /// must be retained.
  List<Map<String, String>> _historyWithoutCurrentUserMessage(
    String userMessage,
  ) {
    final history = ConversationMemory.fromConversationMessages(
      _memory.getHistory(),
    );
    for (var i = history.length - 1; i >= 0; i--) {
      if (history[i]['role'] == 'user' &&
          history[i]['content'] == userMessage) {
        history.removeAt(i);
        break;
      }
    }
    return history;
  }

  /// Records a completed tool call as a system message in conversation memory so
  /// the tutor can reference prior tool results in later turns (mirrors the
  /// mentor `onToolCall` handler in mentor_service.dart).
  Future<void> _recordToolCallInMemory(AgentToolCall call) async {
    final toolMsg = '[${call.toolName}] ${call.result ?? 'executed'}';
    final memResult = await _memory.addSystemMessage(toolMsg);
    if (memResult.isFailure) {
      _logger.w('Failed to persist tool message: ${memResult.error}');
    }
  }

  String get providerName => _llmService.config.provider.name;

  bool get wasThrottleActive => _llmService.wasThrottleActive;

  Stream<String> _buildAdaptiveChunks(String fullContent) async* {
    if (reduceMotion) {
      yield fullContent;
      return;
    }
    final pace = adaptivePace;
    final chunkSize = (pace > _paceFastThreshold) ? _chunkSizeFast : (pace < _paceSlowThreshold ? _chunkSizeSlow : _chunkSizeNormal);
    int i = 0;
    while (i < fullContent.length) {
      final end = (i + chunkSize).clamp(0, fullContent.length).toInt();
      yield fullContent.substring(i, end);
      i = end;
      if (pace < _paceSlowThreshold) {
        await Future.delayed(Timeouts.adaptiveChunkDelay);
      }
    }
  }

  Future<EvaluationResult> _evaluateExerciseResponse(String content) async {
    exerciseCount++;

    EvaluationResult result;
    // Whether the evaluator actually graded this answer. A failed or
    // throwing evaluator still yields a neutral placeholder score for
    // pacing/UI, but the recorded exercise is marked unevaluable so lesson
    // end skips mastery/SM-2 write-through for it.
    var evaluable = true;
    try {
      final evalResult = await _exerciseEvaluator.evaluate(
        question: _lastExerciseQuestion,
        studentAnswer: content,
        subjectId: _effectiveSubjectContext,
        topicTitle: _effectiveTopicContext,
      );
      if (evalResult.isFailure) {
        _logger.w('Exercise evaluation failed: ${evalResult.error}');
        evaluable = false;
        final l10n = lookupAppLocalizations(Locale(localeName));
        result = EvaluationResult(
          score: 0.5,
          explanation: evalResult.error ?? l10n.couldNotEvaluateAnswer,
        );
      } else {
        result = evalResult.data!;
      }
    } catch (e, st) {
      _logger.w('Exercise evaluation threw unexpected error', e, st);
      evaluable = false;
      final l10n = lookupAppLocalizations(Locale(localeName));
      result = EvaluationResult(
        score: 0.5,
        explanation: l10n.couldNotEvaluateAnswer,
      );
    }

    lastEvaluationResult = result;
    _recordEvaluatedExercise(content, result, evaluable: evaluable);

    if (result.score >= _masteryThreshold) {
      correctCount++;
      _consecutiveIncorrect = 0;
      _consecutiveConfusionSignals = 0;
      adaptivePace = min(adaptivePace + _paceIncrement, _maxPace);
    } else if (result.score <= _struggleThreshold) {
      _consecutiveIncorrect++;
      adaptivePace = max(adaptivePace - _paceIncrement, _minPace);
    } else {
      _consecutiveIncorrect = 0;
      _consecutiveConfusionSignals = 0;
    }

    if (result.score >= _masteryThreshold && phase == ConversationPhase.adaptiveReview) {
      _logTransition(phase, ConversationPhase.teaching, 'correct in adaptive review');
      phase = ConversationPhase.teaching;
    } else {
      phase = ConversationPhase.feedback;
    }

    return result;
  }

  /// Persists the latest evaluation as a system message so later turns (and
  /// the tutor prompt built from history) can see the score and explanation.
  Future<void> _persistEvaluationResult(EvaluationResult result) async {
    final memResult = await _memory.addSystemMessage(
      jsonEncode({
        'type': 'evaluation',
        'score': result.score,
        'explanation': result.explanation,
        if (result.partialCredit != null)
          'partialCredit': result.partialCredit,
        if (result.conceptBreakdown != null)
          'conceptBreakdown': result.conceptBreakdown,
      }),
    );
    if (memResult.isFailure) {
      _logger.w('Failed to persist evaluation result: ${memResult.error}');
    }
  }

  void _recordEvaluatedExercise(
    String studentAnswer,
    EvaluationResult result, {
    bool evaluable = true,
  }) {
    _evaluatedExercises.add(EvaluatedExercise(
      questionText: _lastExerciseQuestion,
      studentAnswer: studentAnswer,
      result: result,
      evaluatedAt: _clock.now(),
      evaluable: evaluable,
    ));
    if (_evaluatedExercises.length > _maxRecordedExercises) {
      _evaluatedExercises.removeRange(
        0,
        _evaluatedExercises.length - _maxRecordedExercises,
      );
    }
  }

  static const Map<String, List<String>> _continueKeywordsByLocale = {
    'en': ['understand', 'got it', 'i see', 'continue', 'next', 'ok', 'yes'],
    'es': ['entiendo', 'entendido', 'ya veo', 'siguiente', 'continúa', 'ok', 'sí', 'si'],
  };

  static const Map<String, List<String>> _exerciseKeywordsByLocale = {
    'en': ['exercise', 'practice', 'quiz'],
    'es': ['ejercicio', 'práctica', 'práct', 'examen', 'quiz'],
  };

  /// Free-text confusion signals (e.g. "I don't get it", "I'm confused") that
  /// a student may express directly during a teaching/feedback turn, rather than
  /// through a wrong exercise answer. Detected via [.normalized] (lowercase,
  /// trimmed) so casing/formatting differences do not matter.
  ///
  /// agent_must_read.md §36: the tutor must adapt explanations to the student's
  /// understanding; detecting these signals escalates the same confusion
  /// directive (prompts.dart:89-92) that consecutive incorrect exercise answers
  /// trigger, so the confused-student free-text journey is handled, not left
  /// to the LLM noticing the complaint in history.
  static const Map<String, List<String>> _confusionKeywordsByLocale = {
    'en': [
      "don't get",
      "dont get",
      "don't understand",
      "dont understand",
      "don't get it",
      "still don't",
      "still dont",
      "i'm confused",
      'im confused',
      'i am confused',
      'confused',
      'hard to understand',
      'not making sense',
      "can't follow",
    ],
    'es': [
      'no entiendo',
      'no comprendo',
      'estoy confundido',
      'estoy confundida',
      'todavía no entiendo',
      'todavia no entiendo',
      'confundido',
      'no me queda claro',
    ],
  };

  /// Explicit pacing requests a student may make mid-lesson. Unlike the
  /// inferred [adaptivePace] (driven by exercise correctness), these are direct
  /// instructions the tutor must honour immediately: "this is too fast" must
  /// slow the lesson down even when the last exercise answer was correct.
  /// agent_must_read.md §28-45 ("interrupt explanations… adapt to student
  /// understanding") and §65 ("adjusting study pacing").
  static const Map<String, Map<String, List<String>>> _paceKeywordsByLocale = {
    'en': {
      'slower': [
        'too fast',
        'go slower',
        'speak slower',
        'slow down',
        'slow it down',
        "can't keep up",
        'cant keep up',
        'overwhelmed by the pace',
        'too quickly',
      ],
      'faster': [
        'too slow',
        'go faster',
        'speed up',
        'move faster',
        'faster please',
        'too easy',
      ],
    },
    'es': {
      'slower': [
        'demasiado rápido',
        'demasiado rapido',
        'más despacio',
        'mas despacio',
        'más lento',
        'mas lento',
        've más lento',
        've mas lento',
        'baja el ritmo',
      ],
      'faster': [
        'demasiado lento',
        'más rápido',
        'mas rapido',
        've más rápido',
        've mas rapido',
        'acelera',
        'sube el ritmo',
      ],
    },
  };

  List<String> _getContinueKeywords() {
    if (!_continueKeywordsByLocale.containsKey(localeName)) {
      _logger.w('No continue keywords for locale $localeName, falling back to en');
    }
    return _continueKeywordsByLocale[localeName] ?? _continueKeywordsByLocale['en']!;
  }

  List<String> _getExerciseKeywords() {
    if (!_exerciseKeywordsByLocale.containsKey(localeName)) {
      _logger.w('No exercise keywords for locale $localeName, falling back to en');
    }
    return _exerciseKeywordsByLocale[localeName] ?? _exerciseKeywordsByLocale['en']!;
  }

  bool _isExerciseRequest(String content) {
    final lower = content.normalized;
    return _getExerciseKeywords().any((k) => lower.contains(k));
  }

  void _detectExerciseRequest(String content) {
    if (_isExerciseRequest(content)) {
      _logTransition(phase, ConversationPhase.exercise, 'keyword detected in student message');
      phase = ConversationPhase.exercise;
      _pendingExerciseQuestionCapture = true;
    }
  }

  /// Imperative sentence openers that turn an exercise keyword in the TUTOR's
  /// reply into a posed exercise (#1007, #1447): "try …", "solve …",
  /// "your turn …". Matched only at the START of a sentence on a word
  /// boundary, so ordinary prose ("practice helps", "I resolved it") never
  /// counts.
  static const Map<String, List<String>> _exerciseImperativeMarkersByLocale = {
    'en': ['try', 'solve', 'calculate', 'compute', 'your turn'],
    'es': ['intenta', 'resuelve', 'calcula', 'tu turno'],
  };

  /// One sentence, terminator included when present.
  static final RegExp _sentencePattern = RegExp(r'[^.!?]+[.!?]?');

  /// Whether an assistant reply actually poses an exercise to the student
  /// (#1007, #1447): a single sentence must contain an exercise keyword for
  /// the lesson locale AND have a real pose shape — end with `?` or start
  /// with an imperative marker. Keyword and marker in different sentences
  /// ("Nice work on that practice question! Ready for another?") do not
  /// count, and the marker is anchored so "resolved"/"unsolved" never match.
  /// Detected on the assistant message because the tutor prompt asks the
  /// model to run planned exercises inline during teaching, so in a normal
  /// lesson the exercise is posed while the phase is teaching/feedback and
  /// the student's next answer would otherwise never be evaluated.
  bool _assistantReplyPosesExercise(String assistantContent) {
    if (assistantContent.trim().isEmpty) return false;
    final keywords = _getExerciseKeywords();
    final imperatives =
        _exerciseImperativeMarkersByLocale[localeName] ??
            _exerciseImperativeMarkersByLocale['en']!;
    final imperativePattern = RegExp(
      '^(?:${imperatives.map(RegExp.escape).join('|')})\\b',
    );
    for (final match in _sentencePattern.allMatches(assistantContent)) {
      final sentence = match.group(0)!.normalized;
      if (sentence.isEmpty) continue;
      if (!keywords.any((k) => sentence.contains(k))) continue;
      if (sentence.endsWith('?') || imperativePattern.hasMatch(sentence)) {
        return true;
      }
    }
    return false;
  }

  List<String> _getConfusionKeywords() {
    if (!_confusionKeywordsByLocale.containsKey(localeName)) {
      _logger.w('No confusion keywords for locale $localeName, falling back to en');
    }
    return _confusionKeywordsByLocale[localeName] ?? _confusionKeywordsByLocale['en']!;
  }

  /// Tracks free-text confusion signals expressed during a teaching/feedback
  /// turn (agent_must_read.md §36). Increments [_consecutiveConfusionSignals]
  /// when the student expresses confusion ("I don't get it", "I'm confused",
  /// …) and resets it when the student indicates understanding, so the
  /// confusion-adaptation directive (prompts.dart:89) fires for repeated
  /// free-text confusion as well as for consecutive incorrect exercise answers.
  void _updateConfusionSignal(String content) {
    // Exercise-answer correctness governs confusion during the exercise phase;
    // free-text signals are only counted outside it to avoid double-counting.
    if (phase == ConversationPhase.exercise) return;
    final lower = content.normalized;
    if (_getConfusionKeywords().any((k) => lower.contains(k))) {
      _consecutiveConfusionSignals++;
      _logger.i('Free-text confusion signal detected (${_consecutiveConfusionSignals}th)');
    } else if (_getContinueKeywords().any((k) => lower.contains(k))) {
      _consecutiveConfusionSignals = 0;
    }
  }

  /// Detects an explicit pacing request ("this is too fast", "go faster", …)
  /// in the student's message and nudges [adaptivePace] immediately, returning
  /// the direction so the prompt can add a one-turn acknowledgement directive.
  ///
  /// The numeric nudge is larger than an exercise-driven step so a single clear
  /// request crosses the prompt's slow/accelerate thresholds. The returned
  /// directive still fires when the pace is already clamped at
  /// [_minPace]/[_maxPace], so a repeated request is never silently ignored.
  PaceFeedback? _updatePaceFeedback(String content) {
    final lower = content.normalized;
    final keywords =
        _paceKeywordsByLocale[localeName] ?? _paceKeywordsByLocale['en']!;
    final wantsSlower = keywords['slower']!.any((k) => lower.contains(k));
    final wantsFaster = keywords['faster']!.any((k) => lower.contains(k));
    // Ignore ambiguous messages that somehow contain both directions.
    if (wantsSlower == wantsFaster) return null;

    if (wantsSlower) {
      adaptivePace = max(adaptivePace - _explicitPaceStep, _minPace);
      _logger.i('Explicit pacing feedback detected: student asked to slow down');
      return PaceFeedback.slower;
    }

    adaptivePace = min(adaptivePace + _explicitPaceStep, _maxPace);
    _logger.i('Explicit pacing feedback detected: student asked to speed up');
    return PaceFeedback.faster;
  }

  void transitionToTeaching() {
    _logTransition(phase, ConversationPhase.teaching, 'explicit transitionToTeaching()');
    phase = ConversationPhase.teaching;
  }

  void transitionToExercise() {
    _logTransition(phase, ConversationPhase.exercise, 'explicit transitionToExercise()');
    phase = ConversationPhase.exercise;
    _pendingExerciseQuestionCapture = true;
  }

  void transitionToClosing() {
    _logTransition(phase, ConversationPhase.closing, 'explicit transitionToClosing()');
    phase = ConversationPhase.closing;
  }

  void recordCorrectAnswer() {
    correctCount++;
    exerciseCount++;
    _consecutiveIncorrect = 0;
    _consecutiveConfusionSignals = 0;
    adaptivePace = min(adaptivePace + _paceIncrement, _maxPace);
  }

  void recordIncorrectAnswer() {
    exerciseCount++;
    _consecutiveIncorrect++;
    adaptivePace = max(adaptivePace - _paceIncrement, _minPace);
  }

  double get confidenceRating {
    if (exerciseCount == 0) return _defaultConfidence;
    final raw = correctCount / exerciseCount;
    return (raw * adaptivePace).clamp(0.0, 1.0);
  }

  Future<Result<String>> generateSummary() async {
    try {
      final entry = _prompts.summary(
        topicTitle: topicTitle,
        exerciseCount: exerciseCount,
        correctCount: correctCount,
        confidenceRating: confidenceRating,
        adaptivePace: adaptivePace,
      );

      final result = await _llmService.chat(
        message: entry.userPrompt,
        modelId: _modelId,
        systemPrompt: entry.systemPrompt,
        feature: 'teaching_summary',
        sessionId: sessionId,
      );
      if (result.isFailure) {
        _logger.w('Failed to generate summary: ${result.error}');
        return Result.failure(result.error ?? 'Failed to generate summary');
      }
      final summary = result.data!;
      return Result.success(summary);
    } catch (e, stack) {
      _logger.w('Failed to generate summary', e, stack);
      return Result.failure(e.toString());
    }
  }

  TutorSession toSession() {
    final msgCount = _memory.getHistory().length;
    return TutorSession(
      id: sessionId,
      studentId: studentId,
      subjectId: subjectId,
      topicId: topicId,
      topicTitle: topicTitle,
      status: SessionStatus.completed,
      startTime: sessionStartTime,
      endTime: _clock.now(),
      questionsAsked: exerciseCount,
      questionsCorrect: correctCount,
      confidenceRating: (confidenceRating * 5).round(),
      totalMessages: msgCount,
      topicsCovered: [topicTitle],
      // LLM-facing: invariant English format OK per AGENTS.md
      tutorNotes: 'Adaptive pace: ${formatDecimal(adaptivePace, 'en', minFractionDigits: 1, maxFractionDigits: 1)}x',
      lessonPlanJson: lessonPlan?.toJsonString() ?? '{}',
      totalTokensUsed: totalTokensUsed,
    );
  }

  void _logTransition(ConversationPhase from, ConversationPhase to, String reason) {
    _logger.i('Phase transition: ${from.name} → ${to.name} ($reason)');
  }

  /// Clears the in-memory transcript and deletes this session's persisted
  /// messages, so a "cleared" conversation cannot come back from Hive on the
  /// next load or in backups/exports (#2190).
  ///
  /// The memory is only cleared after the persisted delete succeeds: on
  /// failure the conversation is left intact and the error is returned.
  Future<Result<void>> clearMessages() async {
    final repo = _persistenceRepo;
    if (repo != null) {
      final deleteResult = await repo.deleteSessionMessages(sessionId);
      if (deleteResult.isFailure) {
        _logger.w(
          'Failed to delete persisted messages for session $sessionId',
          deleteResult.error,
        );
        return Result.failure(deleteResult.error);
      }
    }
    _memory.clear();
    return Result.success(null);
  }

  Future<void> addAssistantMessage(String content) async {
    { final memResult = await _memory.addAssistantMessage(content); if (memResult.isFailure) _logger.w('Failed to persist message: ${memResult.error}'); }
  }

  static Future<String?> _summarizeMessages(
    List<ConversationMessage> messages,
    LlmService llmService,
    String modelId,
  ) async {
    final convMaps = ConversationMemory.fromConversationMessages(messages);
    if (convMaps.isEmpty) return null;

    final messagesStr = convMaps
        .map((m) => '[${m['role']}]: ${m['content']}')
        .join('\n');

    final result = await llmService.chat(
      message: 'Summarise the key points from this conversation. '
          'Be concise: list topics, questions, and decisions made.\n\n'
          '$messagesStr',
      modelId: modelId,
      systemPrompt: 'You compress conversation history into a short summary '
          'that preserves context for an AI tutor. Output 1-3 sentences.',
      feature: 'conversation_memory_compression',
    );

    if (result.isFailure) return null;
    return result.data;
  }
}
