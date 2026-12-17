import 'package:flutter/material.dart';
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
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/number_format_utils.dart';
import 'package:studyking/core/widgets/widgets.dart';
import 'package:studyking/core/providers/service_providers.dart' show studentIdProvider, studentIdValueProvider;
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
  // null while loading; a failure stays a failure instead of collapsing
  // into the empty state (the shared ResultStateView keeps them apart, #2640).
  Result<List<Question>>? _questionsResult;
  List<Question> _questions = [];
  int _currentIndex = 0;
  String? _currentAnswer;
  bool _isSubmitted = false;
  bool _isCorrect = false;
  bool _isComplete = false;
  bool _isCompleting = false;
  bool _advancing = false;
  int _correctCount = 0;
  final _perTopicCorrect = <String, int>{};
  final _perTopicTotal = <String, int>{};
  int _selectedConfidence = 3;
  final _answerRecords = <PracticeAnswerRecord>[];
  late AnswerValidationService _validationService;
  late final MasteryRecorder _masteryRecorder;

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
      // studentIdValueProvider is '' until the async load resolves on a
      // fresh launch; await the future so the first action is attributed
      // to the real student id, never '' (#765).
      var studentId = ref.read(studentIdValueProvider);
      if (studentId.isEmpty) {
        studentId = await ref.read(studentIdProvider.future);
      }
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
      result = Result.failure(e.toString());
    }

    if (!mounted) return;
    setState(() {
      _questionsResult = result;
      _questions = result.when(
        success: (questions) => questions,
        failure: (_) => const <Question>[],
      );
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _validationService = AnswerValidationService(
      messages: ValidationMessages.fromLocalizations(AppLocalizations.of(context)!),
    );
  }

  void _submitAnswer() {
    if (_currentAnswer == null || _currentAnswer!.isEmpty) return;

    final question = _questions[_currentIndex];
    final result = _validationService.validateAnswerForQuestion(question, _currentAnswer!);
    final isCorrect = result.isCorrect;

    setState(() {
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
      userAnswer: _currentAnswer!,
      isCorrect: isCorrect,
      timeSpent: Duration.zero,
    ));
  }

  Future<void> _nextQuestion() async {
    // Synchronous latch, set before any await: a second Next tap while the
    // mastery write is in flight must not record the same attempt twice or
    // advance two questions (#2013).
    if (_advancing) return;
    _advancing = true;
    if (mounted) setState(() {});

    final index = _currentIndex;
    final question = _questions[index];
    try {
      var studentId = ref.read(studentIdValueProvider);
      if (studentId.isEmpty) {
        studentId = await ref.read(studentIdProvider.future);
      }
      await _masteryRecorder.recordAttempt(
        questionId: question.id,
        studentId: studentId,
        subjectId: question.subjectId,
        topicId: question.topicId,
        isCorrect: _isCorrect,
        timeSpentMs: 0,
        confidence: _selectedConfidence,
        userAnswer: _currentAnswer ?? '',
      );
    } catch (e) {
      _logger.w('Failed to record attempt in inline practice', e);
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
              Text(l10n.correctFeedback, style: theme.textTheme.titleLarge?.copyWith(fontWeight: AppWeight.emphasis)),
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
          isSubmitted: _isSubmitted,
          isFeedbackVisible: _isSubmitted,
          onAnswerSelected: (answer) {
            if (!_isSubmitted) {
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
              onPressed: _currentAnswer != null ? _submitAnswer : null,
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
