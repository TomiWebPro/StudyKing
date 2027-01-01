// ignore_for_file: discarded_futures, unawaited_futures
import 'dart:async';

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter/semantics.dart';
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/widgets/r99/r99_press.dart';
import 'package:studyking/core/utils/number_format_utils.dart';
import 'package:studyking/core/widgets/n77/n77_sheet.dart';
import 'package:studyking/core/widgets/topic_dropdown.dart';
import 'package:studyking/core/widgets/safe_dropdown.dart';
import 'package:studyking/core/widgets/source_filter_chip.dart';
import 'package:studyking/core/theme/n77_style.dart';
import 'package:studyking/core/widgets/n77/n77_parts.dart';
import 'package:studyking/core/theme/app_typography.dart';
import 'package:studyking/core/theme/app_icon_size.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/constants/app_constants.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/utils/time_utils.dart';
import 'package:studyking/core/utils/multi_answer_codec.dart';
import 'package:studyking/core/errors/handlers.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/routes/app_router.dart';
import 'package:studyking/core/services/answer_validation_service.dart';
import 'package:studyking/core/providers/service_providers.dart';
import 'package:studyking/core/services/student_id_service.dart';
import 'package:studyking/features/practice/providers/practice_providers.dart';
import 'package:studyking/features/questions/providers/question_providers.dart' show questionRepositoryProvider, sourceRepositoryProvider, questionVariantServiceProvider;
import 'package:studyking/features/questions/services/question_variant_service.dart';
import 'package:studyking/features/subjects/providers/topic_repository_provider.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/data/models/source_model.dart';
import 'package:studyking/features/ingestion/data/repositories/source_repository.dart';
import 'package:studyking/features/sessions/providers/session_providers.dart';
import 'package:studyking/features/sessions/presentation/study_cap_enforcement.dart';
import 'package:studyking/features/sessions/services/study_cap_guard.dart';
import 'package:studyking/features/practice/services/practice_session_service.dart';
import 'package:studyking/features/practice/services/practice_session_sizer.dart';
import 'package:studyking/features/practice/services/spaced_repetition_service.dart';
import 'package:studyking/features/practice/services/readiness_scorer.dart';
import 'package:studyking/features/practice/data/models/session_draft.dart';
import 'package:studyking/features/practice/data/repositories/session_draft_repository.dart';
import 'package:studyking/core/providers/app_providers.dart' show planOrchestratorProvider, settingsProvider;
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/features/practice/presentation/widgets/confidence_selector.dart';
import 'package:studyking/features/practice/data/models/practice_models.dart';
import 'package:studyking/core/utils/difficulty_controller.dart';
import 'package:studyking/features/practice/services/mastery_recorder.dart';
import 'package:studyking/features/practice/services/mistake_review_service.dart';
import 'package:studyking/core/utils/id_generator.dart';
import 'package:studyking/core/data/models/markscheme_model.dart';
import 'package:studyking/core/utils/label_helpers.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/features/practice/presentation/screens/practice_results_screen.dart';
import 'package:studyking/features/practice/presentation/widgets/practice_feedback_widget.dart';
import 'package:studyking/features/practice/presentation/widgets/practice_session_stats_bar.dart';
import 'package:studyking/features/practice/presentation/widgets/practice_session_question_card.dart';
import 'package:studyking/features/practice/presentation/widgets/practice_session_nav_buttons.dart';
import 'package:studyking/features/practice/presentation/widgets/mistake_review_widget.dart';
import 'package:studyking/features/practice/services/question_type_localizer.dart';
import 'package:studyking/core/widgets/loading_indicator.dart';
import 'package:studyking/core/widgets/error_retry_widget.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/core/services/voice_service.dart';

/// Submitted answer state for one question, keyed by question id so
/// Back/Next navigation restores that question's own answer, correctness
/// and confidence instead of leaking a neighbour's transient fields.
class _SubmittedAnswer {
  final String answer;
  final bool isCorrect;
  final int confidence;

  const _SubmittedAnswer({
    required this.answer,
    required this.isCorrect,
    required this.confidence,
  });
}

class PracticeSessionScreen extends ConsumerStatefulWidget {
  final PracticeSessionArgs args;

  const PracticeSessionScreen({
    super.key,
    required this.args,
  });

  @override
  ConsumerState<PracticeSessionScreen> createState() => _PracticeSessionScreenState();
}

class _PracticeSessionScreenState extends ConsumerState<PracticeSessionScreen> with WidgetsBindingObserver {
  static final Logger _logger = const Logger('PracticeSessionScreen');
  late QuestionRepository _questionRepo;
  late SpacedRepetitionService _srService;
  late PracticeSessionService _sessionService;
  late final QuestionVariantService _variantService;
  late final StudentIdService _studentIdService;
  late final MasteryRecorder _masteryRecorder;
  late final MistakeReviewService _mistakeReviewService;
  late final DifficultyController _difficultyAdapter;
  late final TopicRepository _topicRepo;
  late final SourceRepository _sourceRepo;
  late final Clock _clock;
  /// Captured in initState because dispose cannot use ref (#2107).
  late final VoiceService _voiceService;
  late final SessionDraftRepository _draftRepo;
  /// Id of the in-progress draft row; stable for one study period so every
  /// save overwrites the same row (#3437) and the final session reuses it.
  String? _draftId;
  bool _draftRepoReady = false;
  bool _draftRepoAttempted = false;
  bool _resumePromptShown = false;
  bool _isRestoringDraft = false;
  bool _hasRecordedAdherence = false;
  List<Topic> _topics = [];
  List<Source> _sources = [];
  List<Question> _questions = [];
  /// Message of the last failed question load, or null. While it is set the
  /// session body shows a persistent error with retry instead of the
  /// loading spinner (#3353); it is cleared when a new attempt starts.
  String? _loadError;
  /// Set when the lesson-topic filter left no due questions: the screen
  /// names the topic and offers an explicit whole-subject action instead of
  /// silently widening the pool.
  bool _topicPoolEmpty = false;
  /// True once the student explicitly chose to practice the whole subject.
  bool _practiceWholeSubject = false;
  int _currentIndex = 0;
  final ScrollController _questionScroll = ScrollController();
  int _previousIndex = 0;
  String? _currentAnswer;
  bool _isSubmitted = false;
  bool _isSubmitting = false;
  // True until the first question load finishes. Distinguishes the
  // in-flight spinner from a terminal empty state (load finished with
  // no questions): the latter must render Upload/Back, not a spinner.
  bool _isLoadingQuestions = true;
  // Synchronous re-entry guard for _nextQuestion: the Next/Skip buttons
  // stay hit-testable until the next frame rebuilds, so a second tap in
  // the same frame must not advance twice. Cleared in a post-frame
  // callback, after the rebuild has swapped the buttons.
  bool _isAdvancing = false;
  // Bumped whenever the question list is replaced wholesale (mistake
  // redo, variant redo, restart, fresh load) so a retry-variant lookup
  // started for the previous list can never insert into the new one.
  int _variantSessionGeneration = 0;
  /// The in-flight answer submit, kept so an exit confirmed mid-write can
  /// await it before snapshotting the session counts (#2254).
  Future<void>? _pendingSubmit;
  bool _isFeedbackVisible = false;
  bool _isSessionComplete = false;
  bool _sessionAutoSaved = false;
  bool _isSavingSession = false;
  bool _isCompleting = false;
  int _correctAnswers = 0;
  String? _elapsedTimeFormatted;
  final List<PracticeAnswerRecord> _answerRecords = [];
  /// Submitted state per question id. Restored on Back/Next so a
  /// revisited question shows its own answer and feedback, and so an
  /// already-answered question can never be counted a second time.
  final Map<String, _SubmittedAnswer> _submittedByQuestionId = {};
  /// Unsubmitted draft answer per question id, preserved across Back/Next.
  final Map<String, String?> _draftAnswerByQuestionId = {};
  final List<String> _mistakeQuestionIds = [];
  final Set<String> _queuedVariantIds = {};
  bool _isCorrect = false;
  int _currentConfidence = 3;
  DateTime? _questionStartTime;
  StreamSubscription<String>? _voiceSubscription;
  Timer? _voiceTimeout;
  String? _voiceTranscriptionPreview;
  int _voiceCaptureGeneration = 0;
  /// Receives focus once an answer is submitted: the Submit button that had
  /// focus is removed from the tree, so keyboard/switch users would otherwise
  /// restart navigation from the scope root (#3805).
  final FocusNode _nextActionFocusNode = FocusNode(
    debugLabel: 'PracticeSessionNav next',
  );
  late final StudyCapGuard _capGuard;
  /// Serializes the practice modal dialogs (start cap gate, mid-session cap
  /// dialog, resume prompt) so they never stack on each other.
  bool _capDialogOpen = false;
  int _lastMidCapCheckSeconds = 0;
  /// Completes once the start-of-session cap gate closed, so the resume
  /// prompt never stacks on top of the cap dialog.
  final Completer<void> _startCapGate = Completer<void>();

  @override
  void initState() {
    super.initState();
    _questionRepo = ref.read(questionRepositoryProvider);
    _srService = ref.read(spacedRepetitionServiceProvider);
    _variantService = ref.read(questionVariantServiceProvider);
    _studentIdService = ref.read(studentIdServiceProvider);
    _masteryRecorder = ref.read(masteryRecorderProvider);
    _mistakeReviewService = ref.read(mistakeReviewServiceProvider);
    _difficultyAdapter = DifficultyController.practice();
    _topicRepo = ref.read(topicRepositoryProvider);
    _sourceRepo = ref.read(sourceRepositoryProvider);
    _clock = ref.read(practiceClockProvider);
    _voiceService = ref.read(voiceServiceProvider);
    _capGuard = ref.read(studyCapGuardProvider);
    _draftRepo = ref.read(sessionDraftRepositoryProvider);
    WidgetsBinding.instance.addObserver(this);
    final sessionRepo = ref.read(sessionRepositoryProvider);
    _sessionService = PracticeSessionService(
      sessionRepo: sessionRepo,
      studentIdService: _studentIdService,
      subjectId: widget.args.subjectId,
      clock: _clock,
    );
    unawaited(_loadQuestions().then((_) async {
      // Wait for the start cap gate: the resume prompt must not stack on it.
      await _startCapGate.future;
      if (mounted) await _maybeOfferResume();
    }));
    _loadTopicsAndSources();
    _sessionService.elapsedNotifier.addListener(_onElapsedChanged);
    // The overwork guard covers practice too (#3945): check after the first
    // frame so a dialog can be shown before any answer is written.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(_enforceStartCap().whenComplete(() {
        if (!_startCapGate.isCompleted) _startCapGate.complete();
      }));
    });
  }

  void _onElapsedChanged() {
    if (!mounted) return;
    setState(() {
      _elapsedTimeFormatted = formatDurationFromContext(context, _sessionService.elapsedNotifier.value);
    });
    _maybeCheckMidSessionCap();
  }

  /// Pre-session Daily Study Cap gate (#3945). Declining leaves the session
  /// instead of silently studying past the overwork limit.
  Future<void> _enforceStartCap() async {
    if (_capDialogOpen) return;
    _capDialogOpen = true;
    try {
      final allowed = await enforceStudyCapBeforeStart(context, guard: _capGuard);
      if (allowed || !mounted) return;
      // Only leave when the session route is on top: this pop must never
      // dismiss another dialog (e.g. a resume prompt).
      if (ModalRoute.of(context)?.isCurrent ?? false) Navigator.pop(context);
    } finally {
      _capDialogOpen = false;
    }
  }

  /// Checks the cap at most once a minute while the practice session runs.
  void _maybeCheckMidSessionCap() {
    if (_capDialogOpen || _isSessionComplete) return;
    final elapsed = _sessionService.elapsedNotifier.value;
    final seconds = elapsed.inSeconds;
    // A restarted/redone session resets elapsed: re-arm the throttle so the
    // previous period's checkpoint cannot suppress this one.
    if (seconds < _lastMidCapCheckSeconds) _lastMidCapCheckSeconds = 0;
    if (seconds - _lastMidCapCheckSeconds < 60) return;
    _lastMidCapCheckSeconds = seconds;
    unawaited(_checkMidSessionCap(elapsed));
  }

  Future<void> _checkMidSessionCap(Duration elapsed) async {
    _capDialogOpen = true;
    try {
      final keepStudying = await enforceStudyCapMidSession(
        context,
        guard: _capGuard,
        elapsed: elapsed,
      );
      // The student chose to end the session: save and leave in one action
      // instead of asking for the exit confirmation again.
      if (!keepStudying && mounted) await _finalizeAndExit();
    } finally {
      _capDialogOpen = false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.inactive:
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
      case AppLifecycleState.detached:
        // Suspended app time is not practice time: the canonical
        // active-elapsed clock pauses while the app is in the background
        // (#2451).
        _sessionService.pauseTimer();
        // Best effort: the OS may kill the process right after this, so the
        // in-progress practice state is written before it can vanish
        // (#3437). The answer being typed right now is snapshotted too - the
        // draft only received it on Back/Next before (#3710).
        _saveDraftAnswer();
        unawaited(_persistDraft());
      case AppLifecycleState.resumed:
        _sessionService.resumeTimer();
    }
  }

  Future<bool> _ensureDraftRepo() async {
    if (_draftRepoReady || _draftRepoAttempted) return _draftRepoReady;
    _draftRepoAttempted = true;
    final result = await _draftRepo.init();
    if (result.isFailure) {
      _logger.w('Session drafts unavailable', result.error);
      return false;
    }
    _draftRepoReady = true;
    return true;
  }

  /// Writes the current in-progress state to the draft row. The row keeps one
  /// id per study period, so a second save updates it instead of appending a
  /// duplicate (#3437).
  Future<void> _persistDraft() async {
    if (_isRestoringDraft || _isSessionComplete || _questions.isEmpty) return;
    if (_answerRecords.isEmpty && _draftAnswerByQuestionId.isEmpty) return;
    final studentIdResult = _studentIdService.requireStudentId();
    if (studentIdResult.isFailure) {
      _logger.w(
        'Cannot persist practice draft: student identity unavailable',
        studentIdResult.error,
      );
      return;
    }
    final studentId = studentIdResult.data!;
    if (!await _ensureDraftRepo()) return;
    _draftId ??=
        'practice_${_sessionService.sessionStartTime.millisecondsSinceEpoch}';
    final answers = <SessionDraftAnswer>[
      for (final record in _answerRecords)
        SessionDraftAnswer(
          questionId: record.questionId,
          isCorrect: record.isCorrect,
          userAnswer: record.userAnswer,
          timeSpentMs: record.timeSpent.inMilliseconds,
          confidence:
              _submittedByQuestionId[record.questionId]?.confidence ?? 3,
        ),
    ];
    final pending = <String, String>{};
    _draftAnswerByQuestionId.forEach((id, answer) {
      if (answer != null && answer.isNotEmpty) pending[id] = answer;
    });
    final draft = SessionDraft(
      id: _draftId!,
      studentId: studentId,
      subjectId: widget.args.subjectId,
      kind: SessionDraftKind.practice,
      startedAt: _sessionService.sessionStartTime,
      updatedAt: _clock.now(),
      activeMs: _sessionService.elapsed.inMilliseconds,
      currentIndex: _currentIndex,
      questionIds: [for (final q in _questions) q.id],
      answers: answers,
      pendingAnswers: pending,
    );
    final result = await _draftRepo.save(draft);
    if (result.isFailure) {
      _logger.w('Failed to persist practice draft', result.error);
    }
  }

  /// Offers to resume an interrupted practice session of this subject after
  /// the questions are loaded (#3482).
  Future<void> _maybeOfferResume() async {
    if (_resumePromptShown || !mounted || _questions.isEmpty) return;
    _resumePromptShown = true;
    final studentIdResult = _studentIdService.requireStudentId();
    if (studentIdResult.isFailure) {
      _logger.w(
        'Cannot offer resume: student identity unavailable',
        studentIdResult.error,
      );
      return;
    }
    final studentId = studentIdResult.data!;
    if (!await _ensureDraftRepo()) return;
    final draftsResult = await _draftRepo.getForStudent(
      studentId,
      kind: SessionDraftKind.practice,
      subjectId: widget.args.subjectId,
    );
    if (draftsResult.isFailure) {
      _logger.w('Failed to read practice drafts', draftsResult.error);
      return;
    }
    final drafts = draftsResult.data!;
    if (drafts.isEmpty || !mounted) return;
    final draft = drafts.first;
    // The final save reuses the draft id: a row already in the session
    // history means the study period was recorded and the draft is stale.
    final savedResult = await ref.read(sessionRepositoryProvider).get(draft.id);
    if (savedResult.isSuccess && savedResult.data != null) {
      await _draftRepo.delete(draft.id);
      return;
    }
    if (!mounted) return;
    final l10n = AppLocalizations.of(context)!;
    _capDialogOpen = true;
    final bool? resume;
    try {
      resume = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => AlertDialog(
          title: Text(l10n.resumeSessionTitle),
          content: Text(
            l10n.resumeSessionBody(draft.answeredCount, draft.questionIds.length),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(l10n.discard),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(l10n.resume),
            ),
          ],
        ),
      );
    } finally {
      _capDialogOpen = false;
    }
    if (!mounted) return;
    if (resume == true) {
      await _restoreDraft(draft);
    } else if (resume == false) {
      final deleteResult = await _draftRepo.delete(draft.id);
      if (deleteResult.isFailure) {
        _logger.w('Failed to discard practice draft', deleteResult.error);
      }
    }
  }

  /// Restores a draft's question order, answered set, counts and index so the
  /// student continues exactly where the process died.
  Future<void> _restoreDraft(SessionDraft draft) async {
    final byId = {for (final q in _questions) q.id: q};
    // Answered questions may be absent from the new selection (the practice
    // cap, re-scoring on relaunch, or spaced repetition excluding items with a
    // future nextReview), so load every missing draft question from the box
    // by id instead of intersecting with the selection (#3710).
    final missingIds = <String>{
      ...draft.questionIds,
      for (final answer in draft.answers) answer.questionId,
    }.where((id) => !byId.containsKey(id));
    for (final id in missingIds) {
      final result = await _questionRepo.get(id);
      if (result.isFailure) {
        _logger.w('Failed to load draft question $id', result.error);
        continue;
      }
      final question = result.data;
      if (question != null) byId[id] = question;
    }
    final ordered = <Question>[];
    for (final id in draft.questionIds) {
      final question = byId.remove(id);
      if (question != null) ordered.add(question);
    }
    ordered.addAll(byId.values);
    if (ordered.isEmpty) {
      await _draftRepo.delete(draft.id);
      return;
    }
    final questionById = {for (final q in ordered) q.id: q};
    _isRestoringDraft = true;
    try {
      setState(() {
        _questions = ordered;
        _draftId = draft.id;
        _correctAnswers = 0;
        _answerRecords.clear();
        _submittedByQuestionId.clear();
        _draftAnswerByQuestionId.clear();
        _mistakeQuestionIds.clear();
        for (final answer in draft.answers) {
          final question = questionById[answer.questionId];
          if (question == null) continue;
          _answerRecords.add(
            PracticeAnswerRecord(
              questionId: answer.questionId,
              questionType: question.type,
              isCorrect: answer.isCorrect,
              timeSpent: Duration(milliseconds: answer.timeSpentMs),
              userAnswer: answer.userAnswer ?? '',
            ),
          );
          _submittedByQuestionId[answer.questionId] = _SubmittedAnswer(
            answer: answer.userAnswer ?? '',
            isCorrect: answer.isCorrect,
            confidence: answer.confidence,
          );
          if (answer.isCorrect) {
            _correctAnswers++;
          } else {
            _mistakeQuestionIds.add(answer.questionId);
          }
        }
        _draftAnswerByQuestionId.addAll(draft.pendingAnswers);
        _currentIndex = draft.currentIndex.clamp(0, ordered.length - 1);
        _restoreQuestionState();
        _questionStartTime = _clock.now();
      });
    } finally {
      _isRestoringDraft = false;
    }
    // Keep the original start time when the draft is recent: the resumed
    // duration covers the whole study period, not just the part after the
    // relaunch. A draft older than the recent-session window is not
    // continued as one stretch - restart the timer so a day-old draft
    // cannot record a day-long session.
    final isRecent = _clock.now().difference(draft.updatedAt) <=
        Timeouts.recentSessionWindow;
    // Only the study time already spent carries over, not the time since the
    // draft was written (#4223).
    final activeMs = draft.activeMs ??
        draft.updatedAt.difference(draft.startedAt).inMilliseconds;
    _sessionService.startTimer(
      startedAt: isRecent ? draft.startedAt : null,
      activeSoFar: Duration(milliseconds: activeMs < 0 ? 0 : activeMs),
    );
  }

  Future<void> _loadQuestions() async {
    _isLoadingQuestions = true;
    if (mounted && _loadError != null) {
      // A retry repaints the spinner while the new attempt is in flight;
      // a repeated failure sets the error again.
      setState(() => _loadError = null);
    }
    try {
      if (widget.args.orderedQuestionIds != null &&
          widget.args.orderedQuestionIds!.isNotEmpty) {
        await _loadOrderedQuestions();
        return;
      }

      if (widget.args.isSpacedRepetition) {
        await _loadSrDueQuestions();
        return;
      }

      final result = await _questionRepo.getBySubject(widget.args.subjectId);
      if (result.isFailure) {
        // A failed read is not an empty bank (#1659): offer an error with
        // retry instead of the "No Questions Available" upload dialog.
        if (!mounted) return;
        setState(() => _loadError = result.error ?? 'Questions Load failed');
        AppErrorHandler.handleError(context, result.error ?? 'Questions Load failed', 'Questions Load',
            retry: true, retryCallback: _retryLoadQuestions);
        return;
      }
      if (result.data == null) {
        if (!mounted) return;
        setState(() => _questions = []);
        _showNoQuestionsDialog();
        return;
      }
      var filteredQuestions = result.data!;
      final sourceId = widget.args.sourceId;
      if (sourceId != null && sourceId.isNotEmpty) {
        // Source practice must serve only questions linked to the selected
        // source (#637); `sourceId` used to be ignored entirely.
        filteredQuestions = filteredQuestions
            .where((q) => q.sourceIds.contains(sourceId))
            .toList();
      }
      if (widget.args.topicId != null && widget.args.topicId!.isNotEmpty) {
        filteredQuestions = filteredQuestions.where((q) => q.topicId == widget.args.topicId).toList();
      }
      if (filteredQuestions.isEmpty) {
        if (!mounted) return;
        setState(() => _questions = []);
        _showNoQuestionsDialog();
        return;
      }
      // Use the readiness scorer to order questions adaptively, matching
      // the pattern used by topic / weak-area / at-risk practice modes in
      // PracticeScreen. Falls back to shuffle only if scoring yields nothing.
      final scorer = ref.read(readinessScorerProvider);
      final scoredResult = await scorer.scoreQuestions(filteredQuestions);
      if (scoredResult.isFailure) {
        // A failed readiness read must not block the session: log it and
        // fall through to the shuffled fallback below.
        _logger.w('Failed to score session questions', scoredResult.error);
      }
      final scored = scoredResult.data ?? const <ScoredQuestion>[];
      final orderedQuestions = scored.map((s) => s.question).toList();
      if (orderedQuestions.isEmpty) {
        final fallback = List<Question>.from(filteredQuestions)..shuffle();
        if (mounted) {
          setState(() => _questions = fallback);
          _initializeSession();
        }
        return;
      }
      final count = PracticeSessionSizer.cappedCount(
        orderedQuestions.length,
        preferredCount: widget.args.questionCount,
      ).clamp(1, orderedQuestions.length);
      if (mounted) {
        setState(() => _questions = orderedQuestions.take(count).toList());
        _initializeSession();
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _loadError = e.toString();
          _isLoadingQuestions = false;
        });
        AppErrorHandler.handleError(context, e, 'Questions Load', retry: true, retryCallback: _retryLoadQuestions);
      }
    }
  }

  Future<void> _loadOrderedQuestions() async {
    try {
      // Ordered ids may span subjects (Manual questions, At-Risk pool), so
      // each id is loaded directly instead of filtering by one subject:
      // a subject-scoped read silently dropped every other subject's
      // questions while the requested count still claimed them (#638).
      final ordered = <Question>[];
      String? firstError;
      for (final id in widget.args.orderedQuestionIds!) {
        final result = await _questionRepo.get(id);
        if (result.isFailure) {
          firstError ??= result.error;
          _logger.w('Failed to load ordered question $id', result.error);
          continue;
        }
        final question = result.data;
        if (question != null) ordered.add(question);
      }
      if (ordered.isEmpty) {
        if (!mounted) return;
        if (firstError != null) {
          // A failed read is not an empty bank (#1659): offer a retry
          // instead of the "No Questions Available" upload dialog.
          setState(() => _loadError = firstError ?? 'Questions Load failed');
          AppErrorHandler.handleError(context, firstError, 'Questions Load',
              retry: true, retryCallback: _retryLoadQuestions);
          return;
        }
        setState(() => _questions = []);
        _showNoQuestionsDialog();
        return;
      }
      final count = PracticeSessionSizer.cappedCount(
        ordered.length,
        preferredCount: widget.args.questionCount,
      ).clamp(1, ordered.length);
      if (mounted) {
        setState(() => _questions = ordered.take(count).toList());
        _initializeSession();
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _loadError = e.toString();
          _isLoadingQuestions = false;
        });
        AppErrorHandler.handleError(context, e, 'Questions Load', retry: true, retryCallback: _retryLoadQuestions);
      }
    }
  }

  Future<void> _loadSrDueQuestions() async {
    try {
      final result = await _srService.getPracticeQuestions(widget.args.subjectId);
      if (result.isFailure) {
        if (!mounted) return;
        setState(() => _loadError = result.error ?? 'Questions Load failed');
        AppErrorHandler.handleError(context, result.error ?? 'Questions Load failed', 'Questions Load',
            retry: true, retryCallback: _retryLoadQuestions);
        return;
      }
      if (result.data == null || result.data!.isEmpty) {
        if (!mounted) return;
        setState(() => _questions = []);
        _showNoQuestionsDialog();
        return;
      }
      var dueQuestions = result.data!;
      // A lesson-blocks caller passes its lesson's topicId; without this
      // filter the SR path served due questions from every topic of the
      // subject and the topicId argument was dead on this route.
      final topicId = _practiceWholeSubject ? null : widget.args.topicId;
      if (topicId != null && topicId.isNotEmpty) {
        final topicQuestions =
            dueQuestions.where((q) => q.topicId == topicId).toList();
        if (topicQuestions.isEmpty) {
          // Nothing due in this topic: serve nothing and let the student
          // explicitly opt into the whole subject. Silently broadening the
          // pool would make the topic argument advisory again (architect
          // REWORK-BEFORE-MERGE: session-scope-topic-filter).
          if (mounted) {
            setState(() {
              _questions = [];
              _topicPoolEmpty = true;
            });
          }
          return;
        }
        dueQuestions = topicQuestions;
      }
      final now = _clock.now();
      dueQuestions.sort((a, b) =>
          (a.nextReview ?? now).compareTo(b.nextReview ?? now));
      final count = PracticeSessionSizer.cappedCount(
        dueQuestions.length,
        preferredCount: widget.args.questionCount,
      ).clamp(1, dueQuestions.length);
      if (mounted) {
        setState(() => _questions = dueQuestions.take(count).toList());
        _initializeSession();
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _loadError = e.toString();
          _isLoadingQuestions = false;
        });
        AppErrorHandler.handleError(context, e, 'Questions Load', retry: true, retryCallback: _retryLoadQuestions);
      }
    }
  }

  Future<void> _retryLoadQuestions() => _loadQuestions();

  /// Explicit student choice to widen a lesson-topic practice session to
  /// the whole subject. Only this action broadens the SR pool.
  Future<void> _practiceWholeSubjectNow() async {
    setState(() {
      _practiceWholeSubject = true;
      _topicPoolEmpty = false;
    });
    await _loadQuestions();
  }

  Future<void> _loadTopicsAndSources() async {
    // Each list is replaced only when its read succeeds: a failed init or
    // read must not overwrite the dialog lists with empty ones (a
    // Result.failure never throws, so a catch block cannot see it).
    List<Topic>? topics;
    List<Source>? sources;
    try {
      final topicsInit = await _topicRepo.init();
      if (topicsInit.isFailure) {
        _logger.w('Failed to initialize topic repository for create dialog', topicsInit.error);
      } else {
        final topicsResult = await _topicRepo.getBySubject(widget.args.subjectId);
        if (topicsResult.isFailure) {
          _logger.w('Failed to load topics for create dialog', topicsResult.error);
        } else {
          topics = topicsResult.data;
        }
      }
    } catch (e) {
      _logger.w('Failed to load topics for create dialog', e);
    }
    try {
      final sourceInit = await _sourceRepo.init();
      if (sourceInit.isFailure) {
        _logger.w('Failed to open sources box for create dialog', sourceInit.error);
      } else {
        final sourcesResult = await _sourceRepo.getAll();
        if (sourcesResult.isFailure) {
          _logger.w('Failed to load sources for create dialog', sourcesResult.error);
        } else {
          sources = sourcesResult.data;
        }
      }
    } catch (e) {
      _logger.w('Failed to load sources for create dialog', e);
    }
    if (!mounted) return;
    setState(() {
      _topics = topics ?? _topics;
      _sources = sources ?? _sources;
    });
  }

  void _initializeSession() {
    if (!mounted) return;
    if (_questions.isEmpty) {
      _showNoQuestionsDialog();
      return;
    }
    _currentAnswer = null;
    _isSubmitted = false;
    _isSubmitting = false;
    _isLoadingQuestions = false;
    _variantSessionGeneration++;
    _queuedVariantIds.clear();
    _isFeedbackVisible = false;
    _isCorrect = false;
    _currentConfidence = 3;
    _questionStartTime = _clock.now();
    _hasRecordedAdherence = false;
    _submittedByQuestionId.clear();
    _draftAnswerByQuestionId.clear();
    // Study time starts with the first question on screen, never during
    // loading or an empty state (#4100).
    _sessionService.startTimer();
    if (mounted) setState(() {});
  }

  void _showNoQuestionsDialog() {
    if (!mounted) return;
    // The load finished (empty or failed): build must render the
    // terminal empty state behind the dialog instead of a spinner, so
    // there is no reachable post-load state that spins forever.
    setState(() => _isLoadingQuestions = false);
    final l10n = AppLocalizations.of(context)!;
    // The dialog lies on the root navigator and this page on the navigator of
    // its tab: each has to be left through its own context, or the whole shell
    // goes with it.
    showDialog<void>(
      // Not dismissible: tapping the scrim / pressing back must not
      // close the only explanation and strand the student on a spinner.
      barrierDismissible: false,
      context: context,
      builder: (dialogContext) => AlertDialog(
        semanticLabel: l10n.noQuestionsAvailable,
        title: Text(l10n.noQuestionsAvailable),
        content: Text(l10n.noQuestionsForSelectedSubject),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(dialogContext);
              if (!mounted) return;
              Navigator.pushNamed(context, AppRoutes.upload,
                  arguments: widget.args.subjectId);
            },
            child: Text(l10n.uploadMaterials),
          ),
          TextButton(
            onPressed: () {
              Navigator.pop(dialogContext);
              if (mounted) Navigator.of(context).pop();
            },
            child: Text(l10n.ok),
          ),
        ],
      ),
    );
  }

  void _onAnswerSelected(String? answer) {
    if (_isSubmitting || _isSubmitted) return;
    setState(() => _currentAnswer = answer);
  }

  /// Moves focus to the Next action after the submitted layout replaces the
  /// focused Submit button (#3805).
  void _focusNextActionAfterSubmit() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _isSubmitted) _nextActionFocusNode.requestFocus();
    });
  }

  Future<void> _submitAnswer() async {
    // A submit is already in flight (e.g. the student pressed Submit and
    // then tried to exit): await that same future instead of starting a
    // second attempt or returning immediately. Returning here was what
    // let the exit path persist a session whose answer was still being
    // recorded.
    final inFlight = _pendingSubmit;
    if (inFlight != null) {
      await inFlight;
      return;
    }
    // '' / whitespace is not an answer (see _FreeTextAnswerState._emit):
    // a cleared typed answer must never be recorded as a wrong attempt.
    if (_currentAnswer?.trim().isNotEmpty != true ||
        _questions.isEmpty ||
        _isSubmitting) {
      return;
    }
    final future = _submitAnswerInternal();
    _pendingSubmit = future;
    try {
      await future;
    } finally {
      if (identical(_pendingSubmit, future)) _pendingSubmit = null;
    }
  }

  Future<void> _submitAnswerInternal() async {
    // The submit button stays disabled until the awaited mastery write
    // completes, so guard the async window: a fast second tap must not
    // append the answer and record the attempt a second time.
    setState(() => _isSubmitting = true);
    final question = _questions[_currentIndex];
    // An already-answered question (reached again via Back) can never be
    // counted twice: restore its own submitted UI and stop.
    final alreadySubmitted = _submittedByQuestionId[question.id];
    if (alreadySubmitted != null) {
      _isSubmitting = false;
      setState(() {
        _currentAnswer = alreadySubmitted.answer;
        _isCorrect = alreadySubmitted.isCorrect;
        _currentConfidence = alreadySubmitted.confidence;
        _isSubmitted = true;
        _isFeedbackVisible = true;
      });
      _focusNextActionAfterSubmit();
      return;
    }
    _cancelVoiceCapture();
    // A question without an answer key can never be graded correctly;
    // refuse to record it as a wrong mastery/SM-2 attempt.
    if (question.markscheme == null ||
        question.markscheme!.correctAnswer.trim().isEmpty) {
      _logger.w(
        'Refusing to record attempt for question without answer key: ${question.id}',
      );
      _isSubmitting = false;
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context)!.somethingWentWrong),
          ),
        );
        // A non-gradable question must fail open (#2445): advance past it
        // so the student is never trapped with no forward control.
        _nextQuestion();
      }
      return;
    }
    final timeSpentMs = _questionStartTime != null
        ? _clock.now().difference(_questionStartTime!).inMilliseconds
        : 0;

    final studentIdResult = _studentIdService.requireStudentId();
    if (studentIdResult.isFailure) {
      _logger.w(
        'Refusing to record attempt: student identity unavailable',
        studentIdResult.error,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context)!.somethingWentWrong),
          ),
        );
        setState(() => _isSubmitting = false);
      }
      return;
    }

    final userAnswer = _currentAnswer!;
    final isCorrect = await ref.read(llmAnswerEvaluatorProvider).gradeQuestion(question, userAnswer);
    if (!mounted) return;
    if (isCorrect == null) {
      setState(() => _isSubmitting = false);
      final l10n = AppLocalizations.of(context)!;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${l10n.somethingWentWrong} ${l10n.tryAgain}'),
          action: SnackBarAction(label: l10n.skip, onPressed: () {
            if (mounted && !_isSubmitting && !_isSubmitted && _questions[_currentIndex] == question) {
              _nextQuestion();
            }
          }),
        ),
      );
      return;
    }
    setState(() => _isCorrect = isCorrect);
    final historyAnswer = answerForHistory(question, userAnswer);
    // Checkpoint before the mastery commit (#3860): if the process dies in
    // between, resuming loses at most this attempt instead of serving the
    // question again and counting it twice.
    if (isCorrect) _correctAnswers++;
    _answerRecords.add(PracticeAnswerRecord(
      questionId: question.id,
      questionType: question.type,
      isCorrect: isCorrect,
      timeSpent: Duration(milliseconds: timeSpentMs),
      userAnswer: historyAnswer,
    ));
    if (!isCorrect) _mistakeQuestionIds.add(question.id);
    _submittedByQuestionId[question.id] = _SubmittedAnswer(
      answer: historyAnswer,
      isCorrect: isCorrect,
      confidence: _currentConfidence,
    );
    _draftAnswerByQuestionId.remove(question.id);
    await _persistDraft();

    final recordResult = await _masteryRecorder.recordAttempt(
      studentId: studentIdResult.data!,
      questionId: question.id,
      subjectId: question.subjectId,
      topicId: question.topicId,
      isCorrect: isCorrect,
      timeSpentMs: timeSpentMs,
      confidence: _currentConfidence,
      userAnswer: historyAnswer,
    );
    if (recordResult.masteryOutcome == MasteryRecordOutcome.retryableFailure) {
      // Nothing was committed, so take the checkpoint back. A
      // partialNonRetryable result did commit mastery/SM-2 - rolling the
      // answer back would let the student re-submit and advance twice.
      if (isCorrect) _correctAnswers--;
      _answerRecords.removeWhere((r) => r.questionId == question.id);
      _mistakeQuestionIds.remove(question.id);
      _submittedByQuestionId.remove(question.id);
      _draftAnswerByQuestionId[question.id] = userAnswer;
      await _persistDraft();
    }

    // The mastery write performs several sequential repository
    // writes, so the screen may be disposed (parent pop, routed
    // navigation) while it is in flight. Guard the post-await
    // UI mutation like the other async paths do.
    if (!mounted) return;

    if (recordResult.masteryOutcome == MasteryRecordOutcome.retryableFailure) {
      // Nothing was persisted, so re-enabling Submit for a retry cannot
      // store a second attempt or advance SM-2 twice.
      _logger.w('Failed to record mastery attempt', recordResult.error);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(context)!.somethingWentWrong),
        ),
      );
      setState(() => _isSubmitting = false);
      return;
    }
    if (recordResult.masteryOutcome ==
        MasteryRecordOutcome.partialNonRetryable) {
      // The mastery write committed but a follow-up write failed. The answer
      // is recorded, and retrying would advance mastery/SM-2 again, so warn
      // and continue instead of re-enabling Submit.
      _logger.w('Attempt partially recorded; not retrying', recordResult.error);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(context)!.somethingWentWrong),
        ),
      );
    }

    if (!isCorrect) unawaited(_maybeQueueRetryVariant(question));

    _difficultyAdapter.recordResult(isCorrect);
    _difficultyAdapter.suggestNextDifficulty();

    setState(() {
      _isSubmitted = true;
      _isFeedbackVisible = true;
    });
    _focusNextActionAfterSubmit();
  }

  void _reorderRemainingByDifficulty() {
    if (_currentIndex >= _questions.length - 1) return;
    final remaining = _questions.sublist(_currentIndex + 1);
    remaining.sort(
      (a, b) => _difficultyAdapter.compareDifficulty(a.difficulty, b.difficulty),
    );
    _questions
      ..removeRange(_currentIndex + 1, _questions.length)
      ..addAll(remaining);
  }

  /// Optionally inserts a generated variant of [question] immediately after the
  /// current question so the student re-tests the same concept with different
  /// values instead of simply re-reading the question they got wrong. This only
  /// uses variants that have already been generated (linked via [Question.variantIds]);
  /// it never triggers LLM generation inline.
  Future<void> _maybeQueueRetryVariant(Question question) async {
    if (question.variantIds.isEmpty) return;
    // Capture the session generation, not an index: the student may
    // navigate (Next/Back, each Next also reorders/truncates the list)
    // or restart into a mistake redo while the lookup is in flight, so
    // a pre-await index is meaningless by the time the variant lands.
    final generation = _variantSessionGeneration;
    final result = await _variantService.selectVariantForRetry(question);
    if (result.isFailure || !mounted) return;
    // The list was replaced wholesale (redo/restart/fresh load) while
    // the lookup was in flight: never insert this stale variant into
    // the new list, even if the answered question id survives in it.
    if (generation != _variantSessionGeneration || _isSessionComplete) {
      return;
    }
    final variant = result.data!;
    if (variant.id == question.id) return;
    if (_queuedVariantIds.contains(variant.id)) return;
    // Re-locate the answered question in the current list and insert
    // immediately after it. If that position is before the current
    // question, shift _currentIndex so the same question stays
    // displayed with its own answer/submitted state.
    final at = _questions.indexWhere((q) => q.id == question.id);
    if (at < 0) return;
    setState(() {
      _queuedVariantIds.add(variant.id);
      // Keep the navigated-to question's transient input under its own id
      // before the insert can change which question is current (#3801).
      _saveDraftAnswer();
      final insertIndex = (at + 1).clamp(0, _questions.length);
      _questions.insert(insertIndex, variant);
      if (insertIndex <= _currentIndex) {
        // The insert shifted the displayed question forward by one; follow
        // it so the question on screen never changes silently (#3801) and
        // the variant is never swapped in as current (#1729).
        _currentIndex++;
      }
    });
    // Persist the draft saved above together with the adjusted index.
    unawaited(_persistDraft());
  }

  /// Saves the current question's unsubmitted draft answer so Back/Next
  /// navigation never loses typed input.
  void _saveDraftAnswer() {
    if (_questions.isEmpty || _currentIndex >= _questions.length) return;
    if (!_isSubmitted) {
      _draftAnswerByQuestionId[_questions[_currentIndex].id] = _currentAnswer;
    }
  }

  /// Restores the newly current question's own UI state: its submitted
  /// answer/feedback when it was already answered, otherwise its draft
  /// (or a pristine unanswered state). Must run inside setState.
  void _restoreQuestionState() {
    final question = _questions[_currentIndex];
    final submitted = _submittedByQuestionId[question.id];
    if (submitted != null) {
      _currentAnswer = submitted.answer;
      _isCorrect = submitted.isCorrect;
      _currentConfidence = submitted.confidence;
      _isSubmitted = true;
      _isFeedbackVisible = true;
    } else {
      _currentAnswer = _draftAnswerByQuestionId[question.id];
      _isSubmitted = false;
      _isFeedbackVisible = false;
      _isCorrect = false;
      _currentConfidence = 3;
    }
    _isSubmitting = false;
    _questionStartTime = _clock.now();
  }

  void _nextQuestion() {
    // One tap, one navigation: the Next (and Skip) buttons stay
    // hit-testable until the rebuild, so a second tap dispatched in
    // the same frame must be ignored instead of advancing twice
    // (dropping a question, or completing before the last is shown).
    // The guard is cleared post-frame, once the new question's buttons
    // are the ones on screen. Skip also routes here, so unlike the
    // exam screen this cannot key off _isSubmitted.
    if (_isAdvancing) return;
    _isAdvancing = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _isAdvancing = false;
    });
    _cancelVoiceCapture();
    if (_currentIndex < _questions.length - 1) {
      _reorderRemainingByDifficulty();
      _saveDraftAnswer();
      unawaited(_persistDraft());
      setState(() {
        _previousIndex = _currentIndex;
        _currentIndex++;
        _restoreQuestionState();
      });
      _scrollToTop();
    } else {
      _completeSession();
    }
  }

  /// A new question starts at the top, whatever the last one was scrolled to
  /// (#4139).
  void _scrollToTop() {
    if (_questionScroll.hasClients) _questionScroll.jumpTo(0);
  }

  void _previousQuestion() {
    _cancelVoiceCapture();
    if (_currentIndex > 0) {
      _saveDraftAnswer();
      unawaited(_persistDraft());
      setState(() {
        _previousIndex = _currentIndex;
        _currentIndex--;
        _restoreQuestionState();
      });
      _scrollToTop();
    }
  }

  /// Persists the session at most once. The in-flight flag is set before
  /// the first await so a concurrent completion tap (double-tap Next or
  /// Exit) cannot start a second write; it returns false and the caller
  /// must stay on the session. A failed write clears the flag and shows
  /// a snackbar so the next completion tap retries the save.
  Future<bool> _autoSaveSessionOnce() async {
    if (_sessionAutoSaved) return true;
    if (_isSavingSession) return false;
    _isSavingSession = true;
    // Only questions with a recorded answer were actually attempted:
    // skipped and never-reached questions must not inflate the saved
    // session's counts (#644).
    final saveResult = await _sessionService.autoSaveSession(
      // Only questions actually answered: an interrupted session must not
      // record the untouched ones as answered (#3482).
      questionsAnswered: _answerRecords.length,
      correctAnswers: _correctAnswers,
      sessionId: _draftId,
    );
    if (!mounted) return false;
    if (saveResult.isFailure) {
      _isSavingSession = false;
      _logger.w('Failed to auto-save practice session', saveResult.error);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(context)!.somethingWentWrong),
        ),
      );
      // Do not record adherence for a session that was not persisted.
      // The guard stays unset so the next completion attempt retries.
      return false;
    }
    // Only mark the session as saved once it has been persisted.
    _sessionAutoSaved = true;
    _isSavingSession = false;
    // The final row replaced the draft (same id): the draft must not come
    // back as a resumable session on the next launch.
    final draftId = _draftId;
    if (draftId != null && _draftRepoReady) {
      final deleteResult = await _draftRepo.delete(draftId);
      if (deleteResult.isFailure) {
        _logger.w('Failed to clear practice draft', deleteResult.error);
      }
    }
    return true;
  }

  Future<void> _completeSession() async {
    // Set before the first await: once the save guard releases, a second
    // Next tap would otherwise re-enter completion, record adherence
    // again and open a second review sheet (#1355).
    if (_isCompleting) return;
    setState(() => _isCompleting = true);
    try {
      if (_mistakeQuestionIds.isNotEmpty) {
        // Save session data before showing the review
        if (!await _autoSaveSessionOnce()) {
          return;
        }
        await _recordAdherence();

        final shouldFinalize = await _showMistakeReview();
        if (!shouldFinalize) return;
        if (!mounted) return;
        // Finalise in place like the mistake-free path so a session with
        // mistakes also shows the inline results screen (#2565). The
        // PracticeSessionResult pop now happens only when the student
        // leaves the results screen (see the PopScope in build).
        await _finalizeSession();
      } else {
        await _finalizeSession();
        // _finalizeSession only marks the session complete when the auto-save
        // succeeded; a failed save must not navigate to the results screen.
        // Completing only flips _isSessionComplete, so build renders the
        // results screen inline and it stays until the student leaves or
        // taps "Practice Again" — no delayed pop may dismiss it.
        if (!_isSessionComplete || !mounted) return;
      }
    } finally {
      // Control returned to the session (failed save, failed mistake
      // lookup, redo path): allow the next completion attempt. Once the
      // results screen is shown the flag stays set until a restart.
      if (!_isSessionComplete) {
        if (mounted) {
          setState(() => _isCompleting = false);
        } else {
          _isCompleting = false;
        }
      }
    }
  }

  Future<bool> _showMistakeReview() async {
    final studentIdResult = _studentIdService.requireStudentId();
    if (studentIdResult.isFailure) {
      _logger.w(
        'Cannot review mistakes: student identity unavailable',
        studentIdResult.error,
      );
      return false;
    }
    final mistakesResult = await _mistakeReviewService.getMistakesFromSession(
      studentId: studentIdResult.data!,
      subjectId: widget.args.subjectId,
      after: _sessionService.sessionStartTime,
      questionIds: {for (final r in _answerRecords) r.questionId},
    );
    if (mistakesResult.isFailure) {
      // A failed lookup is not "no mistakes": surface it and stay on
      // the session (return false) so a later Next tap retries the
      // review instead of silently finalising without it.
      _logger.w(
        'Failed to load mistakes for review',
        mistakesResult.error,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context)!.somethingWentWrong),
          ),
        );
      }
      return false;
    }
    final mistakes = mistakesResult.requireData();
    if (!mounted || mistakes.isEmpty) return true;
    final completer = Completer<bool>();
    void completeOnce(bool value) {
      if (!completer.isCompleted) completer.complete(value);
    }

    // Scrim/drag/back dismissal skips every button callback, so the
    // sheet future's completion (finalize) is the exactly-once fallback.
    unawaited(
      MistakeReviewWidget.show(
        context,
        mistakes: mistakes,
        onRedo: () {
          Navigator.pop(context);
          _startMistakeRedo(mistakes);
          completeOnce(false);
        },
        onDismiss: () {
          Navigator.pop(context);
          completeOnce(true);
        },
        // Vision §question system: a wrong answer's review must offer the next
        // remediation step — re-test the concept with an already-generated
        // variant, or book a follow-up lesson via the mentor.
        onTryVariant: (mistake) {
          Navigator.pop(context);
          _startVariantRedo(mistake);
          completeOnce(false);
        },
        onScheduleLesson: (mistake) {
          final navigator = Navigator.of(context);
          Navigator.pop(context);
          completeOnce(true);
          // Finalize the practice session first (the caller pops this screen
          // with the results), then land the student in the mentor to book a
          // remedial lesson on the weak concept.
          WidgetsBinding.instance.addPostFrameCallback((_) {
            navigator.pushNamed(AppRoutes.mentor);
          });
        },
      ).whenComplete(() => completeOnce(true)),
    );
    return completer.future;
  }

  /// Restarts a focused re-test with a fresh variant of [mistake]'s question,
  /// so the student can close the remediation loop without re-answering the
  /// exact same text (Vision: "expanded through generated variants").
  /// Prefers an already-generated variant; [QuestionVariantService]
  /// falls back to the original question when none exists.
  Future<void> _startVariantRedo(MistakeEntry mistake) async {
    _cancelVoiceCapture();
    // Invalidate any retry-variant lookup still in flight for the old
    // list before awaiting our own lookup.
    _variantSessionGeneration++;
    final result = await _variantService.selectVariantForRetry(
      mistake.question,
    );
    final question =
        result.isFailure ? mistake.question : result.requireData();
    if (!mounted) return;
    setState(() {
      _questions = [question];
      _currentIndex = 0;
      _correctAnswers = 0;
      _mistakeQuestionIds.clear();
      _answerRecords.clear();
      _submittedByQuestionId.clear();
      _draftAnswerByQuestionId.clear();
      _queuedVariantIds.clear();
      _isLoadingQuestions = false;
      _isSessionComplete = false;
      _sessionAutoSaved = false;
      _isSavingSession = false;
      _hasRecordedAdherence = false;
      _currentAnswer = null;
      _isSubmitted = false;
      _isSubmitting = false;
      _isFeedbackVisible = false;
      _isCorrect = false;
      _currentConfidence = 3;
      _questionStartTime = _clock.now();
      // The redo is a new practice period: reusing the completed session's
      // draft id would overwrite its already recorded row (#3706).
      _draftId = null;
      // A new practice period restarts elapsed: re-arm the cap throttle.
      _lastMidCapCheckSeconds = 0;
    });
    _sessionService.startTimer();
  }

  void _startMistakeRedo(List<MistakeEntry> mistakes) {
    _cancelVoiceCapture();
    // A variant lookup started for the finished session must not land
    // in this redo list (it can contain the same answered question).
    _variantSessionGeneration++;
    final redoQuestions = mistakes.map((m) => m.question).toList();
    setState(() {
      _questions = redoQuestions..shuffle();
      _currentIndex = 0;
      _correctAnswers = 0;
      _mistakeQuestionIds.clear();
      _answerRecords.clear();
      _submittedByQuestionId.clear();
      _draftAnswerByQuestionId.clear();
      _queuedVariantIds.clear();
      _isLoadingQuestions = false;
      _isSessionComplete = false;
      _sessionAutoSaved = false;
      _isSavingSession = false;
      _hasRecordedAdherence = false;
      _currentAnswer = null;
      _isSubmitted = false;
      _isSubmitting = false;
      _isFeedbackVisible = false;
      _isCorrect = false;
      _currentConfidence = 3;
      _questionStartTime = _clock.now();
      // The redo is a new practice period: reusing the completed session's
      // draft id would overwrite its already recorded row (#3706).
      _draftId = null;
      // A new practice period restarts elapsed: re-arm the cap throttle.
      _lastMidCapCheckSeconds = 0;
    });
    _sessionService.startTimer();
  }

  Map<String, double> _computeTopicBreakdown() {
    final topicMap = <String, List<bool>>{};
    for (final record in _answerRecords) {
      final question = _questions.where((q) => q.id == record.questionId).firstOrNull;
      if (question == null) continue;
      final topicKey = question.topic ?? question.topicId;
      topicMap.putIfAbsent(topicKey, () => []);
      topicMap[topicKey]!.add(record.isCorrect);
    }
    final breakdown = <String, double>{};
    for (final entry in topicMap.entries) {
      final correct = entry.value.where((v) => v).length;
      breakdown[entry.key] = entry.value.isEmpty
          ? 0.0
          : correct / entry.value.length;
    }
    return breakdown;
  }

  List<QuestionReviewData> _buildReviewData() {
    // Only questions with an answer record belong in the review: a
    // skipped / never-reached question has no record and must not be
    // shown or counted as an incorrect answer.
    final recordByQuestionId = <String, PracticeAnswerRecord>{};
    for (final record in _answerRecords) {
      recordByQuestionId.putIfAbsent(record.questionId, () => record);
    }
    return _questions
        .where((q) => recordByQuestionId.containsKey(q.id))
        .map((q) {
      final record = recordByQuestionId[q.id]!;
      return QuestionReviewData(
        question: q,
        userAnswer: record.userAnswer,
        correctAnswer: q.markscheme?.correctAnswer,
        isCorrect: record.isCorrect,
      );
    }).toList();
  }

  /// Records the session's actually-attempted questions and elapsed
  /// minutes on today's plan adherence. Returns whether the write
  /// succeeded so callers can keep the student informed: the flag is set
  /// before the first await (a retry after a failed mistake lookup
  /// re-enters _completeSession and must not double-count) and a failure
  /// is logged + surfaced instead of being silently dropped (#1354).
  Future<bool> _recordAdherence() async {
    if (_hasRecordedAdherence) return true;
    _hasRecordedAdherence = true;
    final studentIdResult = _studentIdService.requireStudentId();
    if (studentIdResult.isFailure) {
      _logger.w(
        'Cannot record adherence: student identity unavailable',
        studentIdResult.error,
      );
      _hasRecordedAdherence = false;
      return false;
    }
    final elapsedMinutes = _sessionService.elapsed.inMinutes;
    final planOrchestrator = ref.read(planOrchestratorProvider);
    final result = await planOrchestrator.recordActivity(
      studentId: studentIdResult.data!,
      // Adherence follows attempted questions only (#644): skipped or
      // never-reached questions must not be credited (#2180).
      actualQuestions: _answerRecords.length,
      actualMinutes: elapsedMinutes.clamp(1, 480),
    );
    if (result.isFailure) {
      _logger.w('Failed to record plan adherence', result.error);
      // The next completion attempt retries (#2779).
      _hasRecordedAdherence = false;
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context)!.somethingWentWrong),
          ),
        );
      }
      return false;
    }
    return true;
  }

  Future<void> _finalizeSession() async {
    if (_isSessionComplete) return;
    _sessionService.cancelTimer();
    // An answer submit may still be writing mastery/SM-2 data: await it
    // before snapshotting the counts, or the saved session (and results)
    // would miss the attempt that is about to be recorded (#2254).
    final pendingSubmit = _pendingSubmit;
    if (pendingSubmit != null) {
      try {
        await pendingSubmit;
      } catch (e) {
        _logger.w('In-flight submit failed before finalizing session', e);
      }
      if (!mounted) return;
    }
    if (!await _autoSaveSessionOnce()) {
      // Either a save is already in flight (concurrent completion tap)
      // or the save just failed (snackbar already shown): stay on the
      // session without recording adherence or navigating to results.
      // A failed save can be retried with the next completion tap.
      return;
    }
    // Await the adherence write before the results screen opens: a dropped
    // Result meant a failed write was never seen or retried (#1354).
    await _recordAdherence();
    if (mounted) {
      setState(() => _isSessionComplete = true);
    }
  }

  /// As wide as [width], or as there is room.
  static Widget _wideAs(double? width, Widget child) => width == null
      ? Expanded(child: child)
      : SizedBox(width: width, child: child);

  Future<bool> _onWillPop() async {
    if (_isSessionComplete) return true;
    final l10n = AppLocalizations.of(context)!;
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.confirmExitPractice),
        content: Text(l10n.confirmExitPracticeBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(l10n.stay),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(l10n.exit),
          ),
        ],
      ),
    );
    if (result == true) {
      await _finalizeAndExit();
    }
    return false;
  }

  /// Saves the session and, when the save succeeded, leaves it in one action
  /// with the results (#2459).
  Future<void> _finalizeAndExit() async {
    await _finalizeSession();
    if (!mounted || !_isSessionComplete) return;
    // Exit leaves the session in one action: after the save succeeded, pop
    // with the result instead of switching to the inline results screen and
    // making the student press back again.
    Navigator.pop(context, PracticeSessionResult(
      // Attempted questions only, matching the saved session (#644).
      questionsAnswered: _answerRecords.length,
      correctAnswers: _correctAnswers,
      topicBreakdown: _computeTopicBreakdown(),
    ));
  }

  void _restartSession() {
    _cancelVoiceCapture();
    _variantSessionGeneration++;
    setState(() {
      _currentIndex = 0;
      _correctAnswers = 0;
      _answerRecords.clear();
      _mistakeQuestionIds.clear();
      _submittedByQuestionId.clear();
      _draftAnswerByQuestionId.clear();
      _queuedVariantIds.clear();
      _isLoadingQuestions = true;
      _isSessionComplete = false;
      _currentAnswer = null;
      _isSubmitted = false;
      _isSubmitting = false;
      _isFeedbackVisible = false;
      _sessionAutoSaved = false;
      _isSavingSession = false;
      _isCompleting = false;
      _hasRecordedAdherence = false;
      _currentConfidence = 3;
      // The next practice period is a new draft with a new id: reusing the
      // old one would overwrite the already completed session row.
      _draftId = null;
      _resumePromptShown = true;
      // A new practice period restarts elapsed: re-arm the cap throttle.
      _lastMidCapCheckSeconds = 0;
    });
    unawaited(_loadQuestions());
    _sessionService.startTimer();
  }

  /// Discards any in-flight voice capture without applying its preview:
  /// navigation, submit and restarts must never let a stale transcript
  /// (or its timeout) land on the next question. Bumping the generation
  /// also invalidates callbacks already queued for the old capture.
  void _cancelVoiceCapture() {
    _voiceCaptureGeneration++;
    _voiceTimeout?.cancel();
    _voiceTimeout = null;
    unawaited(_voiceSubscription?.cancel() ?? Future<void>.value());
    _voiceSubscription = null;
    _voiceTranscriptionPreview = null;
    final voiceService = ref.read(voiceServiceProvider);
    if (voiceService.isListening) {
      unawaited(voiceService.stopListening());
    }
  }

  /// Announces a voice-capture state change once to screen readers (#4099).
  void _announce(String message) {
    if (!mounted) return;
    unawaited(SemanticsService.sendAnnouncement(
      View.of(context),
      message,
      Directionality.of(context),
    ));
  }

  Future<void> _useVoiceInput() async {
    final voiceService = ref.read(voiceServiceProvider);

    if (!voiceService.isAvailable) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text(AppLocalizations.of(context)!.micPermissionDenied)),
      );
      return;
    }

    if (voiceService.isListening) {
      final preview = _voiceTranscriptionPreview;
      _cancelVoiceCapture();
      _announce(AppLocalizations.of(context)!.recordingComplete);
      if (preview != null && preview.isNotEmpty && !_isSubmitted) {
        _onAnswerSelected(preview);
      }
      if (mounted) setState(() {});
      return;
    }

    final captureGeneration = ++_voiceCaptureGeneration;
    final captureIndex = _currentIndex;
    final captureQuestionId =
        _questions.isEmpty ? null : _questions[captureIndex].id;
    bool isCurrentCapture() =>
        captureGeneration == _voiceCaptureGeneration &&
        !_isSubmitted &&
        _currentIndex == captureIndex &&
        (_questions.isEmpty ||
            _questions[_currentIndex].id == captureQuestionId);

    final l10n = AppLocalizations.of(context)!;
    final listenResult = await voiceService.startListening(localeName: l10n.localeName);
    if (!isCurrentCapture()) {
      if (voiceService.isListening) {
        unawaited(voiceService.stopListening());
      }
      return;
    }
    if (listenResult.isFailure && mounted) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text(l10n.voiceStartFailed)),
      );
      return;
    }

    _announce(l10n.stopRecording);

    _voiceSubscription?.cancel();
    _voiceSubscription = voiceService.transcribedText.listen((text) {
      if (!isCurrentCapture()) return;
      if (mounted) {
        setState(() => _voiceTranscriptionPreview = text);
      }
    });

    _voiceTimeout?.cancel();
    _voiceTimeout = Timer(Timeouts.voicePracticeListen, () {
      if (!mounted || !isCurrentCapture()) return;
      final preview = _voiceTranscriptionPreview;
      _cancelVoiceCapture();
      if (preview != null && preview.isNotEmpty) {
        _onAnswerSelected(preview);
      }
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _voiceCaptureGeneration++;
    _voiceSubscription?.cancel();
    _voiceTimeout?.cancel();
    _nextActionFocusNode.dispose();
    _questionScroll.dispose();
    // Leaving the screen must never leave the microphone open: mirror
    // _cancelVoiceCapture through the service captured in initState,
    // since ref is not usable during dispose (#2107).
    if (_voiceService.isListening) {
      unawaited(_voiceService.stopListening());
    }
    _sessionService.elapsedNotifier.removeListener(_onElapsedChanged);
    _sessionService.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_topicPoolEmpty) {
      final l10n = AppLocalizations.of(context)!;
      final topicId = widget.args.topicId ?? '';
      String? topicTitle;
      for (final topic in _topics) {
        if (topic.id == topicId) {
          topicTitle = topic.title;
          break;
        }
      }
      return Scaffold(
        appBar: AppBar(
          title: N77Head(widget.args.isSpacedRepetition
              ? l10n.spacedRepetitionMode
              : l10n.practice),
        ),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  l10n.noDueQuestionsForTopic(topicTitle ?? topicId),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: _practiceWholeSubjectNow,
                  child: Text(l10n.practiceWholeSubject),
                ),
              ],
            ),
          ),
        ),
      );
    }
    if (_questions.isEmpty && !_isSessionComplete) {
      final l10n = AppLocalizations.of(context)!;
      return Scaffold(
        appBar: AppBar(
          title: N77Head(widget.args.isSpacedRepetition
              ? l10n.spacedRepetitionMode
              : l10n.practice),
        ),
        // A failed load must not look like slow loading forever (#3353):
        // the error stays visible with a retry until a new attempt starts.
        body: _loadError != null
            ? ErrorRetryWidget(
                title: l10n.practiceLoadFailed,
                retryLabel: l10n.retry,
                onRetry: _retryLoadQuestions,
              )
            : _isLoadingQuestions
                ? const LoadingIndicator()
                : Center(
                child: Padding(
                  padding: ResponsiveUtils.screenPadding(context),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.quiz_outlined,
                        size: ResponsiveUtils.emptyStateIconSize(context),
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                      SizedBox(
                        height: ResponsiveUtils.verticalSpacing(context),
                      ),
                      Text(
                        l10n.noQuestionsForSelectedSubject,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                      SizedBox(
                        height: ResponsiveUtils.verticalSpacing(context) * 2,
                      ),
                      FilledButton.icon(
                        onPressed: () => Navigator.pushNamed(
                          context,
                          AppRoutes.upload,
                          arguments: widget.args.subjectId,
                        ),
                        icon: const Icon(Icons.upload),
                        label: Text(l10n.uploadMaterials),
                      ),
                      SizedBox(
                        height: ResponsiveUtils.verticalSpacing(context),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.arrow_back),
                        label: Text(l10n.goBack),
                      ),
                    ],
                  ),
                ),
              ),
      );
    }

    if (_isSessionComplete) {
      // The results screen stays until the student acts: leaving it
      // (AppBar back / system back) pops this route with the session
      // result, while "Practice Again" restarts in place. No delayed
      // callback may pop it from under the student.
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (didPop || !mounted) return;
          Navigator.pop(context, PracticeSessionResult(
            // Attempted questions only: the review data below only holds
            // answered questions, so skipped ones must not be counted
            // here either (#644).
            questionsAnswered: _answerRecords.length,
            correctAnswers: _correctAnswers,
            topicBreakdown: _computeTopicBreakdown(),
          ));
        },
        child: PracticeResultsScreen(
          totalQuestions: _answerRecords.length,
          correctAnswers: _correctAnswers,
          answeredQuestions: _answerRecords.length,
          onPracticeAgain: _restartSession,
          topicBreakdown: _computeTopicBreakdown(),
          reviewQuestions: _buildReviewData(),
        ),
      );
    }

    final question = _questions[_currentIndex];
    final l10n = AppLocalizations.of(context)!;
    final city = N77Style.maybeOf(context) != null;
    final phone = ResponsiveUtils.breakpointOf(context).isXs;
    // In 2077 the bar shows what is done, and is empty at the beginning.
    final progress =
        (city && !_isSubmitted ? _currentIndex : _currentIndex + 1) /
        _questions.length;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final navigator = Navigator.of(context);
        final shouldPop = await _onWillPop();
        if (shouldPop && mounted) {
          navigator.pop();
        }
      },
      child: Scaffold(
      // In the interface of 2077 there is one yellow thing on a page, and here
      // that is the answer.
      floatingActionButton: city
          ? null
          : R99Style.maybeOf(context) != null
          ? R99Floating(
              onPressed: _showCreateQuestionDialog,
              tooltip: l10n.createQuestion,
              small: true,
              icon: const Icon(Icons.add),
            )
          : FloatingActionButton.small(
              onPressed: _showCreateQuestionDialog,
              tooltip: l10n.createQuestion,
              child: const Icon(Icons.add),
            ),
      appBar: AppBar(
        // The kind of the question stands on its card as well.
        title: N77Head(
          city && phone
              ? (widget.args.isSpacedRepetition ? l10n.spacedRepetitionMode : l10n.practice)
              : widget.args.isSpacedRepetition
              ? l10n.practiceModeType(l10n.spacedRepetitionMode, question.type.localizedLabel(l10n))
              : l10n.practiceModeType(l10n.practice, question.type.localizedLabel(l10n)),
          fact: _facts(l10n),
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(4),
          child: Semantics(
            liveRegion: true,
            label: l10n.sessionProgressLabel(_currentIndex + 1, _questions.length),
            child: N77Bar.or(context, LinearProgressIndicator(value: progress)),
          ),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.lightbulb_outline),
            tooltip: l10n.askTutorHelp,
            onPressed: _askTutorForHelp,
          ),
          if (city)
            IconButton(
              icon: const Icon(Icons.add),
              tooltip: l10n.createQuestion,
              onPressed: _showCreateQuestionDialog,
            ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            // With a large title they stand below it, and leave the room to the
            // question.
            if (N77Head.of(context) == null) FocusTraversalOrder(
              order: const NumericFocusOrder(1),
              child: PracticeSessionStatsBar(
                elapsedTime: _elapsedTimeFormatted ?? formatDurationFromContext(context, Duration.zero),
                correctAnswers: _correctAnswers,
                answeredCount: _answerRecords.length,
              ),
            ),
            Expanded(
              child: FocusTraversalGroup(
                policy: OrderedTraversalPolicy(),
                child: Padding(
                  // Keep the last row (Submit/Skip or Next) inside a
                  // viewport that ends above the create-question FAB, as the
                  // sibling practice screen does.
                  padding: ResponsiveUtils.screenPadding(context)
                      .add(const EdgeInsets.only(bottom: 80)),
                  child: ListView(
                    controller: _questionScroll,
                    children: [
                      Consumer(
                        builder: (context, ref, _) {
                          final reduceMotion = ref.watch(settingsProvider).reduceMotion;
                          final child = Column(
                            // Keyed by question id, not index: a retry
                            // variant inserted behind the current question
                            // shifts _currentIndex; an index key would make
                            // the AnimatedSwitcher animate the same question
                            // to itself.
                            key: ValueKey('question_${question.id}'),
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              FocusTraversalOrder(
                                order: const NumericFocusOrder(2),
                                child: PracticeSessionQuestionCard(
                                  question: question,
                                  currentAnswer: _currentAnswer,
                                  isSubmitted: _isSubmitted || _isSubmitting,
                                  isCorrect: _isSubmitted ? _isCorrect : null,
                                  isFeedbackVisible: _isFeedbackVisible,
                                  onAnswerSelected: _onAnswerSelected,
                                ),
                              ),
                              SizedBox(height: ResponsiveUtils.verticalSpacing(context) * 2),
                              if (!_isSubmitted) ...[
                                // Confidence is asked BEFORE the attempt is
                                // recorded: it feeds the mastery grade, so
                                // collecting it after submit always recorded
                                // the default 3 (#635).
                                _buildConfidenceSelector(),
                                SizedBox(height: ResponsiveUtils.verticalSpacing(context)),
                                FocusTraversalOrder(
                                  order: const NumericFocusOrder(3),
                                  child: Row(
                                    children: [
                                      _wideAs(
                                        city && !phone ? N77Key.width : null,
                                        Semantics(
                                          label: l10n.submitAnswer,
                                          child: FilledButton(
                                            onPressed: _currentAnswer?.trim().isNotEmpty == true && !_isSubmitting
                                                ? _submitAnswer
                                                : null,
                                            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                                            child: Text(l10n.submitAnswer),
                                          ),
                                        ),
                                      ),
                                      Consumer(
                                        builder: (_, ref, __) {
                                          final vs = ref.watch(voiceServiceProvider);
                                          return StreamBuilder<bool>(
                                            stream: vs.listeningState,
                                            initialData: vs.isListening,
                                            builder: (context, snapshot) {
                                              final isListening = snapshot.data ?? vs.isListening;
                                              final label = isListening
                                                  ? l10n.stopRecording
                                                  : vs.isAvailable
                                                      ? l10n.voiceInput
                                                      : l10n.voiceInputNotAvailable;
                                              return IconButton(
                                                icon: Icon(
                                                  isListening ? Icons.mic : Icons.mic_none,
                                                  color: isListening
                                                      ? Theme.of(context).colorScheme.error
                                                      : vs.isAvailable ? null : Theme.of(context).colorScheme.onSurfaceVariant,
                                                ),
                                                tooltip: label,
                                                onPressed: vs.isAvailable && !_isSubmitting ? _useVoiceInput : null,
                                              );
                                            },
                                          );
                                        },
                                      ),
                                      if (city && _currentAnswer?.trim().isNotEmpty != true) ...[
                                        const SizedBox(width: 16),
                                        TextButton(
                                          onPressed: _nextQuestion,
                                          style: TextButton.styleFrom(minimumSize: const Size(64, 48)),
                                          child: Text(l10n.skip),
                                        ),
                                      ] else if (_currentAnswer?.trim().isNotEmpty != true) ...[
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Semantics(
                                            label: l10n.skip,
                                            child: OutlinedButton(
                                              onPressed: () => _nextQuestion(),
                                              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                                              child: Text(l10n.skip),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ],
                              if (_isSubmitted)
                                Column(
                                  children: [
                                    PracticeFeedbackWidget(
                                      isCorrect: _isCorrect,
                                      explanation: question.explanation,
                                      correctAnswer: question.markscheme?.correctAnswer,
                                      steps: question.markscheme?.steps ?? const [],
                                    ),
                                    SizedBox(height: ResponsiveUtils.verticalSpacing(context)),
                                    PracticeSessionNavButtons(
                                      // Disabled on the first question: a
                                      // tappable-but-inert Previous button
                                      // gives no feedback (#2568).
                                      onPrevious: _currentIndex > 0
                                          ? _previousQuestion
                                          : null,
                                      // Disabled while completion is in
                                      // flight so a second tap cannot
                                      // re-enter it (#1355).
                                      onNext: _isCompleting ? null : _nextQuestion,
                                      nextFocusNode: _nextActionFocusNode,
                                    ),
                                  ],
                                ),
                            ],
                          );
                          if (reduceMotion) return child;
                          return AnimatedSwitcher(
              duration: Timeouts.ms100,
              switchInCurve: Curves.easeIn,
              switchOutCurve: Curves.easeOut,
                              transitionBuilder: (child, animation) {
                                final isForward = _currentIndex > _previousIndex;
                                final offset = isForward ? const Offset(0.15, 0.0) : const Offset(-0.15, 0.0);
                                return SlideTransition(
                                  position: Tween<Offset>(
                                    begin: offset,
                                    end: Offset.zero,
                                  ).animate(animation),
                                  child: FadeTransition(opacity: animation, child: child),
                                );
                              },
                              child: child,
                            );
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
      ),
    );
  }

  /// How far it is and how it goes, below a large title.
  String _facts(AppLocalizations l10n) {
    String figure(int n) => formatCompactNumber(n, l10n.localeName);
    return [
      '${figure(_currentIndex + 1)}/${figure(_questions.length)}',
      _elapsedTimeFormatted ?? formatDurationFromContext(context, Duration.zero),
      l10n.correctCountLabel(_correctAnswers),
    ].join(' · ');
  }

  Widget _buildConfidenceSelector() {
    return ConfidenceSelector(
      value: _currentConfidence,
      onChanged: (rating) => setState(() => _currentConfidence = rating),
    );
  }

  /// One-tap handoff to the AI tutor carrying the current question +
  /// attempt context so the student never has to re-describe what they're
  /// stuck on. (issues/open/practice-ask-tutor-help-missing.md)
  void _askTutorForHelp() {
    if (_questions.isEmpty || _currentIndex >= _questions.length) return;
    // The practice route stays mounted underneath the pushed tutor route, so
    // an in-flight voice capture (and its 15s timeout) would survive the push
    // and later overwrite the current answer. Every other navigation action
    // cancels capture; this one must too (#2514).
    _cancelVoiceCapture();
    final question = _questions[_currentIndex];
    final topicTitle =
        (question.topic != null && question.topic!.isNotEmpty)
            ? question.topic!
            : question.topicId;
    final attemptContext = _currentAnswer != null
        ? 'I have attempted: "${_answerPreview(answerForHistory(question, _currentAnswer!))}".'
        : 'I have not attempted an answer yet.';
    final initialPrompt =
        'I am stuck on this practice question and need help understanding '
        'it (not just the answer). Question: "${question.text}". '
        '$attemptContext '
        'Please explain the underlying concept step by step, using a '
        'different approach than the markscheme, and guide me toward the '
        'answer without giving it away directly.';

    if (!mounted) return;
    Navigator.pushNamed(
      context,
      AppRoutes.tutor,
      arguments: TutorArgs(
        topicId: question.topicId,
        topicTitle: topicTitle,
        subjectId: question.subjectId,
        initialPrompt: initialPrompt,
        contextQuestionId: question.id,
      ),
    );
  }

  String _answerPreview(String answer) {
    final trimmed = answer.trim();
    if (trimmed.length <= 80) return trimmed;
    return '${trimmed.substring(0, 77)}...';
  }

  Future<void> _showCreateQuestionDialog() async {
    final l10n = AppLocalizations.of(context)!;
    final textController = TextEditingController();
    final correctAnswerController = TextEditingController();
    final explanationController = TextEditingController();
    final optionControllers = <TextEditingController>[];
    String selectedType = QuestionType.singleChoice.name;
    String selectedTopicId = '';
    String selectedDifficulty = 'easy';
    int? selectedCorrectOption;
    final selectedCorrectOptions = <int>{};
    final selectedSourceIds = <String>{};

    optionControllers.add(TextEditingController());
    optionControllers.add(TextEditingController());

    List<Source> sourcesForSubject() {
      if (widget.args.subjectId.isEmpty) return _sources;
      return _sources.where((s) => s.subjectId == widget.args.subjectId).toList();
    }

    bool isChoiceType() =>
        selectedType == QuestionType.singleChoice.name ||
        selectedType == QuestionType.multiChoice.name;

    bool hasValidAnswerKey() {
      if (selectedType == QuestionType.singleChoice.name) {
        final correct = selectedCorrectOption;
        return correct != null &&
            correct >= 0 &&
            correct < optionControllers.length &&
            optionControllers[correct].text.trim().isNotEmpty;
      }
      if (selectedType == QuestionType.multiChoice.name) {
        return selectedCorrectOptions.isNotEmpty &&
            selectedCorrectOptions.every((i) =>
                i >= 0 &&
                i < optionControllers.length &&
                optionControllers[i].text.trim().isNotEmpty);
      }
      return correctAnswerController.text.trim().isNotEmpty;
    }

    bool canSaveQuestion() {
      if (textController.text.trim().isEmpty) return false;
      if (isChoiceType() &&
          optionControllers.any((c) => c.text.trim().isEmpty)) {
        return false;
      }
      return hasValidAnswerKey();
    }

    var isSavingQuestion = false;
    String? saveErrorMessage;

    Question? buildQuestionFromDraft() {
      final options = optionControllers
          .map((c) => c.text.trim())
          .where((s) => s.isNotEmpty)
          .toList();
      Markscheme? markscheme;
      if (selectedCorrectOption != null &&
          selectedCorrectOption! >= 0 &&
          selectedCorrectOption! < options.length) {
        markscheme = Markscheme(correctAnswer: options[selectedCorrectOption!]);
      } else if (selectedCorrectOptions.isNotEmpty) {
        final correctTexts = selectedCorrectOptions
            .where((i) => i >= 0 && i < options.length)
            .map((i) => options[i])
            .toList();
        if (correctTexts.isNotEmpty) {
          markscheme = Markscheme(correctAnswer: MultiAnswerCodec.encode(correctTexts));
        }
      } else {
        final correctAnswerText = correctAnswerController.text.trim();
        if (correctAnswerText.isNotEmpty) {
          markscheme = Markscheme(correctAnswer: correctAnswerText);
        }
      }
      if (markscheme == null) return null;

      int difficultyValue;
      switch (selectedDifficulty) {
        case 'easy':
          difficultyValue = 1;
        case 'medium':
          difficultyValue = 2;
        case 'hard':
          difficultyValue = 3;
        default:
          difficultyValue = 1;
      }

      return Question(
        id: IdGenerator.generate('question'),
        text: textController.text.trim(),
        subjectId: widget.args.subjectId,
        topicId: TopicDropdown.validId(_topics, widget.args.subjectId, selectedTopicId),
        type: QuestionType.values.firstWhere((t) => t.name == selectedType, orElse: () => QuestionType.singleChoice),
        difficulty: difficultyValue,
        options: options,
        sourceIds: selectedSourceIds.toList(),
        markscheme: markscheme,
        explanation: explanationController.text.trim().isNotEmpty ? explanationController.text.trim() : null,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );
    }

    // The dialog future completes at pop time, before the exit
    // animation removes its widgets; disposing the controllers then
    // makes the still-building dialog use disposed controllers.
    // Dispose them once the route animation is fully dismissed.
    var routeDisposalAttached = false;
    void attachRouteDisposal(BuildContext dialogContext) {
      if (routeDisposalAttached) return;
      routeDisposalAttached = true;
      ModalRoute.of(dialogContext)
          ?.animation
          ?.addStatusListener((status) {
        if (status == AnimationStatus.dismissed) {
          textController.dispose();
          correctAnswerController.dispose();
          explanationController.dispose();
          for (final c in optionControllers) {
            c.dispose();
          }
        }
      });
    }

    final result = await showDialog<Map<String, dynamic>>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setInnerState) {
            attachRouteDisposal(ctx);
            final typeDropdown = safeDropdown<String>(
              items: QuestionType.values.map((t) => DropdownMenuItem(
                value: t.name,
                child: Text(questionTypeLabel(t, l10n)),
              )),
              current: selectedType,
              fallback: QuestionType.singleChoice.name,
            );
            final difficultyDropdown = safeDropdown<String>(
              items: ['easy', 'medium', 'hard'].indexed.map((level) => DropdownMenuItem(
                value: level.$2,
                child: Text(difficultyWord(level.$1 + 1, l10n)),
              )),
              current: selectedDifficulty,
              fallback: 'easy',
            );
            return AlertDialog(
            title: Text(l10n.createQuestion),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: textController,
                    onChanged: (_) => setInnerState(() {}),
                    decoration: InputDecoration(labelText: l10n.questionText, border: const OutlineInputBorder()),
                    maxLines: 3,
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: typeDropdown.value,
                    decoration: InputDecoration(labelText: l10n.type, border: const OutlineInputBorder()),
                    items: typeDropdown.items,
                    onChanged: (v) {
                      selectedType = v ?? QuestionType.singleChoice.name;
                      setInnerState(() {});
                    },
                  ),
                  const SizedBox(height: 12),
                  TopicDropdown(
                    topics: _topics,
                    subjectId: widget.args.subjectId,
                    topicId: selectedTopicId,
                    onChanged: (id) => setInnerState(() => selectedTopicId = id),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: difficultyDropdown.value,
                    decoration: InputDecoration(
                      labelText: l10n.difficulty,
                      border: const OutlineInputBorder(),
                    ),
                    items: difficultyDropdown.items,
                    onChanged: (v) => selectedDifficulty = v ?? 'easy',
                  ),
                  if (sourcesForSubject().isNotEmpty) ...[
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      decoration: InputDecoration(
                        labelText: l10n.sources,
                        border: const OutlineInputBorder(),
                      ),
                      items: [
                        DropdownMenuItem(value: '', child: Text(l10n.none)),
                        ...sourcesForSubject().map((s) => DropdownMenuItem(
                          value: s.id,
                          child: Text(s.title),
                        )),
                      ],
                      onChanged: (v) {
                        if (v != null && v.isNotEmpty) {
                          setInnerState(() {
                            if (selectedSourceIds.contains(v)) {
                              selectedSourceIds.remove(v);
                            } else {
                              selectedSourceIds.add(v);
                            }
                          });
                        }
                      },
                    ),
                    if (selectedSourceIds.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Wrap(
                          spacing: 4,
                          runSpacing: 2,
                          children: selectedSourceIds.map((sid) {
                            final name = _sourceName(sid) ?? sid;
                            return SourceFilterChip(
                              label: name,
                              labelStyle: Theme.of(context).textTheme.labelMedium,
                              deleteIconSize: AppIconSize.small,
                              onDeleted: () => setInnerState(() => selectedSourceIds.remove(sid)),
                            );
                          }).toList(),
                        ),
                      ),
                  ],
                  if (selectedType == QuestionType.singleChoice.name ||
                      selectedType == QuestionType.multiChoice.name) ...[
                    const SizedBox(height: 16),
                    const Divider(),
                    Text(l10n.answerOptions, style: Theme.of(ctx).textTheme.titleSmall?.copyWith(fontWeight: AppWeight.emphasis)),
                    const SizedBox(height: 8),
                    if (selectedType == QuestionType.singleChoice.name)
                      RadioGroup<int?>(
                        groupValue: selectedCorrectOption,
                        onChanged: (v) => setInnerState(() => selectedCorrectOption = v),
                        child: Column(
                          children: List.generate(optionControllers.length, (i) {
                            final controller = optionControllers[i];
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Row(
                                children: [
                                  Semantics(
                                    label: l10n.markOptionCorrect(i + 1),
                                    child: Radio<int?>(value: i),
                                  ),
                                  Expanded(child: TextField(controller: controller, onChanged: (_) => setInnerState(() {}), decoration: InputDecoration(hintText: '${l10n.addOption} ${i + 1}', border: const OutlineInputBorder(), isDense: true))),
                                  if (optionControllers.length > 2)
                                    IconButton(
                                      icon: Icon(Icons.remove_circle_outline, color: Theme.of(ctx).colorScheme.error, size: AppIconSize.inline),
                                      tooltip: l10n.delete,
                                      onPressed: () {
                                        setInnerState(() {
                                          controller.dispose();
                                          optionControllers.removeAt(i);
                                          if (selectedCorrectOption == i) {
                                            selectedCorrectOption = null;
                                          } else if (selectedCorrectOption != null && selectedCorrectOption! > i) {
                                            selectedCorrectOption = selectedCorrectOption! - 1;
                                          }
                                        });
                                      },
                                    ),
                                ],
                              ),
                            );
                          }),
                        ),
                      )
                    else
                      ...List.generate(optionControllers.length, (i) {
                        final controller = optionControllers[i];
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Row(
                            children: [
                              Checkbox(
                                semanticLabel: l10n.markOptionCorrect(i + 1),
                                value: selectedCorrectOptions.contains(i),
                                onChanged: (v) => setInnerState(() {
                                  if (v == true) { selectedCorrectOptions.add(i); } else { selectedCorrectOptions.remove(i); }
                                }),
                              ),
                              Expanded(child: TextField(controller: controller, onChanged: (_) => setInnerState(() {}), decoration: InputDecoration(hintText: '${l10n.addOption} ${i + 1}', border: const OutlineInputBorder(), isDense: true))),
                              if (optionControllers.length > 2)
                                IconButton(
                                  icon: Icon(Icons.remove_circle_outline, color: Theme.of(ctx).colorScheme.error, size: AppIconSize.inline),
                                  tooltip: l10n.delete,
                                  onPressed: () {
                                    setInnerState(() {
                                      controller.dispose();
                                      optionControllers.removeAt(i);
                                      final shifted = selectedCorrectOptions
                                          .where((v) => v > i)
                                          .map((v) => v - 1)
                                          .toSet();
                                      selectedCorrectOptions.removeWhere(
                                        (v) => v >= i,
                                      );
                                      selectedCorrectOptions.addAll(shifted);
                                    });
                                  },
                                ),
                            ],
                          ),
                        );
                      }),
                    TextButton.icon(onPressed: () => setInnerState(() => optionControllers.add(TextEditingController())), icon: const Icon(Icons.add, size: AppIconSize.inline), label: Text(l10n.addOption)),
                    const Divider(),
                  ],
                  if (!isChoiceType()) ...[
                    const SizedBox(height: 12),
                    TextField(
                      key: const Key('createQuestionCorrectAnswer'),
                      controller: correctAnswerController,
                      onChanged: (_) => setInnerState(() {}),
                      decoration: InputDecoration(labelText: l10n.correctAnswer, border: const OutlineInputBorder()),
                      maxLines: 2,
                    ),
                  ],
                  const SizedBox(height: 12),
                  TextField(controller: explanationController, decoration: InputDecoration(labelText: l10n.explanation, border: const OutlineInputBorder()), maxLines: 2),
                  if (saveErrorMessage != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      saveErrorMessage!,
                      key: const Key('createQuestionSaveError'),
                      style: TextStyle(color: Theme.of(ctx).colorScheme.error),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: isSavingQuestion ? null : () => Navigator.pop(ctx),
                child: Text(l10n.cancel),
              ),
              FilledButton(
                onPressed: canSaveQuestion() && !isSavingQuestion
                    ? () async {
                        if (isSavingQuestion || !canSaveQuestion()) return;
                        final question = buildQuestionFromDraft();
                        if (question == null) {
                          _logger.w('Refusing to create question without an answer key');
                          return;
                        }
                        setInnerState(() {
                          isSavingQuestion = true;
                          saveErrorMessage = null;
                        });
                        // Save while the dialog (and its controllers) is
                        // still alive: on failure keep the typed draft so
                        // the student can retry instead of losing it.
                        final saveResult = await _questionRepo.create(question);
                        if (!ctx.mounted) return;
                        if (saveResult.isFailure) {
                          _logger.w('Failed to create question', saveResult.error);
                          setInnerState(() {
                            isSavingQuestion = false;
                            saveErrorMessage = l10n.somethingWentWrong;
                          });
                          return;
                        }
                        Navigator.pop(ctx, {'createdQuestion': question});
                      }
                    : null,
                child: Text(l10n.save),
              ),
            ],
            );
          },
        ),
      );

      if (result == null || !mounted) return;

      // The dialog only pops with a question after the repository
      // accepted it; a failed save never reaches here (the dialog
      // stays open with the draft intact instead).
      final createdQuestion = result['createdQuestion'];
      if (createdQuestion is! Question) return;
      setState(() {
        _questions.insert(_currentIndex + 1, createdQuestion);
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.questionCreated)),
      );
  }

  String? _sourceName(String sourceId) {
    return _sources.where((s) => s.id == sourceId).firstOrNull?.title;
  }
}
