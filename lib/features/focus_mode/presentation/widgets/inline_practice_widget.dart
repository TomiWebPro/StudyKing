// ignore_for_file: discarded_futures, unawaited_futures
import 'dart:async';

import 'package:flutter/material.dart';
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

  const InlinePracticeWidget({
    super.key,
    this.subjectId,
    this.topicId,
    this.questionCount = 10,
    this.sessionType = FocusSessionType.spacedRepetition,
    required this.onComplete,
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
  String? _currentAnswer;
  bool _isSubmitted = false;
  bool _isCorrect = false;
  bool _isLoading = true;
  bool _loadFailed = false;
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

  @override
  void initState() {
    super.initState();
    _masteryRecorder = ref.read(masteryRecorderProvider);
    _loadQuestions();
  }

  Future<void> _loadQuestions() async {
    try {
      // The first action on a fresh launch must be attributed to the real
      // student id, never '' (#765). Cached because the dispose flush of a
      // pending attempt cannot await the provider (#2159).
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
      if (questionsResult.isFailure) {
        _showLoadError(questionsResult.error);
        return;
      }
      var selected = (questionsResult.data ?? []).toList();

      if (selected.isEmpty && widget.sessionType == FocusSessionType.weakAreaAttack) {
        final srService = ref.read(spacedRepetitionServiceProvider);
        final dueResult = await srService.getQuestionsDueForReview();
        if (dueResult.isFailure) {
          _showLoadError(dueResult.error);
          return;
        }
        var fallback = dueResult.data ?? [];
        if (widget.subjectId != null && widget.subjectId!.isNotEmpty) {
          fallback = fallback.where((q) => q.subjectId == widget.subjectId).toList();
        }
        if (widget.topicId != null && widget.topicId!.isNotEmpty) {
          fallback = fallback.where((q) => q.topicId == widget.topicId).toList();
        }
        fallback.shuffle();
        selected = fallback.take(widget.questionCount).toList();
      }

      if (mounted) {
        setState(() {
          _questions = selected;
          _isLoading = false;
        });
      }
    } catch (e) {
      _showLoadError(e);
    }
  }

  void _showLoadError(Object? error) {
    _logger.w('Failed to load questions for inline practice', error);
    if (mounted) {
      setState(() {
        _isLoading = false;
        _loadFailed = true;
      });
    }
  }

  void _retryLoad() {
    setState(() {
      _isLoading = true;
      _loadFailed = false;
    });
    unawaited(_loadQuestions());
  }

  Future<void> _submitAnswer() async {
    if (_isSubmitting || _isSubmitted || _currentAnswer == null || _currentAnswer!.trim().isEmpty) return;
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

    if (isCorrect) _correctCount++;

    final topicId = question.topicId;
    _perTopicCorrect[topicId] = (_perTopicCorrect[topicId] ?? 0) + (isCorrect ? 1 : 0);
    _perTopicTotal[topicId] = (_perTopicTotal[topicId] ?? 0) + 1;

    _answerRecords.add(PracticeAnswerRecord(
      questionId: question.id,
      questionType: question.type,
      userAnswer: answerForHistory(question, userAnswer),
      isCorrect: isCorrect,
      timeSpent: Duration.zero,
    ));

    _pendingAttempt = _PendingAttempt(
      question: question,
      isCorrect: isCorrect,
      userAnswer: answerForHistory(question, userAnswer),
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
        timeSpentMs: 0,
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
      _selectedConfidence = 3;
    });
  }

  void _finish() {
    setState(() => _isComplete = true);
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
  void dispose() {
    // Closing the practice before Next must not drop a submitted answer:
    // flush it fire-and-forget. _recordPendingAttempt clears the attempt
    // before awaiting and touches no State afterwards (no setState, no ref),
    // so it is safe past dispose.
    unawaited(_recordPendingAttempt());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);

    if (_isLoading) {
      return const LoadingIndicator();
    }

    if (_loadFailed) {
      return ErrorRetryWidget(onRetry: _retryLoad);
    }

    if (_questions.isEmpty) {
      return Card(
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
            ],
          ),
        ),
      );
    }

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
              Text('${formatDecimal(_correctCount.toDouble(), l10n.localeName, minFractionDigits: 0)} / ${formatDecimal(_questions.length.toDouble(), l10n.localeName, minFractionDigits: 0)} ${l10n.correct}',
                style: theme.textTheme.headlineMedium?.copyWith(
                  fontWeight: AppWeight.emphasis,
                  color: _correctCount == _questions.length ? theme.colorScheme.primary : null,
                )),
              if (perTopicAccuracies.isNotEmpty) ...[
                const SizedBox(height: 12),
                ...perTopicAccuracies.entries.map((e) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Text('${formatDecimal(e.value.correct.toDouble(), l10n.localeName, minFractionDigits: 0, maxFractionDigits: 0)}/${formatDecimal(e.value.total.toDouble(), l10n.localeName, minFractionDigits: 0, maxFractionDigits: 0)} (${formatPercent(e.value.accuracyPercent, l10n.localeName, minFractionDigits: 0, maxFractionDigits: 0)})',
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
    final progress = '${_currentIndex + 1} / ${_questions.length}';

    return Column(
      children: [
        LinearProgressIndicator(
          value: (_currentIndex + 1) / _questions.length,
        ),
        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('$_correctCount ${l10n.correct}',
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.primary)),
            Text(progress, style: theme.textTheme.bodySmall),
          ],
        ),
        const SizedBox(height: 12),
        PracticeSessionQuestionCard(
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

  const _PendingAttempt({
    required this.question,
    required this.isCorrect,
    required this.userAnswer,
  });
}
