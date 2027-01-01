// ignore_for_file: discarded_futures, unawaited_futures
import 'dart:async';

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/theme/app_typography.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/services/answer_validation_service.dart';
import 'package:studyking/features/focus_mode/data/models/focus_session_type.dart';
import 'package:studyking/features/focus_mode/providers/focus_mode_providers.dart';
import 'package:studyking/features/practice/providers/practice_providers.dart';
import 'package:studyking/features/practice/services/mastery_recorder.dart';
import 'package:studyking/features/practice/data/models/practice_models.dart';
import 'package:studyking/features/practice/presentation/widgets/practice_session_question_card.dart';
import 'package:studyking/features/practice/presentation/widgets/practice_feedback_widget.dart';
import 'package:studyking/features/practice/presentation/widgets/confidence_selector.dart';
import 'package:studyking/core/routes/app_router.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/number_format_utils.dart';
import 'package:studyking/core/widgets/widgets.dart';
import 'package:studyking/core/providers/service_providers.dart' show StudentIdResolver;
import 'package:studyking/l10n/generated/app_localizations.dart';

class InlinePracticeWidget extends ConsumerStatefulWidget {
  final String? subjectId;
  final String? topicId;
  final int questionCount;
  final FocusSessionType sessionType;
  final void Function(int correct, int total, Map<String, TopicAccuracy> perTopicAccuracies) onComplete;

  /// Called once when the last question is answered and the summary is
  /// shown, with the same data [onComplete] receives. Lets the parent
  /// persist the session when the user closes through its own header X
  /// instead of the summary's Close (#2198).
  final void Function(int correct, int total, Map<String, TopicAccuracy> perTopicAccuracies)?
      onSummaryShown;

  /// Clock used to measure how long each question is displayed before it
  /// is submitted. Injectable so tests can advance time deterministically;
  /// defaults to the system clock in production.
  final Clock? clock;

  const InlinePracticeWidget({
    super.key,
    this.subjectId,
    this.topicId,
    this.questionCount = 10,
    this.sessionType = FocusSessionType.spacedRepetition,
    this.clock,
    required this.onComplete,
    this.onSummaryShown,
  });

  bool get isQuickPractice => sessionType == FocusSessionType.quickPractice;

  @override
  ConsumerState<InlinePracticeWidget> createState() => _InlinePracticeWidgetState();
}

class TopicAccuracy {
  final String topicId;
  final int correct;
  final int total;
  final double accuracyPercent;

  TopicAccuracy({
    required this.topicId,
    required this.correct,
    required this.total,
    required this.accuracyPercent,
  });
}

class _InlinePracticeWidgetState extends ConsumerState<InlinePracticeWidget> {
  static final Logger _logger = const Logger('InlinePracticeWidget');
  List<Question> _questions = [];
  int _currentIndex = 0;
  /// Receives focus once an answer is submitted: the Submit button that had
  /// focus is removed from the tree, so keyboard/switch users would otherwise
  /// restart navigation from the scope root (#3805).
  final FocusNode _nextActionFocusNode = FocusNode(
    debugLabel: 'InlinePractice next',
  );

  @override
  void dispose() {
    // Closing the practice before Next must not drop a submitted answer:
    // flush it fire-and-forget. _recordPendingAttempt clears the attempt
    // before awaiting and touches no State afterwards (no setState, no ref),
    // so it is safe past dispose (#2159).
    unawaited(_recordPendingAttempt());
    _nextActionFocusNode.dispose();
    super.dispose();
  }
  String? _currentAnswer;
  bool _isSubmitted = false;
  bool _isCorrect = false;
  // null while loading; a failure stays a failure instead of collapsing
  // into the empty state (the shared ResultStateView keeps them apart, #2640).
  Result<List<Question>>? _questionsResult;
  bool _isComplete = false;
  bool _isCompleting = false;
  bool _advancing = false;
  int _correctCount = 0;
  final _perTopicCorrect = <String, int>{};
  final _perTopicTotal = <String, int>{};
  int _selectedConfidence = 3;
  final _answerRecords = <PracticeAnswerRecord>[];
  bool _isSubmitting = false;
  /// Submitted-but-not-yet-recorded attempt: Next records it, and a close
  /// before Next flushes it in [dispose] so the answer is never lost (#2159).
  _PendingAttempt? _pendingAttempt;
  /// Student id resolved while loading questions; [dispose] cannot await the
  /// provider, so the flush reuses the resolved value.
  String _studentId = '';
  late final MasteryRecorder _masteryRecorder;
  late final Clock _clock = widget.clock ?? SystemClock();

  /// When the current question was first displayed. Set on load (first
  /// question) and whenever advancing to the next question, so the elapsed
  /// time recorded on submit reflects time spent on that question (#854).
  DateTime? _questionShownAt;

  /// Elapsed milliseconds measured at submit time for the current
  /// question, shared by the answer record and the mastery write.
  int _currentTimeSpentMs = 1;

  /// Elapsed time since the current question was shown, clamped to a
  /// minimum of 1 ms so a paused/resumed flow or a clock that moved
  /// backwards can never record zero or negative time (#854).
  int _elapsedMs() {
    final shownAt = _questionShownAt;
    if (shownAt == null) return 1;
    final elapsed = _clock.now().difference(shownAt).inMilliseconds;
    return elapsed < 1 ? 1 : elapsed;
  }

  @override
  void initState() {
    super.initState();
    _masteryRecorder = ref.read(masteryRecorderProvider);
    _loadQuestions();
  }

  Future<void> _loadQuestions() async {
    // A retry drops back to the loading state so progress is visible.
    if (_questionsResult != null) {
      setState(() => _questionsResult = null);
    }
    Result<List<Question>> result;
    try {
      // The first action on a fresh launch must be attributed to the real
      // student id, never '' (#765).
      final studentId = await ref.requireStudentId();
      _studentId = studentId;
      final focusPracticeService = ref.read(focusPracticeServiceProvider);
      final subjectIds = widget.subjectId != null && widget.subjectId!.isNotEmpty
          ? [widget.subjectId!]
          : null;

      // Topic filtering happens inside the service, before its limit is
      // applied (#2671) — filtering the returned sample here would keep
      // only the arbitrary intersection with the truncated sample.
      final questionsResult = await focusPracticeService.getQuestionsForSessionType(
        sessionType: widget.sessionType,
        studentId: studentId,
        subjectIds: subjectIds,
        topicId: widget.topicId != null && widget.topicId!.isNotEmpty ? widget.topicId : null,
        limit: widget.questionCount,
      );
      result = await questionsResult.when(
        success: (questions) async {
          final selected = questions.toList();
          if (selected.isNotEmpty || widget.sessionType != FocusSessionType.weakAreaAttack) {
            return Result.success(selected);
          }
          // Only a successful empty read may fall back to due questions;
          // a failed weak-area read is surfaced, never substituted (#2640).
          final srService = ref.read(spacedRepetitionServiceProvider);
          final dueResult = await srService.getQuestionsDueForReview();
          return dueResult.when(
            success: (dueQuestions) {
              var fallback = dueQuestions.toList();
              if (widget.subjectId != null && widget.subjectId!.isNotEmpty) {
                fallback = fallback.where((q) => q.subjectId == widget.subjectId).toList();
              }
              if (widget.topicId != null && widget.topicId!.isNotEmpty) {
                fallback = fallback.where((q) => q.topicId == widget.topicId).toList();
              }
              fallback.shuffle();
              return Result.success(fallback.take(widget.questionCount).toList());
            },
            failure: (error) {
              _logger.w('Failed to load due questions for weak-area fallback: $error');
              return Result.failure(error);
            },
          );
        },
        failure: (error) {
          _logger.w('Failed to load questions for inline practice: $error');
          return Result.failure(error);
        },
      );
    } catch (e) {
      _logger.w('Failed to load questions for inline practice', e);
      result = Result.failure(e.toString(), errorKind: classifyResultError(e));
    }

    if (!mounted) return;
    setState(() {
      _questionsResult = result;
      _questions = result.when(
        success: (questions) => questions,
        failure: (_) => const <Question>[],
      );
      // The first question is displayed now; start its timer (#854).
      if (_questions.isNotEmpty) {
        _questionShownAt = _clock.now();
      }
    });
  }

  Future<void> _submitAnswer() async {
    if (_isSubmitting || _isSubmitted || _currentAnswer == null || _currentAnswer!.trim().isEmpty) return;
    // Capture how long the question was on screen before grading: the
    // LLM round-trip is not answer time and must not inflate the value
    // shared by the answer record and the mastery write (#854).
    _currentTimeSpentMs = _elapsedMs();
    setState(() => _isSubmitting = true);
    final question = _questions[_currentIndex];
    final userAnswer = _currentAnswer!;
    final isCorrect = await ref.read(llmAnswerEvaluatorProvider).gradeQuestion(question, userAnswer);
    if (!mounted) return;
    if (isCorrect == null) {
      setState(() => _isSubmitting = false);
      final l10n = AppLocalizations.of(context)!;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${l10n.somethingWentWrong} ${l10n.tryAgain}')),
      );
      return;
    }
    setState(() {
      _isSubmitting = false;
      _isSubmitted = true;
      _isCorrect = isCorrect;
    });
    // The focused Submit button is gone; move focus to Next (#3805).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _isSubmitted) _nextActionFocusNode.requestFocus();
    });

    if (isCorrect) _correctCount++;

    final topicId = question.topicId;
    _perTopicCorrect[topicId] = (_perTopicCorrect[topicId] ?? 0) + (isCorrect ? 1 : 0);
    _perTopicTotal[topicId] = (_perTopicTotal[topicId] ?? 0) + 1;

    // _currentTimeSpentMs was captured before grading; the same value is
    // used by the answer record here and the mastery write in
    // _nextQuestion, instead of recording zero time (#854).
    _answerRecords.add(PracticeAnswerRecord(
      questionId: question.id,
      questionType: question.type,
      userAnswer: answerForHistory(question, userAnswer),
      isCorrect: isCorrect,
      timeSpent: Duration(milliseconds: _currentTimeSpentMs),
    ));
    _pendingAttempt = _PendingAttempt(
      question: question,
      isCorrect: isCorrect,
      userAnswer: answerForHistory(question, userAnswer),
      timeSpentMs: _currentTimeSpentMs,
    );
  }

  /// Records the submitted attempt exactly once: clears it before the await
  /// so a dispose flush or a second Next cannot double-record. Confidence is
  /// read at record time because the selector stays editable until Next.
  Future<void> _recordPendingAttempt() async {
    final pending = _pendingAttempt;
    if (pending == null) return;
    _pendingAttempt = null;
    final studentId = _studentId;
    if (studentId.isEmpty) {
      _logger.w('Attempt not recorded: student id not resolved');
      return;
    }
    try {
      await _masteryRecorder.recordAttempt(
        questionId: pending.question.id,
        studentId: studentId,
        subjectId: pending.question.subjectId,
        topicId: pending.question.topicId,
        isCorrect: pending.isCorrect,
        timeSpentMs: pending.timeSpentMs,
        confidence: _selectedConfidence,
        userAnswer: pending.userAnswer,
      );
    } catch (e) {
      _logger.w('Failed to record attempt in inline practice', e);
    }
  }

  Future<void> _nextQuestion() async {
    // Synchronous latch, set before any await: a second Next tap while the
    // mastery write is in flight must not record the same attempt twice or
    // advance two questions (#2013).
    if (_advancing) return;
    _advancing = true;
    if (mounted) setState(() {});

    final index = _currentIndex;
    try {
      await _recordPendingAttempt();
    } finally {
      _advancing = false;
      if (mounted) setState(() {});
    }

    if (!mounted) return;

    // Advance from the captured index: exactly one step, whatever the
    // record write did meanwhile.
    if (index + 1 >= _questions.length) {
      _finish();
      return;
    }

    setState(() {
      _currentIndex = index + 1;
      _currentAnswer = null;
      _isSubmitted = false;
      _isCorrect = false;
      // The next question is displayed now; restart its timer (#854).
      _questionShownAt = _clock.now();
      _selectedConfidence = 3;
    });
  }

  void _finish() {
    setState(() => _isComplete = true);
    widget.onSummaryShown?.call(
        _correctCount, _questions.length, _perTopicAccuracies);
  }

  void _handleClose() {
    // Synchronous latch, set before onComplete runs any async save in the
    // parent: a second tap cannot invoke onComplete (and so cannot
    // double-persist the focus session) (#2700).
    if (_isCompleting) return;
    _isCompleting = true;
    if (mounted) setState(() {});
    widget.onComplete(_correctCount, _questions.length, _perTopicAccuracies);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);

    // A failed read renders as an error with retry, never as the empty
    // state, and the weak-area fallback only runs on a successful empty
    // read (#2640; shared ResultStateView).
    return ResultStateView<List<Question>>(
      result: _questionsResult,
      isEmpty: (questions) => questions.isEmpty,
      errorTitle: l10n.somethingWentWrong,
      onRetry: _loadQuestions,
      emptyBuilder: () => Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              Icon(Icons.quiz_outlined, size: 48, color: theme.colorScheme.primary.withValues(alpha: 0.5)),
              const SizedBox(height: 16),
              Text(l10n.noQuestionsAvailable, style: theme.textTheme.titleMedium),
              const SizedBox(height: 8),
              Text(l10n.addSubjectsAndQuestionsToStartPracticing,
                style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                textAlign: TextAlign.center),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: () => Navigator.pushNamed(context, AppRoutes.upload),
                icon: const Icon(Icons.upload),
                label: Text(l10n.uploadMaterials),
              ),
            ],
          ),
        ),
      ),
      dataBuilder: (_) => _buildLoaded(theme, l10n),
    );
  }

  Widget _buildLoaded(ThemeData theme, AppLocalizations l10n) {
    if (_isComplete) {
      final perTopicAccuracies = _perTopicAccuracies;
      return Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              Icon(Icons.check_circle, size: 48, color: theme.colorScheme.primary),
              const SizedBox(height: 16),
              Text(l10n.practiceComplete, style: theme.textTheme.titleLarge?.copyWith(fontWeight: AppWeight.emphasis)),
              const SizedBox(height: 12),
              Text(l10n.practiceScoreSummary(
                  formatDecimal(_correctCount.toDouble(), l10n.localeName, minFractionDigits: 0),
                  formatDecimal(_questions.length.toDouble(), l10n.localeName, minFractionDigits: 0)),
                style: theme.textTheme.headlineMedium?.copyWith(
                  fontWeight: AppWeight.emphasis,
                  color: _correctCount == _questions.length ? theme.colorScheme.primary : null,
                )),
              if (perTopicAccuracies.isNotEmpty) ...[
                const SizedBox(height: 12),
                ...perTopicAccuracies.entries.map((e) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Text(l10n.practiceTopicAccuracy(
                    formatDecimal(e.value.correct.toDouble(), l10n.localeName, minFractionDigits: 0, maxFractionDigits: 0),
                    formatDecimal(e.value.total.toDouble(), l10n.localeName, minFractionDigits: 0, maxFractionDigits: 0),
                    formatPercent(e.value.accuracyPercent, l10n.localeName, minFractionDigits: 0, maxFractionDigits: 0),
                  ),
                    style: theme.textTheme.bodyMedium),
                )),
              ],
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _isCompleting ? null : _handleClose,
                child: Text(l10n.close),
              ),
            ],
          ),
        ),
      );
    }

    final question = _questions[_currentIndex];
    final progress = l10n.inlinePracticeProgress(
      formatDecimal((_currentIndex + 1).toDouble(), l10n.localeName, maxFractionDigits: 0),
      formatDecimal(_questions.length.toDouble(), l10n.localeName, maxFractionDigits: 0),
    );

    return Column(
      children: [
        LinearProgressIndicator(
          value: (_currentIndex + 1) / _questions.length,
        ),
        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(l10n.practiceCorrectCount(_correctCount),
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.primary)),
            Text(progress, style: theme.textTheme.bodySmall),
          ],
        ),
        const SizedBox(height: 12),
        PracticeSessionQuestionCard(
          // A fresh key per question throws away the previous question's
          // stateful answer widgets. Without it the canvas/graph drawing
          // state survives into the next question and Q2 would submit
          // Q1's strokes (#2376).
          key: ValueKey('question_$_currentIndex'),
          question: question,
          currentAnswer: _currentAnswer,
          isSubmitted: _isSubmitted || _isSubmitting,
          isCorrect: _isSubmitted ? _isCorrect : null,
          isFeedbackVisible: _isSubmitted,
          onAnswerSelected: (answer) {
            if (!_isSubmitted && !_isSubmitting) {
              setState(() => _currentAnswer = answer);
            }
          },
        ),
        const SizedBox(height: 12),
        if (_isSubmitted) ...[
          PracticeFeedbackWidget(
            isCorrect: _isCorrect,
            explanation: question.markscheme?.explanation,
          ),
          const SizedBox(height: 12),
          ConfidenceSelector(
            key: ValueKey('confidence_q$_currentIndex'),
            value: _selectedConfidence,
            onChanged: (v) => setState(() => _selectedConfidence = v),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              focusNode: _nextActionFocusNode,
              onPressed: _advancing ? null : _nextQuestion,
              icon: Icon(_currentIndex + 1 >= _questions.length ? Icons.check : Icons.arrow_forward),
              label: Text(_currentIndex + 1 >= _questions.length ? l10n.done : l10n.next),
            ),
          ),
        ] else ...[
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: !_isSubmitting && _currentAnswer != null ? _submitAnswer : null,
              icon: const Icon(Icons.check),
              label: Text(l10n.submitAnswer),
            ),
          ),
        ],
      ],
    );
  }

  Map<String, TopicAccuracy> get _perTopicAccuracies {
    final result = <String, TopicAccuracy>{};
    for (final topicId in _perTopicTotal.keys) {
      final total = _perTopicTotal[topicId] ?? 0;
      final correct = _perTopicCorrect[topicId] ?? 0;
      result[topicId] = TopicAccuracy(
        topicId: topicId,
        correct: correct,
        total: total,
        accuracyPercent: total > 0 ? (correct / total) * 100 : 0,
      );
    }
    return result;
  }
}

/// A submitted answer waiting to be written to mastery/spaced repetition.
class _PendingAttempt {
  final Question question;
  final bool isCorrect;
  final String userAnswer;
  final int timeSpentMs;

  const _PendingAttempt({
    required this.question,
    required this.isCorrect,
    required this.userAnswer,
    required this.timeSpentMs,
  });
}
