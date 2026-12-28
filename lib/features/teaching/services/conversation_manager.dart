// ignore_for_file: discarded_futures, unawaited_futures
import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/features/teaching/data/models/conversation_message_model.dart';
import 'package:studyking/features/teaching/data/models/tutor_session_model.dart';
import 'package:studyking/features/teaching/data/repositories/conversation_repository.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/services/mastery_thresholds.dart';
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
import 'conversation_intent_resolver.dart';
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

  /// Decides the meaning of each turn (continue, confusion, exercise request,
  /// pace, tutor-posed exercise) through a structured LLM tool call. Never
  /// keyword matching over the text (AGENTS.md binding rule; #2792).
  final ConversationIntentResolver _intentResolver;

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

  /// Why the last [generateLessonPlan] substituted the generic default plan
  /// (LLM failure or an unparseable reply), or null when the tailored plan was
  /// used. The tutor screen surfaces this to the student instead of silently
  /// replacing their plan (#2618).
  String? lessonPlanFallbackReason;

  EvaluationResult? lastEvaluationResult;
  String _lastExerciseQuestion = '';

  /// When the pending exercise question was posed, or when the previous
  /// answer in the same exercise block was recorded. Used to measure the
  /// active exercise interval per attempt (#3312): each attempt owns a
  /// disjoint slice of the exercise block, so overlapping retries cannot
  /// double-count time. Null means no interval is being measured.
  DateTime? _exerciseIntervalStart;

  /// Every exercise answered this lesson, oldest first, bounded by
  /// [_maxRecordedExercises]. Lesson end persists one question + one
  /// `StudentAttempt` per entry so in-class mistakes feed mastery, spaced
  /// repetition, and adaptive practice instead of vanishing
  /// (agent_must_read.md §14, §86-96).
  ///
  /// Entries pushed past the cap are handed to [onExerciseBufferOverflow]
  /// (when wired) so they are persisted instead of silently discarded; an
  /// entry is trimmed only once the sink reports it resolved (#2572).
  final List<EvaluatedExercise> _evaluatedExercises = [];

  /// Hard cap so a very long lesson cannot grow this list without bound. The
  /// oldest entries leave the buffer first, but only after they were flushed
  /// through [onExerciseBufferOverflow] (or dropped with a logged warning when
  /// no sink is wired). Well above a realistic lesson's exercise count (one
  /// every few minutes for a 90-minute class).
  static const int _maxRecordedExercises = 60;

  /// Optional sink invoked with the oldest evaluated answers right before the
  /// [_maxRecordedExercises] cap would trim them, so the caller can persist
  /// them through the same write-through path used at lesson end instead of
  /// losing them (#2572: a trim must never drop an unpersisted answer; a log
  /// alone is only a secondary signal).
  ///
  /// The sink reports every entry it resolved by adding that entry's index in
  /// the evicted list to the resolved set - resolved means persisted, or
  /// deliberately skipped because it can never be persisted (e.g.
  /// unevaluable). The manager trims exactly those entries and keeps the rest
  /// buffered for a later retry, so a partially failed batch is never flushed
  /// twice: entries already persisted are trimmed even when the sink throws
  /// mid-batch, and entries whose write failed stay buffered instead of being
  /// dropped.
  final Future<void> Function(
    List<EvaluatedExercise> evicted,
    Set<int> resolved,
  )? onExerciseBufferOverflow;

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

  /// The last assistant reply that still needs the "does it pose an
  /// exercise?" judgement. It is folded into the next student-intent call
  /// (#3471) so one LLM decision covers both, instead of a second call per
  /// turn. Cleared when consumed or when the reply was captured directly.
  String? _previousTutorReply;

  /// When [_previousTutorReply] was delivered, used as the start of the
  /// active exercise interval once the next turn confirms it posed an
  /// exercise (#3312).
  DateTime? _previousTutorReplyAt;

  /// Tutor reply whose exercise classification failed, kept for exactly one
  /// re-classification on the student's next turn (#3473). A failed
  /// resolution is not the same as "does not pose an exercise": dropping it
  /// silently skipped exercise capture and grading - and with them the
  /// mastery / SM-2 write-through - for the rest of the lesson. At most one
  /// reply is kept: a newer reply replaces it and any resolution clears it.
  String? _unclassifiedTutorReply;

  /// When the deferred [_unclassifiedTutorReply] was delivered, so a
  /// confirmed pose still measures from the question rather than from the
  /// deferred re-classification (#3312).
  DateTime? _unclassifiedTutorReplyAt;

  /// Pre-stream markers for the last started turn (#2251). Kept while its
  /// reply stream is failing so a retry of the same message is idempotent;
  /// cleared once the turn completes.
  _TurnRecord? _unfinishedTurn;
  String localeName;
  int totalTokensUsed = 0;

  /// Whether any call during this session failed over to the backup
  /// provider (#1140). Failover is signalled out of band by [LlmService]
  /// (see [onProviderFailover]); the notice text is never part of the
  /// assistant replies streamed or persisted by this manager.
  bool providerFailoverOccurred = false;

  /// Presentation hook invoked when a call in this session fails over to
  /// the backup provider, so the UI can show a localized banner. Set by
  /// the presentation layer; invoked at most as a UI signal — it never
  /// injects text into the conversation buffer.
  void Function()? onProviderFailover;

  bool _disposed = false;
  void Function()? _removeTokenUsageListener;
  void Function()? _removeProviderFailoverListener;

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
    this.onExerciseBufferOverflow,
    ConversationIntentResolver? intentResolver,
    String? intentModelId,
    DateTime? sessionStartedAt,
  })  : _llmService = llmService,
        _modelId = modelId,
        _persistenceRepo = persistenceRepo,
        _exerciseEvaluator = exerciseEvaluator,
        _prompts = prompts ?? ConversationPromptSet(localeName: localeName),
        _clock = clock ?? SystemClock(),
        _voiceService = voiceService,
        _visionInterpretationService = visionInterpretationService,
        _agentLoop = agentLoop,
        _intentResolver = intentResolver ??
            LlmConversationIntentResolver(
              syllabusTitles: availableSyllabi.map((g) => g.subjectTitle).toList(),
              llmService: llmService,
              // Intent classification is cheap structured judgement, not
              // tutoring: it runs on the classification model (#3471) so a
              // tutor turn does not spend a full tutor-model call on it.
              modelId: intentModelId ?? modelId,
            ),
        // A resumed lesson keeps the original start time so the lesson
        // countdown and elapsed-time attribution survive the restart (#3495).
        sessionStartTime = sessionStartedAt ?? (clock ?? SystemClock()).now(),
        _availableSyllabi = availableSyllabi,
        _memory = ConversationMemory(
          maxTurns: 30,
          sessionId: sessionId,
          repository: persistenceRepo,
          truncationNotice:
              lookupAppLocalizations(Locale(localeName)).conversationHistoryTrimmed,
          summarizer: (messages) => _summarizeMessages(
            messages,
            llmService,
            modelId,
            sessionId: sessionId,
          ),
        ) {
    // Register session-scoped listeners on the shared LLM service so this
    // session's totalTokensUsed reflects actual API-returned counts
    // (input + output) for *this session's calls only* (#888) rather than
    // the previous chars/4 heuristic — and rather than every call made
    // through the app-wide service. The callbacks are invoked from
    // LlmService._recordCompletion with the call's session id, so removing
    // the per-line `totalTokensUsed += content.length ~/ 4` increments
    // below is safe. (Vision Next-Term thesis §0: students must see where
    // tokens go.) Both registrations are removed by [dispose].
    _removeTokenUsageListener = _llmService.addTokenUsageListener(
      (inputTokens, outputTokens, model) {
        if (_disposed) return;
        totalTokensUsed += inputTokens + outputTokens;
      },
      sessionId: sessionId,
    );
    // Out-of-band failover signal (#1140): flips [providerFailoverOccurred]
    // and notifies the presentation layer so it can render a localized
    // banner. No notice text enters the streamed/persisted reply.
    _removeProviderFailoverListener = _llmService.addProviderFailoverListener(
      (_) => _handleProviderFailover(),
      sessionId: sessionId,
    );
  }

  /// Unregisters this manager's token-usage and failover listeners from the
  /// shared [LlmService] (#888). Idempotent; a disposed manager no longer
  /// receives token callbacks or failover signals.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _removeTokenUsageListener?.call();
    _removeTokenUsageListener = null;
    _removeProviderFailoverListener?.call();
    _removeProviderFailoverListener = null;
  }

  void _handleProviderFailover() {
    if (_disposed) return;
    providerFailoverOccurred = true;
    onProviderFailover?.call();
  }

  /// Strips the legacy in-stream failover marker from a streamed chunk
  /// (#1140) and reports the failover out of band. The production
  /// [LlmService] no longer yields the marker, but hand-written fakes and
  /// the AgentLoop path may still surface it; either way it must never
  /// reach the buffer that is yielded to the UI as answer content or
  /// persisted into conversation history.
  String _stripFailoverMarker(String chunk) {
    if (!chunk.contains(llmProviderFailoverMarker)) return chunk;
    _handleProviderFailover();
    return chunk.replaceAll(llmProviderFailoverMarker, '');
  }

  List<ConversationMessage> get messages => _memory.getHistory();

  /// Import spoken turns without triggering another inference or grading.
  Future<Result<void>> recordCall(Iterable<({bool student, String text})> turns) async {
    for (final turn in turns) {
      // Capture each write on its own line so the #547 gate can see the
      // Result is checked, not discarded (a multi-line ternary hides it).
      final Result<void> result;
      if (turn.student) {
        result = await _memory.addUserMessage(turn.text);
      } else {
        result = await _memory.addAssistantMessage(turn.text);
      }
      if (result.isFailure) return result;
    }
    return Result.success(null);
  }
  String get capturedExerciseQuestion => _lastExerciseQuestion;

  static final Logger _logger = const Logger('ConversationManager');

  static const double _masteryThreshold = MasteryThresholds.defaultThreshold;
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
    // A manager reused for a fresh lesson must not judge the old lesson's
    // last reply (#3471) or revive its deferred retry (#3473).
    _previousTutorReply = null;
    _previousTutorReplyAt = null;
    _unclassifiedTutorReply = null;
    _unclassifiedTutorReplyAt = null;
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

    Future<Result<LessonPlan>> buildDefaultPlan(
      String reason, {
      String? rawResponse,
    }) async {
      lessonPlanFallbackReason = reason;
      _logger.w(
        'Substituting the default lesson plan: $reason'
        '${rawResponse == null ? '' : '. Raw LLM reply: $rawResponse'}',
      );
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
      return buildDefaultPlan('the LLM call failed (${result.error})');
    }
    final response = result.data!;

    final plan = LessonPlan.fromJson(response);
    if (plan != null) {
      lessonPlanFallbackReason = null;
      lessonPlan = plan;
      return Result.success(plan);
    }
    return buildDefaultPlan(
      'the tailored plan could not be parsed',
      rawResponse: response,
    );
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

  Stream<String> sendMessage(String content) async* {
    _stopRequested = false;
    if (phase == ConversationPhase.greeting) {
      _logTransition(phase, ConversationPhase.teaching, 'initial greeting');
      phase = ConversationPhase.teaching;
    }

    final switchResult = SyllabusSwitchParser.parse(
      content,
      availableTitles: _availableSyllabi.map((g) => g.subjectTitle).toList(),
    );
    // Turn markers for #2251. A retry after a failed reply stream re-sends
    // the same student message; keying idempotence to the turn itself (not
    // to a caller-supplied flag) keeps the message persisted and the
    // exercise answer graded exactly once.
    final previousTurn = _unfinishedTurn;
    final turn = previousTurn != null && previousTurn.content == content
        ? previousTurn
        : _TurnRecord(content, phaseAtTurnStart: phase);
    _unfinishedTurn = turn;
    // Phase this turn started from. Restored when a stopped/failed exercise
    // REQUEST never captured its question (#1446), so the tutor does not stay
    // in the exercise phase and grade the next chat message as an answer.
    final phaseAtTurnStart = turn.phaseAtTurnStart;

    PaceFeedback? paceFeedback;
    if (turn.preStreamDone) {
      // The failed attempt already ran the pre-stream half of this turn:
      // reusing its outcome avoids a duplicate persisted message, a second
      // evaluation of the same answer, and double phase/counter updates.
      paceFeedback = turn.paceFeedback;
    } else {
      // #3473: resolve a previous reply whose exercise classification failed
      // before deciding how this turn is handled, so a confirmed exercise is
      // captured and this message is graded instead of being treated as chat.
      await _resolveDeferredTutorReply();
      if (!turn.messagePersisted) {
        final memResult = await _memory.addUserTurn(content);
        if (memResult.isFailure) {
          _logger.w('Failed to persist message: ${memResult.error}');
        } else {
          turn
            ..currentTurn = memResult.data
            ..messagePersisted = true;
        }
      }

      // One structured LLM decision for the whole turn: which intents the
      // student's message expresses AND whether the previous tutor reply posed
      // an exercise (#3471, folded so a turn makes one intent call, not two).
      // Never substring matching over the text (AGENTS.md binding rule;
      // architect marker keyword-intent-conversation-phase). A failed or
      // unavailable decision is no-match: the message flows on untouched and
      // nothing is guessed.
      final ({ConversationIntentDecision decision, bool resolved})
          studentIntentResult;
      if (switchResult.matched) {
        studentIntentResult = (
          decision: ConversationIntentDecision({}, syllabusIndex: switchResult.syllabusTitle == null
              ? -1 : _availableSyllabi.indexWhere((g) => g.subjectTitle == switchResult.syllabusTitle)),
          resolved: true,
        );
      } else {
        studentIntentResult = await _classifyStudentMessage(content);
        // Applied before the phase branches so this message is graded as the
        // answer when the previous reply posed the exercise.
        _applyPreviousReplyIntents(
          studentIntentResult.decision,
          resolved: studentIntentResult.resolved,
        );
      }
      final studentIntent = studentIntentResult.decision;
      final target = studentIntent.syllabusIndex;
      if (!studentIntent.ambiguous && target != null && target >= -1 && target < _availableSyllabi.length) {
        final l10n = lookupAppLocalizations(Locale(localeName));
        if (target == -1) {
          _currentSyllabusId = null;
          _currentSyllabusTitle = null;
          { final memResult = await _memory.addAssistantMessage(l10n.tutorSyllabusSwitchedAll); if (memResult.isFailure) _logger.w('Failed to persist message: ${memResult.error}'); }
          yield l10n.tutorSyllabusSwitchedAll;
        } else {
          final goal = _availableSyllabi[target];
          _currentSyllabusId = goal.subjectId;
          _currentSyllabusTitle = goal.subjectTitle;
          final ack = l10n.tutorSyllabusSwitched(goal.subjectTitle);
          { final memResult = await _memory.addAssistantMessage(ack); if (memResult.isFailure) _logger.w('Failed to persist message: ${memResult.error}'); }
          yield ack;
        }
        _unfinishedTurn = null;
        return;
      }

      // Captured before any evaluation below mutates [phase] (#862): a turn
      // that STARTED in the exercise phase is an exercise ANSWER, so exercise-
      // request detection must not run on its text afterwards.
      final beganInExercisePhase = phase == ConversationPhase.exercise;
      final isUnderstandingSignal =
          studentIntent.has(ConversationIntent.continueConversation);
      final isConfusionSignal =
          studentIntent.has(ConversationIntent.confusion);
      final isExerciseRequest =
          studentIntent.has(ConversationIntent.exerciseRequest);
      // Whether this turn's student message was graded as an exercise answer
      // (in the exercise phase or via a pending-question re-entry). A confusion
      // phrase inside an answer must not double-count with its score (#1453).
      var evaluatedAsAnswer = false;

      if (phase == ConversationPhase.exercise) {
        evaluatedAsAnswer = true;
        if (!turn.answerGraded) {
          final result = await _evaluateExerciseResponse(content);
          await _persistEvaluationResult(result);
          turn.answerGraded = true;
        }
      } else if (phase == ConversationPhase.feedback) {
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
            !isExerciseRequest) {
          _logTransition(
            phase,
            ConversationPhase.exercise,
            'pending exercise question re-entry',
          );
          phase = ConversationPhase.exercise;
          evaluatedAsAnswer = true;
          if (!turn.answerGraded) {
            final result = await _evaluateExerciseResponse(content);
            await _persistEvaluationResult(result);
            turn.answerGraded = true;
          }
        } else {
          if (isUnderstandingSignal && !isConfusionSignal) {
            _lastExerciseQuestion = '';
            _exerciseIntervalStart = null;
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
        // #1451: a pending exercise question answered during adaptive review is
        // graded exactly like in the feedback branch. Leaving [phase] at
        // adaptiveReview while evaluating also makes the 'correct in adaptive
        // review' success branch reachable instead of dead code.
        if (_lastExerciseQuestion.isNotEmpty &&
            !isUnderstandingSignal &&
            !isConfusionSignal &&
            !isExerciseRequest) {
          evaluatedAsAnswer = true;
          if (!turn.answerGraded) {
            final result = await _evaluateExerciseResponse(content);
            await _persistEvaluationResult(result);
            turn.answerGraded = true;
          }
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
        _detectExerciseRequest(studentIntent);
      }
      // #1453: a graded answer already drives the confusion directive through
      // its score; counting a confusion phrase inside it as well would
      // double-count the same turn.
      if (!evaluatedAsAnswer) {
        _updateConfusionSignal(studentIntent);
      }
      paceFeedback = _updatePaceFeedback(studentIntent);
      turn
        ..preStreamDone = true
        ..paceFeedback = paceFeedback;
    }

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
      currentTurn: turn.currentTurn,
      systemPrompt: '${entry.systemPrompt}\n\n${entry.userPrompt}',
      // Live tutoring turns must be attributable in the LLM task-manager
      // portal (Vision Next-Term §0 thesis: students steer where tokens go).
      // 'teaching' maps to LlmTaskType.tutor via LlmTaskType.fromFeature.
      feature: 'teaching',
    ));
    _cancelActiveTurn = iterator.cancel;
    try {
      while (await iterator.moveNext()) {
        // Keep any legacy failover marker out of the streamed/persisted
        // reply (#1140); failover is reported via _handleProviderFailover.
        final chunk = _stripFailoverMarker(iterator.current);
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
      _logger.w('Tutor turn failed; partial content preserved', e);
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

    // The reply stream finished (normally or stopped by the student): a
    // later identical message is a new turn, not a retry of this one.
    _unfinishedTurn = null;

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
      _exerciseIntervalStart = _clock.now();
      _pendingExerciseQuestionCapture = false;
    } else if (phase != ConversationPhase.closing) {
      // #1007: the tutor may have posed an exercise inline during a normal
      // lesson turn (the student never typed an exercise keyword). The
      // judgement is made BY THE NEXT TURN's single intent call (#3471)
      // instead of a second LLM call here; [_applyPreviousReplyIntents] then
      // enters the exercise phase and captures this reply as the pending
      // question, so the student's next message is graded against it. A
      // failed judgement is retried once via [_resolveDeferredTutorReply]
      // (#3473) instead of being treated as "does not pose an exercise".
      _previousTutorReply = assistantContent;
      // Pose time for the active exercise interval (#3312): the attempt is
      // measured from when this reply was delivered to the student's answer,
      // even though the intent judgement is deferred to the next turn.
      _previousTutorReplyAt = _clock.now();
    } else {
      // Closing has no next student turn to defer to: drop any pending
      // re-classification instead of reviving it if teaching resumes.
      _unclassifiedTutorReply = null;
      _unclassifiedTutorReplyAt = null;
      _previousTutorReply = null;
      _previousTutorReplyAt = null;
    }

    if (enableVoiceOutput) {
      _speakResponse(assistantContent);
    }
  }

  Future<void> _speakResponse(String text) async {
    final vs = _voiceService;
    if (enableVoiceOutput && vs != null && text.isNotEmpty) {
      await vs.speak(text, localeName: localeName);
    }
  }

  /// Submits a base64-encoded image for tutor analysis.
  ///
  /// [mediaType] declares the payload's MIME type when the caller knows it
  /// (the drawing canvas always encodes PNG); when omitted it is sniffed
  /// from the payload's magic bytes, so a PNG drawing is no longer declared
  /// as JPEG and a picked photo keeps its real type. Unknown signatures retain the
  /// JPEG fallback. An undecodable prefix fails the stream with a
  /// [FormatException] before the turn is recorded.
  Stream<String> processImage(String base64Image, {String? mediaType}) async* {
    final mimeType = mediaType ?? _imageMediaTypeFromBase64(base64Image);
    if (mimeType == null) {
      // Surface as a stream error (the caller observes it like a thrown
      // exception) instead of a raw throw in this service file.
      yield* Stream<Never>.error(
        const FormatException('Invalid base64 image prefix'),
      );
      return;
    }
    _stopRequested = false;

    if (phase == ConversationPhase.greeting) {
      _logTransition(phase, ConversationPhase.teaching, 'image submitted during greeting');
      phase = ConversationPhase.teaching;
    }

    // #3473: an image is also a student turn - resolve a previous reply whose
    // exercise classification failed before deciding whether this image is
    // the answer, so it is graded instead of leaking into a later text turn.
    await _resolveDeferredTutorReply();
    // A previous text reply may have posed an exercise; judge it with the
    // same single folded intent call before the image turn, so an image
    // submitted as the answer still reaches mastery/SM-2 (#2099, #3471).
    if (_previousTutorReply != null) {
      final imageIntent =
          await _classifyStudentMessage('[Image submitted for analysis]');
      _applyPreviousReplyIntents(
        imageIntent.decision,
        resolved: imageIntent.resolved,
      );
    }

    final imageData = 'data:$mimeType;base64,$base64Image';
    final l10n = lookupAppLocalizations(Locale(localeName));
    // The image travels as a real multimodal content part (#2427); the text
    // prompt must not embed the base64 payload. The localized template keeps
    // its (now empty) placeholder so no l10n regeneration is needed.
    final message = l10n.tutorImageAnalysisUserPrompt('').trim();

    // Persist exactly the outbound text, once: the request's user message and
    // the stored turn are then the same message, and the history rule below
    // excludes it by identity rather than by content (#2252).
    final userTurnResult = await _memory.addUserTurn(message);
    if (userTurnResult.isFailure) {
      _logger.w('Failed to persist message: ${userTurnResult.error}');
    }
    final userTurn = userTurnResult.data;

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
      await for (final rawChunk in _cancellableTurn(_turnStream(
        userMessage: message,
        currentTurn: userTurn,
        systemPrompt: imageSystemPrompt,
        feature: 'teaching_image_analysis',
        imageDataUrl: imageData,
      ))) {
        // Keep any legacy failover marker out of the persisted reply (#1140).
        final chunk = _stripFailoverMarker(rawChunk);
        buffer.write(chunk);
        if (chunk.isNotEmpty) {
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
      _logger.w('Image analysis turn failed; partial content preserved', e);
      // Partial content is already persisted above; the failure itself must
      // still surface (never complete a failed turn as plain success).
      rethrow;
    }

    // An image turn never creates a turn record (#2251), so it must not
    // discard a failed text turn's retry marker: it is not that turn and
    // does not complete it. The marker is replaced by the next text message
    // and cleared by the next completed text stream.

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
      await _recordEvaluatedExercise(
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
    ConversationMessage? currentTurn,
  }) {
    // #861/#2252: both downstream paths append [userMessage] to the request
    // themselves (AgentLoop.runStream builds `history + userMessage`, and
    // LlmService._buildMessages appends `message` after the memory
    // history). The current student message was already persisted into
    // [_memory] at the start of the turn, so it must be dropped from the
    // history snapshot or the LLM receives it twice on every turn. The single
    // turn-assembly rule excludes it by identity, so image turns (whose
    // outbound text differs from the stored placeholder) and repeated texts
    // are handled too.
    final history = currentTurn != null
        ? ConversationMemory.historyForRequest(
            _memory,
            currentTurn: currentTurn,
          )
        : ConversationMemory.fromConversationMessages(_memory.getHistory());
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
    await _recordEvaluatedExercise(content, result, evaluable: evaluable);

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

  Future<void> _recordEvaluatedExercise(
    String studentAnswer,
    EvaluationResult result, {
    bool evaluable = true,
    String? questionText,
  }) async {
    final now = _clock.now();
    final intervalStart = _exerciseIntervalStart;
    // Active interval for this attempt, then restart the lap: a retry of the
    // same pending question measures from this answer, not from the pose, so
    // intervals stay disjoint instead of overlapping (#3312).
    final activeMs =
        intervalStart == null ? null : now.difference(intervalStart).inMilliseconds;
    _exerciseIntervalStart = now;
    _evaluatedExercises.add(EvaluatedExercise(
      questionText: questionText ?? _lastExerciseQuestion,
      studentAnswer: studentAnswer,
      result: result,
      evaluatedAt: now,
      activeDurationMs:
          activeMs == null || activeMs < 0 ? null : activeMs,
      evaluable: evaluable,
      // Capture the scope at answer time: the lesson may switch syllabus
      // later, and attribution must follow the answer, not the final scope
      // (#3307).
      subjectId: effectiveSubjectId,
      topicId: effectiveTopicId,
    ));
    await _flushExerciseOverflow();
  }

  /// Tail of the serialized overflow-flush chain.
  Future<void> _pendingExerciseFlush = Future<void>.value();

  /// Completes when every queued overflow flush has finished.
  ///
  /// Lesson end awaits this before reading [evaluatedExercises]: a flush that
  /// is still awaiting its sink has not trimmed yet, so a concurrent read
  /// would persist the same entries again or miss entries it trims afterwards
  /// (#2572).
  Future<void> get pendingExerciseFlush => _pendingExerciseFlush;

  /// Queues one overflow flush behind the previous one.
  ///
  /// An answer can arrive while a sink write is awaiting; without
  /// serialization the second flush computes its eviction range from a buffer
  /// the first flush is still persisting and trims by stale indices, so an
  /// entry is handed to [onExerciseBufferOverflow] twice and another is lost
  /// (#2572).
  Future<void> _flushExerciseOverflow() {
    final flush =
        _pendingExerciseFlush.then((_) => _flushExerciseOverflowOnce());
    // Keep the chain alive after a failed flush so later answers still retry;
    // the failure itself is still reported to the caller through [flush].
    _pendingExerciseFlush =
        flush.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return flush;
  }

  Future<void> _flushExerciseOverflowOnce() async {
    final overflow = _evaluatedExercises.length - _maxRecordedExercises;
    if (overflow <= 0) return;
    final evicted = _evaluatedExercises.sublist(0, overflow);
    final sink = onExerciseBufferOverflow;
    if (sink == null) {
      _evaluatedExercises.removeRange(0, overflow);
      _logger.w(
        'Exercise history cap reached: dropped $overflow evaluated '
        'answer(s) in session $sessionId (no overflow sink wired)',
      );
      return;
    }
    final resolved = <int>{};
    try {
      // Flush before trimming: a failed flush must not discard answers that
      // were never persisted, so the sink reports what it resolved and only
      // those entries leave the buffer.
      await sink(evicted, resolved);
    } catch (e, st) {
      _logger.w(
        'Failed to flush $overflow evaluated answer(s) past the exercise '
        'history cap in session $sessionId; keeping unresolved ones buffered',
        e,
        st,
      );
    }
    if (resolved.isEmpty) return;
    final kept = <EvaluatedExercise>[
      for (var i = 0; i < overflow; i++)
        if (!resolved.contains(i)) evicted[i],
    ];
    _evaluatedExercises.removeRange(0, overflow);
    _evaluatedExercises.insertAll(0, kept);
  }

  /// Classifies the student's message through the structured LLM decision
  /// ([_intentResolver]). A failure or unavailable model is no-match: the
  /// message flows on untouched and nothing is guessed (AGENTS.md: no
  /// keyword matching for user intent; #2792).
  Future<({ConversationIntentDecision decision, bool resolved})>
  _classifyStudentMessage(String content) async {
    try {
      final result = await _intentResolver.classifyStudentMessage(
        message: content,
        phase: phase,
        pendingExerciseQuestion:
            _lastExerciseQuestion.isEmpty ? null : _lastExerciseQuestion,
        previousTutorReply: _previousTutorReply,
        currentSyllabusTitle: _currentSyllabusTitle,
        localeName: localeName,
      );
      if (result.isFailure) {
        _logger.w(
          'Conversation intent resolution failed; treating message as '
          'no-match: ${result.error}',
        );
        return (
          decision: ConversationIntentDecision.none,
          resolved: false,
        );
      }
      return (
        decision: result.data ?? ConversationIntentDecision.none,
        resolved: true,
      );
    } catch (e, st) {
      _logger.w('Conversation intent resolution threw', e, st);
      return (
        decision: ConversationIntentDecision.none,
        resolved: false,
      );
    }
  }

  /// Applies the tutor-reply half of the folded intent decision (#3471).
  ///
  /// The single student-intent call also judges whether the previous tutor
  /// reply posed an exercise. When it did, this turn's message is an answer:
  /// enter the exercise phase and capture that reply as the pending question
  /// before the phase branches evaluate the message. The stored reply is
  /// consumed exactly once - unless the decision failed, in which case it is
  /// handed to the bounded deferred retry (#3473).
  void _applyPreviousReplyIntents(
    ConversationIntentDecision decision, {
    required bool resolved,
  }) {
    final previousReply = _previousTutorReply;
    final previousReplyAt = _previousTutorReplyAt;
    if (previousReply == null || previousReply.trim().isEmpty) return;
    if (!resolved) {
      // #3473: a failed decision is not "does not pose an exercise". Keep the
      // reply for one re-classification on the next turn instead of silently
      // skipping exercise capture and grading.
      _previousTutorReply = null;
      _previousTutorReplyAt = null;
      _unclassifiedTutorReply = previousReply;
      _unclassifiedTutorReplyAt = previousReplyAt;
      return;
    }
    _previousTutorReply = null;
    _previousTutorReplyAt = null;
    if (!decision.has(ConversationIntent.posesExercise)) return;
    // The phase can enter closing between turns (minute timer); a wrap-up
    // turn must never be flipped back into an exercise answer.
    if (phase == ConversationPhase.closing) return;
    _logTransition(
      phase,
      ConversationPhase.exercise,
      'tutor-posed inline exercise detected in assistant reply',
    );
    phase = ConversationPhase.exercise;
    _lastExerciseQuestion = previousReply;
    _exerciseIntervalStart = previousReplyAt ?? _clock.now();
  }

  /// Classifies the tutor's latest reply through the structured LLM decision
  /// ([_intentResolver]). The returned [({ConversationIntentDecision decision,
  /// bool resolved})] keeps a resolver failure distinct from a confident
  /// no-match (#3473): [resolved] is false on failure or throw and the caller
  /// must defer rather than assume "no exercise posed".
  Future<({ConversationIntentDecision decision, bool resolved})>
  _classifyTutorReply(String reply) async {
    try {
      final result = await _intentResolver.classifyTutorReply(
        reply: reply,
        localeName: localeName,
      );
      if (result.isFailure) {
        _logger.w(
          'Tutor reply intent resolution failed: ${result.error}',
        );
        return (
          decision: ConversationIntentDecision.none,
          resolved: false,
        );
      }
      return (
        decision: result.data ?? ConversationIntentDecision.none,
        resolved: true,
      );
    } catch (e, st) {
      _logger.w('Tutor reply intent resolution threw', e, st);
      return (
        decision: ConversationIntentDecision.none,
        resolved: false,
      );
    }
  }

  /// One bounded re-classification of the previous tutor reply whose exercise
  /// classification failed (#3473). Runs at the start of the next student turn
  /// before the turn's phase handling: a confirmed posed exercise is captured
  /// as the pending question so this turn's message is graded instead of
  /// silently losing mastery. The stored reply is cleared whatever the outcome
  /// - never retried more than once, never guessed on a second failure.
  Future<void> _resolveDeferredTutorReply() async {
    final reply = _unclassifiedTutorReply;
    final replyAt = _unclassifiedTutorReplyAt;
    if (reply == null) return;
    _unclassifiedTutorReply = null;
    _unclassifiedTutorReplyAt = null;
    if (phase == ConversationPhase.closing) return;
    final intent = await _classifyTutorReply(reply);
    if (!intent.resolved) return;
    if (intent.decision.has(ConversationIntent.posesExercise)) {
      _logTransition(
        phase,
        ConversationPhase.exercise,
        'deferred tutor-posed exercise confirmed on next turn',
      );
      phase = ConversationPhase.exercise;
      _lastExerciseQuestion = reply;
      _exerciseIntervalStart = replyAt ?? _clock.now();
    }
  }

  void _detectExerciseRequest(ConversationIntentDecision decision) {
    if (decision.has(ConversationIntent.exerciseRequest)) {
      _logTransition(
        phase,
        ConversationPhase.exercise,
        'LLM intent: exercise request',
      );
      phase = ConversationPhase.exercise;
      _pendingExerciseQuestionCapture = true;
    }
  }

  /// Tracks free-text confusion signals expressed during a teaching/feedback
  /// turn (agent_must_read.md §36). Increments [_consecutiveConfusionSignals]
  /// when the LLM decides the student is confused and resets it when the
  /// student indicates understanding, so the confusion-adaptation directive
  /// (prompts.dart:89) fires for repeated free-text confusion as well as for
  /// consecutive incorrect exercise answers.
  void _updateConfusionSignal(ConversationIntentDecision decision) {
    // Exercise-answer correctness governs confusion during the exercise phase;
    // free-text signals are only counted outside it to avoid double-counting.
    if (phase == ConversationPhase.exercise) return;
    if (decision.has(ConversationIntent.confusion)) {
      _consecutiveConfusionSignals++;
      _logger.i(
        'Free-text confusion signal detected '
        '(${_consecutiveConfusionSignals}th)',
      );
    } else if (decision.has(ConversationIntent.continueConversation)) {
      _consecutiveConfusionSignals = 0;
    }
  }

  /// Applies an explicit pacing request decided by the LLM ("this is too
  /// fast", "go faster", …) and nudges [adaptivePace] immediately, returning
  /// the direction so the prompt can add a one-turn acknowledgement directive.
  ///
  /// The numeric nudge is larger than an exercise-driven step so a single clear
  /// request crosses the prompt's slow/accelerate thresholds. The returned
  /// directive still fires when the pace is already clamped at
  /// [_minPace]/[_maxPace], so a repeated request is never silently ignored.
  PaceFeedback? _updatePaceFeedback(ConversationIntentDecision decision) {
    final wantsSlower = decision.has(ConversationIntent.paceSlower);
    final wantsFaster = decision.has(ConversationIntent.paceFaster);
    // Ignore ambiguous messages that somehow carry both directions.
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

  /// Records an answer submitted from the slides deck as an in-lesson
  /// exercise.
  ///
  /// The slides deck renders the same lesson blocks as the chat, but its
  /// submissions bypassed the evaluation pipeline: the card showed a verdict
  /// while no attempt, mastery or session outcome was written (#3775). The
  /// answer key is local, so the grade is deterministic. [isCorrect] null
  /// means the answer could not be graded; it is recorded as a non-evaluable
  /// exercise, exactly like a failed LLM evaluation, so it counts as an
  /// answer for pacing but never reaches the mastery pipeline.
  Future<void> recordSlideAnswer({
    required String questionText,
    required String studentAnswer,
    required bool? isCorrect,
  }) async {
    final l10n = lookupAppLocalizations(Locale(localeName));
    final result = isCorrect == null
        ? EvaluationResult(score: 0.5, explanation: l10n.slideAnswerUngraded)
        : EvaluationResult(
            score: isCorrect ? 1.0 : 0.0,
            explanation: isCorrect
                ? l10n.slideAnswerCorrect
                : l10n.slideAnswerIncorrect,
          );
    await _recordEvaluatedExercise(
      studentAnswer,
      result,
      evaluable: isCorrect != null,
      questionText: questionText,
    );
    if (isCorrect == null) {
      exerciseCount++;
    } else if (isCorrect) {
      recordCorrectAnswer();
    } else {
      recordIncorrectAnswer();
    }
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

  /// Snapshot of the lesson as a [TutorSession].
  ///
  /// [status] `inProgress` produces a checkpoint row (no end time) that can
  /// be resumed after a restart; the default `completed` row is what
  /// `endLesson` persists (#3495).
  TutorSession toSession({SessionStatus status = SessionStatus.completed}) {
    final msgCount = _memory.getHistory().length;
    final inProgress = status == SessionStatus.inProgress;
    return TutorSession(
      id: sessionId,
      studentId: studentId,
      subjectId: subjectId,
      topicId: topicId,
      topicTitle: topicTitle,
      status: status,
      startTime: sessionStartTime,
      endTime: inProgress ? null : _clock.now(),
      // endLesson/cancelActiveSession save this over the start record, so it
      // must keep the requested class length instead of the 45-min model
      // default (#1202).
      plannedDurationMinutes: plannedDurationMinutes,
      questionsAsked: exerciseCount,
      questionsCorrect: correctCount,
      confidenceRating: (confidenceRating * 5).round(),
      totalMessages: msgCount,
      topicsCovered: [topicTitle],
      // LLM-facing: invariant English format OK per AGENTS.md
      tutorNotes: 'Adaptive pace: ${formatDecimal(adaptivePace, 'en', minFractionDigits: 1, maxFractionDigits: 1)}x',
      lessonPlanJson: lessonPlan?.toJsonString() ?? '{}',
      totalTokensUsed: totalTokensUsed,
      evaluatedExercisesJson: jsonEncode(
        _evaluatedExercises.map((exercise) => exercise.toJson()).toList(),
      ),
    );
  }

  /// Rehydrates the exercises answered before a restart so the resumed
  /// lesson's `endLesson` still records their mastery/SM-2 attempts (#3495).
  void restoreEvaluatedExercises(List<EvaluatedExercise> exercises) {
    _evaluatedExercises
      ..clear()
      ..addAll(exercises.take(_maxRecordedExercises));
  }

  void _logTransition(ConversationPhase from, ConversationPhase to, String reason) {
    _logger.i('Phase transition: ${from.name} → ${to.name} ($reason)');
  }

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
    _resetClearedConversationState();
    return Result.success(null);
  }

  /// Drops the in-memory state that belonged to the transcript
  /// [clearMessages] just deleted (#3756).
  ///
  /// A cleared conversation has no pending exercise question and no
  /// half-finished turn, so the next message must be treated as plain
  /// teaching chat instead of being graded as an answer to a question the
  /// student can no longer see. The exercise-block streak counters reset with
  /// it; the lesson-level totals ([exerciseCount], [correctCount],
  /// [_evaluatedExercises], pace and token usage) are kept because they
  /// belong to the lesson, not to the cleared block.
  void _resetClearedConversationState() {
    phase = ConversationPhase.teaching;
    _lastExerciseQuestion = '';
    _exerciseIntervalStart = null;
    _unfinishedTurn = null;
    _unclassifiedTutorReply = null;
    _unclassifiedTutorReplyAt = null;
    _pendingExerciseQuestionCapture = false;
    _consecutiveIncorrect = 0;
    _consecutiveConfusionSignals = 0;
    _adaptiveReviewExchanges = 0;
  }

  Future<void> addAssistantMessage(String content) async {
    { final memResult = await _memory.addAssistantMessage(content); if (memResult.isFailure) _logger.w('Failed to persist message: ${memResult.error}'); }
  }

  static Future<String?> _summarizeMessages(
    List<ConversationMessage> messages,
    LlmService llmService,
    String modelId, {
    String? sessionId,
  }) async {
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
      sessionId: sessionId,
    );

    if (result.isFailure) return null;
    return result.data;
  }
}

/// MIME type declared for a base64 image payload, derived from its magic
/// bytes.
///
/// Only the signature prefix is decoded (a padded 24-character slice is
/// always a whole number of base64 quanta), so sniffing a multi-MB drawing
/// costs nothing. Falls back to `image/jpeg` - the type every image used to
/// be declared as - for decodable payloads with unrecognized signatures.
/// Returns null (after logging) when the prefix is not decodable base64.
String? _imageMediaTypeFromBase64(String base64Image) {
  final prefix =
      base64Image.length >= 24 ? base64Image.substring(0, 24) : base64Image;
  List<int> bytes;
  try {
    bytes = base64.decode(base64.normalize(prefix));
  } on FormatException catch (error) {
    // FormatException.source may contain student image data.
    ConversationManager._logger.w(
      'Failed to decode tutor image prefix',
      error.message,
    );
    return null;
  }
  bool startsWith(List<int> signature) {
    if (bytes.length < signature.length) return false;
    for (var i = 0; i < signature.length; i++) {
      if (bytes[i] != signature[i]) return false;
    }
    return true;
  }

  if (startsWith(const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])) {
    return 'image/png';
  }
  if (startsWith(const [0xFF, 0xD8, 0xFF])) return 'image/jpeg';
  if (startsWith(const [0x47, 0x49, 0x46, 0x38])) return 'image/gif';
  if (startsWith(const [0x52, 0x49, 0x46, 0x46]) &&
      bytes.length >= 12 &&
      bytes[8] == 0x57 &&
      bytes[9] == 0x45 &&
      bytes[10] == 0x42 &&
      bytes[11] == 0x50) {
    return 'image/webp';
  }
  if (startsWith(const [0x42, 0x4D])) return 'image/bmp';
  // HEIF/HEIC photos share the ISO-BMFF `ftyp` box; only the HEIF brands
  // are images, so a video (e.g. `isom`) keeps the JPEG fallback.
  if (bytes.length >= 12 &&
      bytes[4] == 0x66 &&
      bytes[5] == 0x74 &&
      bytes[6] == 0x79 &&
      bytes[7] == 0x70) {
    final brand = String.fromCharCodes(bytes.sublist(8, 12));
    if (const {'heic', 'heix', 'hevc', 'hevx', 'mif1', 'msf1'}
        .contains(brand)) {
      return 'image/heic';
    }
  }
  return 'image/jpeg';
}

/// Idempotence markers for the last started tutor turn (#2251).
///
/// A retry after a failed reply stream re-sends the same student message.
/// That retry is the same turn, not a new one: [messagePersisted] and
/// [answerGraded] record the side effects already applied and
/// [preStreamDone] records that the phase/confusion/pace updates were
/// already run, so none of them is repeated.
class _TurnRecord {
  _TurnRecord(this.content, {required this.phaseAtTurnStart});

  final String content;

  /// Phase the turn started from, kept across a retry for the #1446 restore.
  final ConversationPhase phaseAtTurnStart;

  bool messagePersisted = false;

  /// The persisted current student turn, so a retry reuses the same identity
  /// for history exclusion instead of re-deriving it from content (#2252).
  ConversationMessage? currentTurn;
  bool answerGraded = false;
  bool preStreamDone = false;
  PaceFeedback? paceFeedback;
}
