// ignore_for_file: discarded_futures, unawaited_futures
import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/widgets/n77/n77_sheet.dart';
import 'package:studyking/core/theme/app_typography.dart';
import 'package:studyking/core/theme/app_icon_size.dart';
import 'package:studyking/core/theme/n77_style.dart';
import 'package:studyking/core/widgets/n77/n77_parts.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/routes/app_router.dart';
import 'package:studyking/core/services/answer_validation_service.dart';
import 'package:studyking/core/utils/number_format_utils.dart';
import 'package:studyking/core/utils/time_utils.dart';
import 'package:studyking/features/practice/providers/practice_providers.dart';
import 'package:studyking/features/questions/providers/question_providers.dart' show questionRepositoryProvider;
import 'package:studyking/features/practice/services/exam_session_service.dart';
import 'package:studyking/features/practice/services/mastery_recorder.dart';
import 'package:studyking/features/practice/services/mistake_review_service.dart';
import 'package:studyking/features/practice/data/models/session_draft.dart';
import 'package:studyking/features/practice/data/repositories/session_draft_repository.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/core/providers/service_providers.dart';
import 'package:studyking/core/services/student_id_service.dart';
import 'package:studyking/features/sessions/providers/session_providers.dart' show sessionRepositoryProvider;
import 'package:studyking/features/sessions/providers/session_providers.dart' show studyCapGuardProvider;
import 'package:studyking/features/sessions/presentation/study_cap_enforcement.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/string_extensions.dart';
import 'package:studyking/core/widgets/widgets.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/features/practice/presentation/widgets/confidence_selector.dart';
import 'package:studyking/features/practice/presentation/widgets/practice_feedback_widget.dart';
import 'package:studyking/features/practice/presentation/widgets/practice_session_question_card.dart';
import 'package:studyking/features/practice/presentation/widgets/mistake_review_widget.dart';
import 'package:studyking/features/practice/presentation/widgets/practice_session_nav_buttons.dart';

class ExamSessionScreen extends ConsumerStatefulWidget {
  final String subjectId;
  final String subjectName;

  const ExamSessionScreen({
    super.key,
    required this.subjectId,
    required this.subjectName,
  });

  @override
  ConsumerState<ExamSessionScreen> createState() => _ExamSessionScreenState();
}

class _ExamSessionScreenState extends ConsumerState<ExamSessionScreen> with WidgetsBindingObserver {
  static final Logger _logger = const Logger('ExamSessionScreen');
  late ExamSessionService _examService;
  late QuestionRepository _questionRepo;
  late MasteryRecorder _masteryRecorder;
  late StudentIdService _studentIdService;
  late final SessionDraftRepository _draftRepo;
  String? _draftId;
  bool _draftRepoReady = false;
  bool _draftRepoAttempted = false;
  bool _resumePromptShown = false;

  ExamConfig? _config;
  List<Question> _questions = [];
  List<Question> _pool = [];
  int _currentIndex = 0;
  String? _currentAnswer;
  bool _isSubmitted = false;
  bool _isSubmitting = false;
  bool _gradingUnavailable = false;
  // The in-flight _submitAnswer() future, if any. Exit/auto-submit paths
  // await this instead of calling _submitAnswer() again (which would bail
  // out on the _isSubmitting guard and mis-record the question as skipped).
  Future<void>? _pendingSubmit;
  // True while a finish/auto-submit is persisting results. finishExam
  // cancels the exam timer, which zeroes timeRemainingNotifier and
  // synchronously fires _onTimeChanged; without this guard that re-enters
  // _autoSubmitExam and appends the remaining questions as skipped a
  // second time.
  bool _isFinishingExam = false;
  // Synchronous re-entry guard for _nextQuestion: the Next button stays
  // hit-testable until the next frame rebuilds, so a second tap in the
  // same frame must not advance twice and drop a question from the
  // persisted results. Cleared in a post-frame callback.
  bool _isAdvancing = false;
  bool _isFeedbackVisible = false;
  bool _isCorrect = false;
  bool _examFinished = false;
  bool _isLoadingConfig = true;
  bool _isReloadingQuestions = false;
  bool _isExamActive = false;
  // Threshold-only time announcements for the live region (#3672): the
  // label changes at 5 min, 1 min and expiry, never on intermediate ticks
  // (per-second announcements were #3349's failure).
  String _timeAnnouncement = '';
  Duration? _lastTimeRemaining;

  /// Reentrancy guard: the cap gate awaits before the exam starts, so a
  /// second tap must not stack another dialog or start the exam twice.
  bool _isStartingExam = false;

  final List<ExamQuestionResult> _results = [];
  ExamResult? _examResult;
  DateTime? _questionStartTime;
  /// Receives focus once an answer is submitted: the Submit button that had
  /// focus is removed from the tree, so keyboard/switch users would otherwise
  /// restart navigation from the scope root (#3805).
  final FocusNode _nextActionFocusNode = FocusNode(
    debugLabel: 'ExamSessionNav next',
  );

  int _durationMinutes = 30;
  int _questionCount = 10;
  int _easyCount = 0;
  int _mediumCount = 0;
  int _hardCount = 0;

  int _currentConfidence = 3;

  @override
  void initState() {
    super.initState();
    _examService = ref.read(examSessionServiceProvider);
    _questionRepo = ref.read(questionRepositoryProvider);
    _masteryRecorder = ref.read(masteryRecorderProvider);
    _studentIdService = ref.read(studentIdServiceProvider);
    _draftRepo = ref.read(sessionDraftRepositoryProvider);
    WidgetsBinding.instance.addObserver(this);
    _lastTimeRemaining = _examService.timeRemainingNotifier.value;
    _examService.timeRemainingNotifier.addListener(_onTimeChanged);
    unawaited(_loadQuestions());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _examService.timeRemainingNotifier.removeListener(_onTimeChanged);
    // The service is a provider-owned singleton; its notifiers must
    // outlive this screen. Cancel the in-flight exam (stops the
    // timer and resets notifier values) without disposing the
    // shared notifiers, so re-entry can re-add listeners safely.
    _examService.cancelExam();
    _nextActionFocusNode.dispose();
    super.dispose();
  }

  void _onTimeChanged() {
    if (!mounted) return;
    final remaining = _examService.timeRemainingNotifier.value;
    final previous = _lastTimeRemaining;
    _lastTimeRemaining = remaining;
    if (previous != null && remaining > previous) {
      // A (re)started exam: drop any announcement from the previous run.
      _timeAnnouncement = '';
    } else if (!_isFinishingExam) {
      // Only real countdown ticks announce thresholds. finishExam zeroes the
      // notifier synchronously; that is not a 5-minute/1-minute crossing.
      final threshold = _crossedThreshold(previous, remaining);
      if (threshold != null) _timeAnnouncement = threshold;
    }
    if (_examService.isTimeUp() && _isExamActive && !_isFinishingExam) {
      _autoSubmitExam();
    }
    setState(() {});
  }

  /// The 5-minute/1-minute live-region message when [remaining] crosses one
  /// of them, else null. Expiry is announced by [_autoSubmitExam] itself, so
  /// an early-returning submission is never announced (#3672).
  String? _crossedThreshold(Duration? previous, Duration remaining) {
    if (previous == null || remaining >= previous) return null;
    final l10n = AppLocalizations.of(context)!;
    if (previous > const Duration(minutes: 1) &&
        remaining <= const Duration(minutes: 1)) {
      return l10n.examTimeOneMinuteRemaining;
    }
    if (previous > const Duration(minutes: 5) &&
        remaining <= const Duration(minutes: 5)) {
      return l10n.examTimeFiveMinutesRemaining;
    }
    return null;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.inactive:
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
      case AppLifecycleState.detached:
        // Best effort before the OS may kill the process (#3482).
        unawaited(_persistExamDraft());
      case AppLifecycleState.resumed:
        break;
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

  /// Persists the running exam (order, results so far, index, config) under
  /// one stable id so a relaunch can resume it. Saves overwrite the row
  /// instead of duplicating it.
  Future<void> _persistExamDraft() async {
    final config = _config;
    if (!_isExamActive ||
        _examFinished ||
        config == null ||
        _questions.isEmpty) {
      return;
    }
    final studentIdResult = _studentIdService.requireStudentId();
    if (studentIdResult.isFailure) {
      _logger.w(
        'Cannot persist exam draft: student identity unavailable',
        studentIdResult.error,
      );
      return;
    }
    final studentId = studentIdResult.data!;
    if (!await _ensureDraftRepo()) return;
    _draftId ??= 'exam_${_examService.examStartTime.millisecondsSinceEpoch}';
    final draft = SessionDraft(
      id: _draftId!,
      studentId: studentId,
      subjectId: widget.subjectId,
      kind: SessionDraftKind.exam,
      startedAt: _examService.examStartTime,
      updatedAt: DateTime.now(),
      currentIndex: _currentIndex,
      questionIds: [for (final q in _questions) q.id],
      answers: [
        for (final result in _results)
          SessionDraftAnswer(
            questionId: result.question.id,
            isCorrect: result.isCorrect,
            userAnswer: result.userAnswer,
            timeSpentMs: result.timeSpentMs,
            wasSkipped: result.wasSkipped,
          ),
      ],
      pendingAnswers: {
        if (!_isSubmitted && _currentAnswer != null)
          _questions[_currentIndex].id: _currentAnswer!,
      },
      examConfig: {
        'durationMinutes': config.durationMinutes,
        'questionCount': config.questionCount,
        'easyCount': config.easyCount,
        'mediumCount': config.mediumCount,
        'hardCount': config.hardCount,
        'topicIds': config.topicIds,
      },
    );
    final result = await _draftRepo.save(draft);
    if (result.isFailure) {
      _logger.w('Failed to persist exam draft', result.error);
    }
  }

  /// The finished exam replaced the draft (same id in the session history):
  /// remove it so it is not offered for resume again.
  Future<void> _clearExamDraft() async {
    final draftId = _draftId;
    if (draftId == null || !_draftRepoReady) return;
    final result = await _draftRepo.delete(draftId);
    if (result.isFailure) {
      _logger.w('Failed to clear exam draft', result.error);
    }
    _draftId = null;
  }

  /// Offers to resume an interrupted exam of this subject (same questions,
  /// results and remaining time) instead of dropping it (#3482).
  Future<void> _maybeOfferExamResume() async {
    if (_resumePromptShown || !mounted || _pool.isEmpty) return;
    _resumePromptShown = true;
    final studentIdResult = _studentIdService.requireStudentId();
    if (studentIdResult.isFailure) {
      _logger.w(
        'Cannot offer exam resume: student identity unavailable',
        studentIdResult.error,
      );
      return;
    }
    final studentId = studentIdResult.data!;
    if (!await _ensureDraftRepo()) return;
    final draftsResult = await _draftRepo.getForStudent(
      studentId,
      kind: SessionDraftKind.exam,
      subjectId: widget.subjectId,
    );
    if (draftsResult.isFailure) {
      _logger.w('Failed to read exam drafts', draftsResult.error);
      return;
    }
    final drafts = draftsResult.data!;
    if (drafts.isEmpty || !mounted) return;
    final draft = drafts.first;
    // The finished exam session reuses the draft id: an existing row means
    // the exam was already saved and the draft is stale.
    final savedResult = await ref.read(sessionRepositoryProvider).get(draft.id);
    if (savedResult.isSuccess && savedResult.data != null) {
      await _draftRepo.delete(draft.id);
      return;
    }
    if (draft.answers.isEmpty && draft.pendingAnswers.isEmpty) {
      await _draftRepo.delete(draft.id);
      return;
    }
    if (!mounted) return;
    final l10n = AppLocalizations.of(context)!;
    final examDuration = Duration(
      minutes:
          (draft.examConfig?['durationMinutes'] as int?) ?? _durationMinutes,
    );
    final isExpired =
        _examService.now.difference(draft.startedAt) >= examDuration;
    if (isExpired) {
      // A draft older than the exam's own time limit cannot be resumed as a
      // live exam: its countdown is already over, so it would auto-submit at
      // once and credit all the downtime to the session (#3707). Offer its
      // report instead, and discard only on request.
      final action = await showDialog<String>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => AlertDialog(
          title: Text(l10n.examDraftExpiredTitle),
          content: Text(l10n.examDraftExpiredBody(
            draft.answeredCount,
            draft.questionIds.length,
            examDuration.inMinutes,
          )),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'discard'),
              child: Text(l10n.discard),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, 'report'),
              child: Text(l10n.viewResults),
            ),
          ],
        ),
      );
      if (!mounted) return;
      if (action == 'report') {
        await _restoreExamDraft(draft);
      } else if (action == 'discard') {
        final deleteResult = await _draftRepo.delete(draft.id);
        if (deleteResult.isFailure) {
          _logger.w('Failed to discard expired exam draft', deleteResult.error);
        }
      }
      return;
    }
    final resume = await showDialog<bool>(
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
    if (!mounted) return;
    if (resume == true) {
      await _restoreExamDraft(draft);
    } else if (resume == false) {
      final deleteResult = await _draftRepo.delete(draft.id);
      if (deleteResult.isFailure) {
        _logger.w('Failed to discard exam draft', deleteResult.error);
      }
    }
  }

  Future<void> _restoreExamDraft(SessionDraft draft) async {
    final configJson = draft.examConfig;
    if (configJson == null) {
      await _draftRepo.delete(draft.id);
      return;
    }
    final config = ExamConfig(
      durationMinutes:
          configJson['durationMinutes'] as int? ?? _durationMinutes,
      questionCount: configJson['questionCount'] as int? ?? _questionCount,
      subjectId: widget.subjectId,
      easyCount: configJson['easyCount'] as int?,
      mediumCount: configJson['mediumCount'] as int?,
      hardCount: configJson['hardCount'] as int?,
      topicIds: (configJson['topicIds'] as List?)?.whereType<String>().toList(),
    );
    final byId = {for (final q in _pool) q.id: q};
    final ordered = <Question>[];
    for (final id in draft.questionIds) {
      final question = byId[id];
      if (question != null) ordered.add(question);
    }
    if (ordered.isEmpty) {
      await _draftRepo.delete(draft.id);
      return;
    }
    final results = <ExamQuestionResult>[];
    for (final answer in draft.answers) {
      final question = byId[answer.questionId];
      if (question == null) continue;
      results.add(
        ExamQuestionResult(
          question: question,
          userAnswer: answer.userAnswer,
          isCorrect: answer.isCorrect,
          timeSpentMs: answer.timeSpentMs,
          wasSkipped: answer.wasSkipped,
        ),
      );
    }
    final answeredIds = {for (final r in results) r.question.id};
    var index = draft.currentIndex.clamp(0, ordered.length - 1);
    // A draft saved right after a submit still points at the answered
    // question; move to the next unanswered one so it cannot be counted
    // twice.
    while (index < ordered.length - 1 &&
        answeredIds.contains(ordered[index].id)) {
      index++;
    }
    final current = ordered[index];
    final currentResult = results
        .where((r) => r.question.id == current.id)
        .toList();
    final alreadySubmitted = answeredIds.contains(current.id);
    if (!mounted) return;
    setState(() {
      _config = config;
      _durationMinutes = config.durationMinutes;
      _questionCount = config.questionCount;
      _questions = ordered;
      _results
        ..clear()
        ..addAll(results);
      _currentIndex = index;
      _currentAnswer = alreadySubmitted
          ? (currentResult.isNotEmpty ? currentResult.last.userAnswer : null)
          : draft.pendingAnswers[current.id];
      _isSubmitted = alreadySubmitted;
      _isCorrect = alreadySubmitted &&
          currentResult.isNotEmpty &&
          currentResult.last.isCorrect;
      _isFeedbackVisible = alreadySubmitted;
      _isSubmitting = false;
      _isFinishingExam = false;
      _examFinished = false;
      _isExamActive = true;
      _draftId = draft.id;
      _questionStartTime = DateTime.now();
    });
    // Resuming an in-progress draft is a continuation, not a new study
    // period: the cap gate belongs to the original start, and blocking the
    // resume would strand the exam. No second gate here (#3945).
    _examService.startExam(config, startedAt: draft.startedAt);
    // An already-expired draft opens its report directly: the countdown is
    // over, so leaving the live exam up would auto-submit on the next tick
    // with the whole downtime credited to the session (#3707).
    if (_examService.now.difference(draft.startedAt) >=
        Duration(minutes: config.durationMinutes)) {
      unawaited(_autoSubmitExam());
    }
  }

  int _totalAvailableQuestions = 0;
  /// A failed question read is tracked separately from an empty bank so the
  /// config screen can offer an error + retry instead of the upload hint
  /// (#1951).
  bool _questionsLoadFailed = false;

  Future<void> _loadQuestions() async {
    try {
      final result = await _questionRepo.getBySubject(widget.subjectId);
      if (!mounted) return;
      if (result.isFailure) {
        // A repository failure (e.g. a closed Hive box) is not an empty
        // question bank: log it and offer a retry instead of pointing the
        // student at "Upload Materials" (#869).
        _logger.w('Failed to load exam questions', result.error);
        // Leave the pool untouched (#1951): a failed refresh must not
        // discard the questions a previous read already produced.
        setState(() {
          _questionsLoadFailed = true;
          _isLoadingConfig = false;
          _isReloadingQuestions = false;
        });
        _showErrorDialog();
      } else if (result.isSuccess && result.data != null && result.data!.isNotEmpty) {
        _questionsLoadFailed = false;
        _totalAvailableQuestions = result.data!.length;
        _pool = result.data!;
        _config = _buildConfig();
        final selected = _examService.selectQuestions(
          pool: _pool,
          config: _config!,
        );
        setState(() {
          _questions = selected;
          _isLoadingConfig = false;
          _isReloadingQuestions = false;
        });
        unawaited(_maybeOfferExamResume());
      } else {
        _questionsLoadFailed = false;
        _totalAvailableQuestions = 0;
        _pool = [];
        setState(() {
          _isLoadingConfig = false;
          _isReloadingQuestions = false;
        });
        _showNoQuestionsDialog();
      }
    } catch (e) {
      _logger.w('Failed to load exam questions', e);
      if (!mounted) return;
      setState(() {
        _questionsLoadFailed = true;
        _isLoadingConfig = false;
        _isReloadingQuestions = false;
      });
      _showErrorDialog();
    }
  }

  /// Re-runs the question read from the error state (#1951).
  void _retryLoadQuestions() {
    if (!mounted || _isReloadingQuestions) return;
    setState(() {
      _isLoadingConfig = true;
      _isReloadingQuestions = true;
      _questionsLoadFailed = false;
    });
    _loadQuestions();
  }

  void _showErrorDialog() {
    final l10n = AppLocalizations.of(context)!;
    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.unknownError),
        content: Text(l10n.errorOccurred),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(dialogContext);
              _retryLoadQuestions();
            },
            child: Text(l10n.retry),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(l10n.ok),
          ),
        ],
      ),
    );
  }

  void _showNoQuestionsDialog() {
    final l10n = AppLocalizations.of(context)!;
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.noQuestionsAvailable),
        content: Text(l10n.noQuestionsForSelectedSubject),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(dialogContext);
              if (!mounted) return;
              Navigator.pushNamed(context, AppRoutes.upload,
                  arguments: widget.subjectId);
            },
            child: Text(l10n.uploadMaterials),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(l10n.ok),
          ),
        ],
      ),
    );
  }

  /// Builds the exam config from the current field values so duration,
  /// question-count and difficulty choices made on the config screen reach
  /// the timer, the question selection and the persisted result. Called both
  /// when the pool loads (initial selection) and when the exam starts
  /// (authoritative snapshot) so later field edits are never ignored.
  ExamConfig _buildConfig() => ExamConfig(
        durationMinutes: _durationMinutes,
        questionCount: _questionCount,
        subjectId: widget.subjectId,
        easyCount: _easyCount > 0 ? _easyCount : null,
        mediumCount: _mediumCount > 0 ? _mediumCount : null,
        hardCount: _hardCount > 0 ? _hardCount : null,
      );

  Future<void> _startExam() async {
    if (_pool.isEmpty || _isStartingExam) return;
    _isStartingExam = true;
    try {
      // The Daily Study Cap also covers exams (#3945): check before the
      // timer starts so an exhausted cap is surfaced instead of silently
      // ignored.
      final capAllowsStart = await enforceStudyCapBeforeStart(
        context,
        guard: ref.read(studyCapGuardProvider),
        additionalMinutes: _durationMinutes,
        plannedMinutes: _durationMinutes,
      );
      if (!capAllowsStart || !mounted) return;
      // Rebuild from the live fields: duration chips and difficulty sliders
      // only mutate the fields, so reusing the load-time snapshot would run
      // the exam with stale duration/questions.
      _config = _buildConfig();
      _questions = _examService.selectQuestions(pool: _pool, config: _config!);
      if (_questions.isEmpty) return;
      _examService.startExam(_config!);
      setState(() {
        // A restart from the results screen must not inherit the previous
        // run: stale results would be persisted again on the next finish and
        // the finished flags would keep the results screen on top (#750).
        _results.clear();
        _examResult = null;
        _examFinished = false;
        _isExamActive = true;
        _currentIndex = 0;
        _currentAnswer = null;
        _isSubmitted = false;
        _isSubmitting = false;
        _pendingSubmit = null;
        _isFinishingExam = false;
        _isFeedbackVisible = false;
        // A fresh attempt starts from the neutral confidence (#635).
        _currentConfidence = 3;
        _questionStartTime = DateTime.now();
        // A fresh exam is a fresh draft: never overwrite the previous one.
        _draftId = null;
      });
    } finally {
      _isStartingExam = false;
    }
  }

  void _onAnswerSelected(String? answer) {
    if (_isSubmitting || _isSubmitted) return;
    setState(() {
      _currentAnswer = answer;
      _gradingUnavailable = false;
    });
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
    // let the exit path record an answered question as skipped.
    final inFlight = _pendingSubmit;
    if (inFlight != null) {
      await inFlight;
      return;
    }
    // '' / whitespace is not an answer: never record it as an attempt.
    if (_currentAnswer?.trim().isNotEmpty != true ||
        _questions.isEmpty ||
        _isSubmitting ||
        _isSubmitted) {
      return;
    }
    // The submit button stays disabled until the awaited mastery write
    // completes, so guard the async window: a fast second tap must not
    // append the result and record the attempt a second time.
    final future = _submitAnswerInternal();
    _pendingSubmit = future;
    try {
      await future;
    } finally {
      if (identical(_pendingSubmit, future)) _pendingSubmit = null;
    }
  }

  Future<void> _submitAnswerInternal() async {
    setState(() {
      _isSubmitting = true;
      _gradingUnavailable = false;
    });
    final question = _questions[_currentIndex];
    final userAnswer = _currentAnswer!;
    final timeSpentMs = _computeTimeSpent();

    // A question without an answer key can never be graded; mirror the
    // practice screen and refuse to record it as a wrong mastery/SM-2
    // attempt. Feedback still shows and the student can move on, and the
    // exam result keeps exactly one entry for this question.
    if (question.markscheme == null ||
        question.markscheme!.correctAnswer.normalized.isEmpty) {
      _logger.w(
        'Refusing to record attempt for question without answer key: ${question.id}',
      );
      if (!mounted) return;
      _results.add(ExamQuestionResult(
        question: question,
        userAnswer: answerForHistory(question, userAnswer),
        isCorrect: false,
        timeSpentMs: timeSpentMs,
        wasSkipped: true,
      ));
      setState(() {
        _isSubmitted = true;
        _isFeedbackVisible = true;
        _isSubmitting = false;
      });
      _focusNextActionAfterSubmit();
      unawaited(_persistExamDraft());
      return;
    }

    final studentIdResult = _studentIdService.requireStudentId();
    if (studentIdResult.isFailure) {
      _logger.w(
        'Refusing to record attempt: student identity unavailable',
        studentIdResult.error,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppLocalizations.of(context)!.somethingWentWrong)),
      );
      setState(() => _isSubmitting = false);
      return;
    }

    final isCorrect = await ref.read(llmAnswerEvaluatorProvider).gradeQuestion(question, userAnswer);
    if (!mounted) return;
    if (isCorrect == null) {
      setState(() {
        _isSubmitting = false;
        _gradingUnavailable = true;
      });
      final l10n = AppLocalizations.of(context)!;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${l10n.somethingWentWrong} ${l10n.tryAgain}')),
      );
      return;
    }
    setState(() => _isCorrect = isCorrect);
    // The attempt id must be stable across a resume of this draft: the
    // draft id is derived from the exam start time (persisted in the draft),
    // so a retry of this same answer after a process death carries the same
    // id and MasteryRecorder skips the duplicate SM-2/mastery write (#3927).
    _draftId ??= 'exam_${_examService.examStartTime.millisecondsSinceEpoch}';
    final attemptId = '${_draftId}_${question.id}';
    // Checkpoint before the mastery commit (#3860): if the process dies in
    // between, resuming loses at most this attempt instead of asking again
    // and counting it twice.
    final result = ExamQuestionResult(
      question: question,
      userAnswer: answerForHistory(question, userAnswer),
      isCorrect: isCorrect,
      timeSpentMs: timeSpentMs,
      wasSkipped: false,
    );
    _results.add(result);
    await _persistExamDraft();
    // Nothing was committed, so take the checkpoint back.
    Future<void> discardCheckpoint() {
      _results.remove(result);
      return _persistExamDraft();
    }
    Result<void> recordResult;
    try {
      recordResult = await _masteryRecorder.recordAttempt(
        studentId: studentIdResult.data!,
        questionId: question.id,
        subjectId: question.subjectId,
        topicId: question.topicId,
        isCorrect: isCorrect,
        timeSpentMs: timeSpentMs,
        confidence: _currentConfidence,
        userAnswer: answerForHistory(question, userAnswer),
        attemptId: attemptId,
      );
    } catch (e) {
      _logger.w('Failed to record mastery attempt', e);
      await discardCheckpoint();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppLocalizations.of(context)!.somethingWentWrong)),
      );
      setState(() => _isSubmitting = false);
      return;
    }

    // Only a retryable failure persisted nothing. A partialNonRetryable
    // result already committed mastery/SM-2, so the checkpoint must stay:
    // discarding it would drop a committed answer from the draft and let the
    // student answer it again (double-advancing mastery).
    if (recordResult.masteryOutcome == MasteryRecordOutcome.retryableFailure) {
      await discardCheckpoint();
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
        SnackBar(content: Text(AppLocalizations.of(context)!.somethingWentWrong)),
      );
      setState(() => _isSubmitting = false);
      return;
    }
    if (recordResult.masteryOutcome ==
        MasteryRecordOutcome.partialNonRetryable) {
      // The mastery write committed but a follow-up write failed: the answer
      // is recorded and a retry would advance SM-2 again. Warn and continue.
      _logger.w('Attempt partially recorded; not retrying', recordResult.error);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppLocalizations.of(context)!.somethingWentWrong)),
      );
    }

    setState(() {
      _isSubmitted = true;
      _isFeedbackVisible = true;
      _isSubmitting = false;
    });
    _focusNextActionAfterSubmit();
    // Again, now that the draft no longer lists this answer as pending.
    unawaited(_persistExamDraft());
  }

  void _nextQuestion() {
    // One tap, one navigation. The first call clears _isSubmitted
    // synchronously (setState runs immediately) and sets _isAdvancing,
    // so a second tap dispatched before the rebuild — while the old
    // Next button is still hit-testable — is ignored instead of
    // skipping a question out of _results. _isAdvancing is cleared
    // post-frame, once the new question's buttons are on screen.
    if (_isAdvancing || !_isSubmitted) return;
    _isAdvancing = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _isAdvancing = false;
    });
    if (_currentIndex < _questions.length - 1) {
      setState(() {
        _currentIndex++;
        _gradingUnavailable = false;
        _currentAnswer = null;
        _isSubmitted = false;
        _isSubmitting = false;
        _isFeedbackVisible = false;
        _currentConfidence = 3;
        _questionStartTime = DateTime.now();
      });
    } else {
      _finishExam();
    }
  }

  Future<void> _finishExam() async {
    if (_config == null || _isFinishingExam) return;
    _isFinishingExam = true;
    await _saveExam(autoSubmitted: false);
  }

  Future<void> _saveExam({required bool autoSubmitted}) async {
    // Only the save snapshot includes unanswered questions. A failed save
    // leaves the active exam free to accept answers or retry (#1352, #3567).
    final remaining = _questions.skip(_currentIndex + (_isSubmitted ? 1 : 0));
    final finishResult = await _examService.finishExam(
      config: _config!,
      questionResults: List<ExamQuestionResult>.unmodifiable([
        ..._results,
        for (final question in remaining)
          ExamQuestionResult(
            question: question,
            userAnswer: null,
            isCorrect: false,
            timeSpentMs: 0,
            wasSkipped: true,
          ),
      ]),
      autoSubmitted: autoSubmitted,
    );
    if (!mounted) return;
    if (finishResult.isFailure) {
      _isFinishingExam = false;
      _logger.w('Failed to finish exam', finishResult.error);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context)!.somethingWentWrong),
            // An expired exam has no Next button left to press, so the
            // failed auto-submit offers its own retry (#4240).
            action: autoSubmitted
                ? SnackBarAction(
                    label: AppLocalizations.of(context)!.retry,
                    onPressed: () => unawaited(_autoSubmitExam()),
                  )
                : null,
          ),
        );
      }
      return;
    }
    setState(() {
      _examResult = finishResult.data;
      _examFinished = true;
      _isExamActive = false;
    });
    await _clearExamDraft();
  }

  Future<void> _autoSubmitExam() async {
    if (_config == null || !_isExamActive || _isFinishingExam) return;
    _isFinishingExam = true;
    // The submission really starts here: announce it once. The early
    // returns above must never announce a submission that did not
    // happen (#3672); the caller's setState renders this label.
    _timeAnnouncement = AppLocalizations.of(context)!.examTimeUpSubmitting;

    // Timer expiry during an in-flight submit: await that mastery write
    // before snapshotting skipped entries. Without this, _isSubmitted is
    // still false, the current question is recorded as skipped, and the
    // late submit appends its real result after finishExam has already
    // persisted an unmodifiable copy — duplicating/misrecording it.
    // Awaiting the pending future (not starting a new submit) mirrors
    // _onWillPop for the in-flight case only. If the awaited submit
    // failed, _isSubmitted stays false and the loop below records the
    // current question as skipped exactly once.
    final pendingSubmit = _pendingSubmit;
    if (pendingSubmit != null) {
      try {
        await pendingSubmit;
      } catch (e) {
        _logger.w('In-flight submit failed before auto-submit', e);
      }
      if (!mounted) return;
    }

    await _saveExam(autoSubmitted: true);
  }

  /// Results-screen "Practice Again": restart the exam in place when there
  /// is nothing to review, otherwise open the mistake sheet whose Redo
  /// restarts it. The button must always do what its label says (#750).
  void _practiceAgain() {
    final mistakes = _results
        .where((r) => !r.isCorrect && !r.wasSkipped)
        .map((r) => MistakeEntry(
              question: r.question,
              correctAnswer: r.question.markscheme?.correctAnswer ?? '',
              explanation: r.question.explanation,
              userAnswer: r.userAnswer,
            ))
        .toList();
    if (mistakes.isEmpty) {
      if (_pool.isEmpty) {
        unawaited(_loadQuestions());
      } else {
        unawaited(_startExam());
      }
      return;
    }
    MistakeReviewWidget.show(
      context,
      mistakes: mistakes,
      onRedo: () {
        Navigator.pop(context);
        unawaited(_startExam());
      },
      onDismiss: () => Navigator.pop(context),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;

    if (_isLoadingConfig) {
      return Scaffold(
        appBar: AppBar(title: N77Head(l10n.practiceMode)),
        body: const LoadingIndicator(),
      );
    }

    if (!_isExamActive && !_examFinished) {
      return _buildConfigScreen(l10n);
    }

    if (_examFinished) {
      return _buildResultsScreen(l10n);
    }

    final question = _questions[_currentIndex];
    final progress = (_currentIndex + 1) / _questions.length;
    final timeRemaining = _examService.timeRemainingNotifier.value;
    final isTimeCritical = timeRemaining.inMinutes < 5;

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
      appBar: AppBar(
        title: N77Head(
          l10n.practiceMode,
          fact: _questions.isEmpty
              ? null
              : l10n.flashcardProgress(_currentIndex + 1, _questions.length),
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(4),
          child: Semantics(
            liveRegion: true,
            label: l10n.examProgressLabel(_currentIndex + 1, _questions.length),
            child: N77Bar.or(context, LinearProgressIndicator(value: progress)),
          ),
        ),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    '${_currentIndex + 1}/${_questions.length}',
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(fontWeight: AppWeight.title),
                  ),
                  Row(
                    children: [
                      Icon(
                        Icons.timer,
                        size: AppIconSize.small,
                        color: isTimeCritical
                            ? Theme.of(context).colorScheme.error
                            : null,
                      ),
                      if (isTimeCritical) ...[
                        const SizedBox(width: 4),
                        // Non-color cue for low time (#3672): the red tint
                        // alone is not perceivable by every student.
                        Icon(
                          Icons.warning_amber_rounded,
                          size: AppIconSize.small,
                          color: Theme.of(context).colorScheme.error,
                          semanticLabel: l10n.examTimeCritical,
                        ),
                      ],
                      const SizedBox(width: 4),
                      Text(
                        formatDurationFromContext(context, timeRemaining),
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          fontWeight: AppWeight.title,
                          color: isTimeCritical
                              ? Theme.of(context).colorScheme.error
                              : null,
                        ),
                      ),
                      // Threshold announcements only (#3672): the label
                      // changes at 5 min, 1 min and expiry, never per tick,
                      // so the ticking Text stays out of the live region.
                      Semantics(
                        key: const Key('exam_time_live_region'),
                        liveRegion: true,
                        label: _timeAnnouncement,
                        child: const SizedBox.shrink(),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                // A new question starts at the top (#4139).
                key: ValueKey(_currentIndex),
                padding: ResponsiveUtils.screenPadding(context),
                children: [
                  PracticeSessionQuestionCard(
                    // Per-question key (as on the practice screen): without
                    // it Flutter reuses the card/canvas element and State
                    // for the next question, bleeding strokes and vision
                    // preview/failure state across questions.
                    key: ValueKey('question_${question.id}_$_currentIndex'),
                    question: question,
                    currentAnswer: _currentAnswer,
                    isSubmitted: _isSubmitted || _isSubmitting,
                    isCorrect: _isSubmitted && !_results.last.wasSkipped ? _isCorrect : null,
                    isFeedbackVisible: _isFeedbackVisible,
                    onAnswerSelected: _onAnswerSelected,
                  ),
                  SizedBox(height: ResponsiveUtils.verticalSpacing(context) * 2),
                  // Confidence is asked BEFORE the attempt is recorded: it
                  // feeds the mastery grade, so collecting it after submit
                  // always recorded the default 3 (#635). The mastery attempt
                  // is recorded with it at submit time, so changing it
                  // afterwards could never reach the persisted attempt
                  // (#2105).
                  if (!_isSubmitted) ...[
                    _buildConfidenceSelector(),
                    SizedBox(height: ResponsiveUtils.verticalSpacing(context)),
                    _placed(FilledButton(
                      onPressed: _currentAnswer?.trim().isNotEmpty == true && !_isSubmitting
                          ? _submitAnswer
                          : null,
                      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                      child: Text(l10n.submitAnswer),
                    )),
                    if (_gradingUnavailable)
                      TextButton(
                        onPressed: () {
                          _results.add(ExamQuestionResult(
                            question: question,
                            userAnswer: answerForHistory(question, _currentAnswer!),
                            isCorrect: false,
                            timeSpentMs: _computeTimeSpent(),
                            wasSkipped: true,
                          ));
                          setState(() {
                            _isSubmitted = true;
                            _gradingUnavailable = false;
                          });
                          _nextQuestion();
                        },
                        child: Text(l10n.skip),
                      ),
                  ],
                    if (_isSubmitted)
                    Column(
                      children: [
                        if (_results.last.wasSkipped)
                          Text(l10n.markschemeUnavailable)
                        else
                          PracticeFeedbackWidget(
                            isCorrect: _isCorrect,
                            explanation: question.explanation,
                          ),
                        SizedBox(height: ResponsiveUtils.verticalSpacing(context)),
                        PracticeSessionNavButtons(
                          onPrevious: null,
                          onNext: _nextQuestion,
                          nextFocusNode: _nextActionFocusNode,
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
      ),
    );
  }

  Future<bool> _onWillPop() async {
    if (!_isExamActive || _examFinished) return true;
    if (_isFinishingExam) return false;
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
    if (!mounted || _isFinishingExam || !_isExamActive) return false;
    if (result == true) {
      if (_currentAnswer?.trim().isNotEmpty == true &&
          !_isSubmitted &&
          !_gradingUnavailable) {
        // Await the in-flight submit (or start one now) before deciding
        // the current question's outcome. Previously this returned
        // immediately while a submit was pending, or after a failed
        // mastery write, and the save snapshot then recorded the answered
        // question as skipped.
        await _submitAnswer();
        if (!mounted) return false;
        if (!_isSubmitted && !_gradingUnavailable) {
          // The submit failed (or never recorded): keep the exam open so
          // the student can retry Submit instead of persisting the
          // answered question as skipped.
          _logger.w(
              'Keeping exam open on exit: current answer was not submitted');
          return false;
        }
      }
      await _finishExam();
      return false;
    }
    return false;
  }

  Widget _title(AppLocalizations l10n) => N77Head.of(context) == null
      ? Text(l10n.practiceModeWithSubject(l10n.practiceMode, widget.subjectName))
      : N77Head(l10n.examConfiguration, fact: widget.subjectName);

  Widget _buildConfigScreen(AppLocalizations l10n) {
    if (_questionsLoadFailed) {
      // The read failed, the bank is not empty (#1951): retry the read
      // instead of offering Upload as if there were no questions.
      return Scaffold(
        appBar: AppBar(title: _title(l10n)),
        body: ErrorRetryWidget(
          title: l10n.somethingWentWrong,
          retryLabel: l10n.retry,
          retrying: _isReloadingQuestions,
          onRetry: _retryLoadQuestions,
        ),
      );
    }
    if (_totalAvailableQuestions == 0) {
      return Scaffold(
        appBar: AppBar(title: _title(l10n)),
        body: Center(
          child: Padding(
            padding: ResponsiveUtils.screenPadding(context),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.quiz_outlined, size: AppIconSize.display,
                    color: Theme.of(context).colorScheme.primaryContainer),
                SizedBox(height: ResponsiveUtils.verticalSpacing(context)),
                Text(l10n.noQuestionsPracticeHint,
                    textAlign: TextAlign.center),
                SizedBox(height: ResponsiveUtils.verticalSpacing(context) * 2),
                FilledButton.icon(
                  onPressed: () => Navigator.pushNamed(context, AppRoutes.upload,
                      arguments: widget.subjectId),
                  icon: const Icon(Icons.upload),
                  label: Text(l10n.uploadMaterials),
                ),
              ],
            ),
          ),
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(title: _title(l10n)),
      body: Stack(
        children: [
          SingleChildScrollView(
        padding: ResponsiveUtils.screenPadding(context),
        physics: const AlwaysScrollableScrollPhysics(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // In a large title it is said already.
            if (N77Head.of(context) == null) ...[
              Text(
                l10n.examConfiguration,
                style: Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight: AppWeight.emphasis),
              ),
              SizedBox(height: ResponsiveUtils.verticalSpacing(context) * 2),
            ],
            _buildDurationSelector(),
            SizedBox(height: ResponsiveUtils.verticalSpacing(context) * 2),
            _buildQuestionCountSelector(),
            SizedBox(height: ResponsiveUtils.verticalSpacing(context) * 2),
            _buildDifficultySelector(l10n),
            SizedBox(height: ResponsiveUtils.verticalSpacing(context) * 3),
            N77Key.or(
              context,
              FilledButton.icon(
                onPressed: _questions.isEmpty || _isReloadingQuestions ? null : _startExam,
                icon: _isReloadingQuestions
                    ? ResponsiveUtils.loaderInTouchTarget()
                    : const Icon(Icons.play_arrow),
                label: Text(l10n.startExam),
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
              ),
            ),
          ],
        ),
      ),
          if (_isReloadingQuestions)
            const LinearProgressIndicator(),
        ],
      ),
    );
  }

  Widget _buildDurationSelector() {
    final l10n = AppLocalizations.of(context)!;
    const durations = [15, 30, 45, 60];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(l10n.examDuration, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: AppWeight.title)),
        SizedBox(height: ResponsiveUtils.verticalSpacing(context)),
        Wrap(
          spacing: 8,
          children: durations.map((d) => ChoiceChip(
            label: Text(l10n.durationMinutes(d)),
            selected: _durationMinutes == d,
            onSelected: (_) => setState(() => _durationMinutes = d),
            visualDensity: VisualDensity.standard,
          )).toList(),
        ),
      ],
    );
  }

  Widget _buildDifficultySelector(AppLocalizations l10n) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(l10n.difficultyDistribution,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: AppWeight.title)),
        SizedBox(height: ResponsiveUtils.verticalSpacing(context)),
        Text(l10n.difficultyDistributionHint,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant)),
        SizedBox(height: ResponsiveUtils.verticalSpacing(context)),
        _buildDifficultySlider(
          label: l10n.easyQuestions,
          value: _easyCount,
          onChanged: (v) => setState(() => _easyCount = v),
          color: Theme.of(context).colorScheme.primary,
        ),
        _buildDifficultySlider(
          label: l10n.mediumQuestions,
          value: _mediumCount,
          onChanged: (v) => setState(() => _mediumCount = v),
          color: Theme.of(context).colorScheme.tertiary,
        ),
        _buildDifficultySlider(
          label: l10n.hardQuestions,
          value: _hardCount,
          onChanged: (v) => setState(() => _hardCount = v),
          color: N77Style.lowOf(context),
        ),
        SizedBox(height: ResponsiveUtils.verticalSpacing(context) / 2),
        Text(
          '${l10n.totalSelected}: ${formatCompactNumber(_easyCount + _mediumCount + _hardCount, l10n.localeName)} / ${formatCompactNumber(_questionCount, l10n.localeName)}',
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: (_easyCount + _mediumCount + _hardCount) > _questionCount
                  ? Theme.of(context).colorScheme.error
                  : Theme.of(context).colorScheme.onSurfaceVariant,
              fontWeight: AppWeight.medium),
        ),
        if (_easyCount + _mediumCount + _hardCount == 0)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              l10n.difficultyRandomDistribution,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.primary,
                fontStyle: FontStyle.italic,
              ),
            ),
          ),
        if (_easyCount + _mediumCount + _hardCount > 0 &&
            _easyCount + _mediumCount + _hardCount < _questionCount)
          Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                l10n.questionsRemainingCount(formatCompactNumber(_questionCount - (_easyCount + _mediumCount + _hardCount), l10n.localeName)),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.tertiary,
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildDifficultySlider({
    required String label,
    required int value,
    required ValueChanged<int> onChanged,
    required Color color,
  }) {
    final l10n = AppLocalizations.of(context)!;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(
              // In 2077 the three of them begin at one line.
              minWidth: N77Style.maybeOf(context) == null
                  ? 0
                  : MediaQuery.textScalerOf(context).scale(64),
              maxWidth: math.max(
                MediaQuery.sizeOf(context).width * 0.3,
                MediaQuery.textScalerOf(context).scale(64),
              ),
            ),
            child: Text(label, style: Theme.of(context).textTheme.bodyMedium),
          ),
          Expanded(
            child: MergeSemantics(
              child: Semantics(
                label: label,
                slider: true,
                value: formatDecimal(value.clamp(0, _questionCount).toDouble(), l10n.localeName, minFractionDigits: 0, maxFractionDigits: 0),
                child: Slider(
                  // Defensive clamp: a difficulty count must never exceed the
                  // selected question count or the Slider(value > max) assert
                  // fires. The question-count selector clamps the state too.
                  value: value.clamp(0, _questionCount).toDouble(),
                  min: 0,
                  max: _questionCount.toDouble(),
                  divisions: _questionCount,
                  activeColor: color,
                  onChanged: (v) => onChanged(v.round()),
                ),
              ),
            ),
          ),
          SizedBox(
            width: 32,
            child: Text(formatDecimal(value.clamp(0, _questionCount).toDouble(), l10n.localeName, minFractionDigits: 0, maxFractionDigits: 0),
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(fontWeight: AppWeight.emphasis)),
          ),
        ],
      ),
    );
  }

  Widget _buildQuestionCountSelector() {
    final l10n = AppLocalizations.of(context)!;
    const counts = [5, 10, 15, 20, 30];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(l10n.numberOfQuestions, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: AppWeight.title)),
        SizedBox(height: ResponsiveUtils.verticalSpacing(context)),
        Wrap(
          spacing: 8,
          children: counts.map((c) => ChoiceChip(
            // One figure is as wide as two, or it would not begin at the line.
            label: ConstrainedBox(
              constraints: BoxConstraints(
                minWidth: N77Style.maybeOf(context) == null ? 0 : 20,
              ),
              child: Text(
                formatDecimal(c.toDouble(), l10n.localeName, minFractionDigits: 0, maxFractionDigits: 0),
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 13, fontWeight: AppWeight.title),
              ),
            ),
            selected: _questionCount == c,
            onSelected: (_) => {
              setState(() {
                _questionCount = c;
                // Clamp difficulty counts so none exceeds the new total;
                // otherwise the sliders build with value > max and crash.
                _easyCount = _easyCount.clamp(0, c);
                _mediumCount = _mediumCount.clamp(0, c);
                _hardCount = _hardCount.clamp(0, c);
                _isReloadingQuestions = true;
              }),
              _loadQuestions(),
            },
            visualDensity: VisualDensity.standard,
          )).toList(),
        ),
      ],
    );
  }

  Widget _placed(Widget key) =>
      N77Style.maybeOf(context) == null ? key : N77Key(child: key);

  Widget _buildConfidenceSelector() {
    return ConfidenceSelector(
      value: _currentConfidence,
      onChanged: (rating) => setState(() => _currentConfidence = rating),
    );
  }

  Widget _buildResultsScreen(AppLocalizations l10n) {
    final result = _examResult!;
    final averageTimeMs = result.averageTimePerQuestionMs;
    return Scaffold(
      appBar: AppBar(title: N77Head(l10n.sessionResults)),
      body: SingleChildScrollView(
        padding: ResponsiveUtils.screenPadding(context),
        physics: const AlwaysScrollableScrollPhysics(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // The results also replace the exam when its time is up, so the
            // heading announces them (#4130).
            Semantics(
              container: true,
              header: true,
              liveRegion: true,
              child: Text(
                l10n.practiceComplete,
                style: Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight: AppWeight.emphasis),
              ),
            ),
            SizedBox(height: ResponsiveUtils.verticalSpacing(context) * 2),
            _buildResultRow(l10n.totalQuestions, formatDecimal(result.questionResults.length.toDouble(), l10n.localeName, minFractionDigits: 0, maxFractionDigits: 0)),
            _buildResultRow(l10n.correctAnswers, formatDecimal(result.totalCorrect.toDouble(), l10n.localeName, minFractionDigits: 0, maxFractionDigits: 0)),
            _buildResultRow(l10n.incorrectLabel, formatDecimal(result.totalIncorrect.toDouble(), l10n.localeName, minFractionDigits: 0, maxFractionDigits: 0)),
            _buildResultRow(l10n.skippedLabel, formatDecimal(result.totalSkipped.toDouble(), l10n.localeName, minFractionDigits: 0, maxFractionDigits: 0)),
            _buildResultRow(
              l10n.accuracy,
              formatPercent(result.accuracy * 100, l10n.localeName, minFractionDigits: 0, maxFractionDigits: 0),
            ),
            _buildResultRow(l10n.avgTimePerQuestion, _formatDurationMs(averageTimeMs.round())),
            if (result.wasAutoSubmitted)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  l10n.examAutoSubmitted,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            SizedBox(height: ResponsiveUtils.verticalSpacing(context)),
            Text(
              l10n.examResultsSrsImpact(result.questionResults.length),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            SizedBox(height: ResponsiveUtils.verticalSpacing(context) * 2),
            if (result.topicBreakdown.isNotEmpty) ...[
              Text(
                l10n.topicBreakdown,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: AppWeight.title),
              ),
              SizedBox(height: ResponsiveUtils.verticalSpacing(context)),
              ...result.topicBreakdown.entries.map((e) => _buildResultRow(
                e.key,
                formatPercent(e.value * 100, l10n.localeName, minFractionDigits: 0, maxFractionDigits: 0),
              )),
              SizedBox(height: ResponsiveUtils.verticalSpacing(context) * 2),
            ],
            Text(
              l10n.questionsAtAGlance,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: AppWeight.title),
            ),
            SizedBox(height: ResponsiveUtils.verticalSpacing(context)),
            ...result.questionResults.map((qr) {
              final timeStr = _formatDurationMs(qr.timeSpentMs);
              final isSlow = averageTimeMs > 0 &&
                  qr.timeSpentMs > averageTimeMs * 1.5 &&
                  !qr.wasSkipped;
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  children: [
                    Icon(
                      qr.isCorrect ? Icons.check_circle : Icons.cancel,
                      semanticLabel: qr.wasSkipped
                          ? l10n.skippedLabel
                          : qr.isCorrect
                              ? l10n.correctFeedback
                              : l10n.incorrectFeedback,
                      size: AppIconSize.small,
                      color: qr.isCorrect
                          ? Theme.of(context).colorScheme.primary
                          : Theme.of(context).colorScheme.error,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        qr.question.text.length > 60
                            ? '${qr.question.text.substring(0, 60)}...'
                            : qr.question.text,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      timeStr,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        fontWeight: isSlow ? AppWeight.emphasis : null,
                        color: isSlow
                            ? Theme.of(context).colorScheme.error
                            : Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              );
            }),
            SizedBox(height: ResponsiveUtils.verticalSpacing(context) * 2),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () => Navigator.of(context).popUntil((route) => route.isFirst),
                    icon: const Icon(Icons.home),
                    label: Text(l10n.done),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _practiceAgain,
                    icon: const Icon(Icons.refresh),
                    label: Text(l10n.practiceAgain),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  String _formatDurationMs(int ms) {
    final minutes = ms ~/ 60000;
    final seconds = (ms % 60000) ~/ 1000;
    final l10n = AppLocalizations.of(context)!;
    if (minutes > 0) return l10n.durationMinutesSeconds(minutes, seconds);
    return l10n.durationSeconds(seconds);
  }

  int _computeTimeSpent() {
    if (_questionStartTime == null) return 0;
    return DateTime.now().difference(_questionStartTime!).inMilliseconds;
  }

  Widget _buildResultRow(String label, String value) {
    final textStyle = Theme.of(context).textTheme.bodyLarge;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: textStyle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              value,
              style: textStyle?.copyWith(fontWeight: AppWeight.emphasis),
              textAlign: TextAlign.end,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}
