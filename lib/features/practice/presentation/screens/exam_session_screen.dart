// ignore_for_file: discarded_futures, unawaited_futures
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:studyking/core/theme/app_typography.dart';
import 'package:studyking/core/theme/app_icon_size.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/data/enums.dart';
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
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/core/providers/service_providers.dart';
import 'package:studyking/core/services/student_id_service.dart';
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

class _ExamSessionScreenState extends ConsumerState<ExamSessionScreen> {
  static final Logger _logger = const Logger('ExamSessionScreen');
  late ExamSessionService _examService;
  late AnswerValidationService _validationService;
  late QuestionRepository _questionRepo;
  late MasteryRecorder _masteryRecorder;
  late StudentIdService _studentIdService;

  ExamConfig? _config;
  List<Question> _questions = [];
  List<Question> _pool = [];
  int _currentIndex = 0;
  String? _currentAnswer;
  bool _isSubmitted = false;
  bool _isSubmitting = false;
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
  bool _isFeedbackVisible = false;
  bool _isCorrect = false;
  bool _examFinished = false;
  bool _isLoadingConfig = true;
  bool _isReloadingQuestions = false;
  bool _isExamActive = false;

  final List<ExamQuestionResult> _results = [];
  ExamResult? _examResult;
  DateTime? _questionStartTime;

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
    _examService.timeRemainingNotifier.addListener(_onTimeChanged);
    unawaited(_loadQuestions());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _validationService = AnswerValidationService(
      messages: ValidationMessages.fromLocalizations(AppLocalizations.of(context)!),
      evaluator: ref.read(llmAnswerEvaluatorProvider),
    );
  }

  @override
  void dispose() {
    _examService.timeRemainingNotifier.removeListener(_onTimeChanged);
    // The service is a provider-owned singleton; its notifiers must
    // outlive this screen. Cancel the in-flight exam (stops the
    // timer and resets notifier values) without disposing the
    // shared notifiers, so re-entry can re-add listeners safely.
    _examService.cancelExam();
    super.dispose();
  }

  void _onTimeChanged() {
    if (!mounted) return;
    if (_examService.isTimeUp() && _isExamActive && !_isFinishingExam) {
      _autoSubmitExam();
    }
    setState(() {});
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
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.noQuestionsAvailable),
        content: Text(l10n.noQuestionsForSelectedSubject),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(context);
              Navigator.pushNamed(context, AppRoutes.upload,
                  arguments: widget.subjectId);
            },
            child: Text(l10n.uploadMaterials),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context),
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

  void _startExam() {
    if (_pool.isEmpty) return;
    // Rebuild from the live fields: duration chips and difficulty sliders
    // only mutate the fields, so reusing the load-time snapshot would run
    // the exam with stale duration/questions.
    _config = _buildConfig();
    _questions = _examService.selectQuestions(pool: _pool, config: _config!);
    if (_questions.isEmpty) return;
    _examService.startExam(_config!);
    setState(() {
      _isExamActive = true;
      _currentIndex = 0;
      _currentAnswer = null;
      _isSubmitted = false;
      _isSubmitting = false;
      _pendingSubmit = null;
      _isFinishingExam = false;
      _isFeedbackVisible = false;
      _questionStartTime = DateTime.now();
    });
  }

  void _onAnswerSelected(String? answer) {
    setState(() => _currentAnswer = answer);
  }

  bool _validateAnswer(Question question, String answer) {
    if (question.markscheme == null ||
        question.markscheme!.correctAnswer.normalized.isEmpty) {
      setState(() => _isCorrect = false);
      return false;
    }
    final result = _isRecognizedTextAnswer(question, answer)
        ? _validationService.validateRecognizedAnswer(question, answer)
        : _validationService.validateAnswerForQuestion(question, answer);
    setState(() => _isCorrect = result.isCorrect);
    return result.isCorrect;
  }

  bool _isRecognizedTextAnswer(Question question, String answer) {
    return question.type == QuestionType.canvas && !_validationService.isImageData(answer);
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
    if (_currentAnswer == null ||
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
    _isSubmitting = true;
    final question = _questions[_currentIndex];
    // Rich answers (graph drawing, file upload, audio recording) cannot
    // be graded by the synchronous validators: a drawing's pixels, an
    // uploaded file and a recording's audio need the LLM evaluator
    // (audio is transcribed and judged on the transcript, never on its
    // file path). Await its verdict instead of the old sync stubs (any
    // non-empty drawing counted as correct). Evaluator failures and
    // manual-review outcomes are never correct.
    final isRichAnswer = question.type == QuestionType.graphDrawing ||
        question.type == QuestionType.fileUpload ||
        question.type == QuestionType.audioRecording;
    bool isCorrect;
    // Ungraded answers (evaluator unavailable/failed or manual review)
    // are not persisted as graded incorrect attempts (#3327): no
    // SM-2/mastery write, and the exam result row is flagged so it is
    // not offered as a mistake. Feedback still shows.
    bool needsManualReview = false;
    if (isRichAnswer &&
        question.markscheme != null &&
        question.markscheme!.correctAnswer.isNotEmpty) {
      final evalResult = await _validationService.evaluateRichAnswer(
        question,
        _currentAnswer!,
      );
      if (!mounted) return;
      if (evalResult.isFailure) {
        _logger.w('Rich answer evaluation failed', evalResult.error);
        isCorrect = false;
        needsManualReview = true;
      } else {
        final evaluation = evalResult.data!;
        needsManualReview = evaluation.needsManualReview;
        if (needsManualReview) {
          _logger.w('Rich answer flagged for manual review: ${question.id}');
        }
        isCorrect = evaluation.isCorrect;
      }
      setState(() => _isCorrect = isCorrect);
    } else if (isRichAnswer) {
      // No answer key to grade against: fail closed, never auto-correct.
      _logger.w('Rich answer has no markscheme; flagging manual review: ${question.id}');
      setState(() => _isCorrect = false);
      isCorrect = false;
      needsManualReview = true;
    } else {
      isCorrect = _validateAnswer(question, _currentAnswer!);
    }
    final timeSpentMs = _computeTimeSpent();
    final userAnswer = _currentAnswer!;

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
        userAnswer: userAnswer,
        isCorrect: false,
        timeSpentMs: timeSpentMs,
        wasSkipped: false,
        needsManualReview: needsManualReview,
      ));
      setState(() {
        _isSubmitted = true;
        _isFeedbackVisible = true;
        _isSubmitting = false;
      });
      return;
    }

    if (!needsManualReview) {
      Result<void> recordResult;
      try {
        recordResult = await _masteryRecorder.recordAttempt(
          studentId: _studentIdService.getStudentId().data ?? '',
          questionId: question.id,
          subjectId: question.subjectId,
          topicId: question.topicId,
          isCorrect: isCorrect,
          timeSpentMs: timeSpentMs,
          confidence: _currentConfidence,
          userAnswer: userAnswer,
        );
      } catch (e) {
        _logger.w('Failed to record mastery attempt', e);
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AppLocalizations.of(context)!.somethingWentWrong)),
        );
        setState(() => _isSubmitting = false);
        return;
      }

      // The mastery write performs several sequential repository
      // writes, so the screen may be disposed (parent pop, routed
      // navigation) while it is in flight. Guard the post-await
      // UI mutation like the other async paths do.
      if (!mounted) return;

      if (recordResult.isFailure) {
        // MasteryRecorder only reports failure when nothing was persisted
        // (a later sub-write failure is compensated by deleting the
        // attempt and restoring the question), so re-enabling Submit for
        // a retry cannot store a second attempt or advance SM-2 twice.
        _logger.w('Failed to record mastery attempt', recordResult.error);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AppLocalizations.of(context)!.somethingWentWrong)),
        );
        setState(() => _isSubmitting = false);
        return;
      }
    }

    _results.add(ExamQuestionResult(
      question: question,
      userAnswer: userAnswer,
      isCorrect: isCorrect,
      timeSpentMs: timeSpentMs,
      wasSkipped: false,
      needsManualReview: needsManualReview,
    ));

    setState(() {
      _isSubmitted = true;
      _isFeedbackVisible = true;
      _isSubmitting = false;
    });
  }

  void _nextQuestion() {
    if (_currentIndex < _questions.length - 1) {
      setState(() {
        _currentIndex++;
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
    // Snapshot: a late submit completion must never mutate the list the
    // persisted [ExamResult] was built from.
    final finishResult = await _examService.finishExam(
      config: _config!,
      questionResults: List<ExamQuestionResult>.unmodifiable(_results),
      autoSubmitted: false,
    );
    if (!mounted) return;
    if (finishResult.isFailure) {
      _isFinishingExam = false;
      _logger.w('Failed to finish exam', finishResult.error);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AppLocalizations.of(context)!.somethingWentWrong)),
        );
      }
      return;
    }
    setState(() {
      _examResult = finishResult.data;
      _examFinished = true;
      _isExamActive = false;
    });
  }

  Future<void> _autoSubmitExam() async {
    if (_config == null || !_isExamActive || _isFinishingExam) return;
    _isFinishingExam = true;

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

    // Mirror _onWillPop's guard: when the timer expires while the
    // feedback of the just-submitted question is still showing
    // (_isSubmitted, _currentIndex not yet advanced), that question
    // is already in _results with its real answer — skip it here so
    // it is not appended a second time as skipped.
    final appendedSkipped = <ExamQuestionResult>[];
    for (final q in _questions.skip(_currentIndex + (_isSubmitted ? 1 : 0))) {
      final skipped = ExamQuestionResult(
        question: q,
        userAnswer: null,
        isCorrect: false,
        timeSpentMs: 0,
        wasSkipped: true,
      );
      _results.add(skipped);
      appendedSkipped.add(skipped);
    }

    final finishResult = await _examService.finishExam(
      config: _config!,
      questionResults: List<ExamQuestionResult>.unmodifiable(_results),
      autoSubmitted: true,
    );
    if (!mounted) return;
    if (finishResult.isFailure) {
      // The exam stays active after a failed save, so roll the skipped
      // entries back: a retry must not persist a skipped and an answered
      // entry for the same question (#1352).
      _results.removeWhere(appendedSkipped.contains);
      _isFinishingExam = false;
      _logger.w('Failed to auto-submit exam', finishResult.error);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AppLocalizations.of(context)!.somethingWentWrong)),
        );
      }
      return;
    }
    setState(() {
      _examResult = finishResult.data;
      _examFinished = true;
      _isExamActive = false;
    });
  }

  void _showMistakeReview() {
    final mistakes = _results
        .where((r) => !r.isCorrect && !r.wasSkipped && !r.needsManualReview)
        .map((r) => MistakeEntry(
              question: r.question,
              correctAnswer: r.question.markscheme?.correctAnswer ?? '',
              explanation: r.question.explanation,
            ))
        .toList();
    if (mistakes.isEmpty) return;
    MistakeReviewWidget.show(
      context,
      mistakes: mistakes,
      onDismiss: () => Navigator.pop(context),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;

    if (_isLoadingConfig) {
      return Scaffold(
        appBar: AppBar(title: Text(l10n.practiceMode)),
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
        title: Text(l10n.practiceMode),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(4),
          child: Semantics(
            liveRegion: true,
            label: l10n.examProgressLabel(_currentIndex + 1, _questions.length),
            child: LinearProgressIndicator(value: progress),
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
                        color: timeRemaining.inMinutes < 5
                            ? Theme.of(context).colorScheme.error
                            : null,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        formatDurationFromContext(context, timeRemaining),
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          fontWeight: AppWeight.title,
                          color: timeRemaining.inMinutes < 5
                              ? Theme.of(context).colorScheme.error
                              : null,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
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
                    isSubmitted: _isSubmitted,
                    isFeedbackVisible: _isFeedbackVisible,
                    onAnswerSelected: _onAnswerSelected,
                  ),
                  SizedBox(height: ResponsiveUtils.verticalSpacing(context) * 2),
                  // The confidence must be chosen before submitting: the
                  // mastery attempt is recorded with it at submit time, so
                  // changing it afterwards could never reach the persisted
                  // attempt (#2105).
                  if (!_isSubmitted) ...[
                    _buildConfidenceSelector(),
                    SizedBox(height: ResponsiveUtils.verticalSpacing(context)),
                    FilledButton(
                      onPressed: _currentAnswer != null && !_isSubmitting
                          ? _submitAnswer
                          : null,
                      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                      child: Text(l10n.submitAnswer),
                    ),
                  ],
                    if (_isSubmitted)
                    Column(
                      children: [
                        PracticeFeedbackWidget(
                          isCorrect: _isCorrect,
                          explanation: question.explanation,
                        ),
                        SizedBox(height: ResponsiveUtils.verticalSpacing(context)),
                        PracticeSessionNavButtons(
                          onPrevious: null,
                          onNext: _nextQuestion,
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
      if (_currentAnswer != null && !_isSubmitted) {
        // Await the in-flight submit (or start one now) before deciding
        // the current question's outcome. Previously this returned
        // immediately while a submit was pending, or after a failed
        // mastery write, and the loop below then recorded the answered
        // question as skipped.
        await _submitAnswer();
        if (!mounted) return false;
        if (!_isSubmitted) {
          // The submit failed (or never recorded): keep the exam open so
          // the student can retry Submit instead of persisting the
          // answered question as skipped.
          _logger.w(
              'Keeping exam open on exit: current answer was not submitted');
          return false;
        }
      }
      for (final q in _questions.skip(_currentIndex + (_isSubmitted ? 1 : 0))) {
        _results.add(ExamQuestionResult(
          question: q,
          userAnswer: null,
          isCorrect: false,
          timeSpentMs: 0,
          wasSkipped: true,
        ));
      }
      await _finishExam();
      return false;
    }
    return false;
  }

  Widget _buildConfigScreen(AppLocalizations l10n) {
    if (_questionsLoadFailed) {
      // The read failed, the bank is not empty (#1951): retry the read
      // instead of offering Upload as if there were no questions.
      return Scaffold(
        appBar: AppBar(title: Text(l10n.practiceModeWithSubject(l10n.practiceMode, widget.subjectName))),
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
        appBar: AppBar(title: Text(l10n.practiceModeWithSubject(l10n.practiceMode, widget.subjectName))),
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
      appBar: AppBar(title: Text(l10n.practiceModeWithSubject(l10n.practiceMode, widget.subjectName))),
      body: Stack(
        children: [
          SingleChildScrollView(
        padding: ResponsiveUtils.screenPadding(context),
        physics: const AlwaysScrollableScrollPhysics(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l10n.examConfiguration,
              style: Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight: AppWeight.emphasis),
            ),
            SizedBox(height: ResponsiveUtils.verticalSpacing(context) * 2),
            _buildDurationSelector(),
            SizedBox(height: ResponsiveUtils.verticalSpacing(context) * 2),
            _buildQuestionCountSelector(),
            SizedBox(height: ResponsiveUtils.verticalSpacing(context) * 2),
            _buildDifficultySelector(l10n),
            SizedBox(height: ResponsiveUtils.verticalSpacing(context) * 3),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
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
          color: Theme.of(context).colorScheme.error,
        ),
        SizedBox(height: ResponsiveUtils.verticalSpacing(context) / 2),
        Text(
          '${l10n.totalSelected}: ${formatCompactNumber(_easyCount + _mediumCount + _hardCount, l10n.localeName)} / ${formatCompactNumber(_questionCount, l10n.localeName)}',
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: (_easyCount + _mediumCount + _hardCount) > _questionCount
                  ? Theme.of(context).colorScheme.error
                  : Theme.of(context).colorScheme.onSurfaceVariant),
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
            constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.3),
            child: Text(label, style: Theme.of(context).textTheme.bodyMedium),
          ),
          Expanded(
            child: Slider(
              value: value.toDouble(),
              min: 0,
              max: _questionCount.toDouble(),
              divisions: _questionCount,
              activeColor: color,
              onChanged: (v) => onChanged(v.round()),
            ),
          ),
          SizedBox(
            width: 32,
            child: Text(formatDecimal(value.toDouble(), l10n.localeName, minFractionDigits: 0, maxFractionDigits: 0),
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
            label: Text(formatDecimal(c.toDouble(), l10n.localeName, minFractionDigits: 0, maxFractionDigits: 0)),
            selected: _questionCount == c,
            onSelected: (_) => {
              setState(() {
                _questionCount = c;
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
      appBar: AppBar(title: Text(l10n.sessionResults)),
      body: SingleChildScrollView(
        padding: ResponsiveUtils.screenPadding(context),
        physics: const AlwaysScrollableScrollPhysics(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l10n.practiceComplete,
              style: Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight: AppWeight.emphasis),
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
                    onPressed: _showMistakeReview,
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
