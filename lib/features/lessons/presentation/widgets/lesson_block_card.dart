import 'dart:async';
import 'package:studyking/core/utils/logger.dart';
import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter/semantics.dart';
import 'package:studyking/core/widgets/row_leading.dart';
import 'package:studyking/core/constants/app_radius.dart';
import 'package:studyking/core/theme/app_typography.dart';
import 'package:studyking/core/theme/app_icon_size.dart';
import '../../../../core/data/enums.dart';
import 'package:studyking/features/lessons/data/models/lesson_block_model.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/data/models/markscheme_model.dart';
import 'package:studyking/core/providers/llm_providers.dart' show llmAnswerEvaluatorProvider;
import '../../../../core/widgets/rich_content_renderer.dart';
import '../../../../l10n/generated/app_localizations.dart';

/// Reports one submitted quiz or exercise answer.
///
/// [isCorrect] is `null` when the answer could not be graded (free-text
/// exercise without an answer key): the answer still happened, but it must
/// not be counted as correct or incorrect downstream. [answer] is the
/// student's submitted text, so a recorder can persist the attempt itself
/// instead of losing what was typed.
typedef LessonAnswerCallback = void Function(
  LessonBlock block,
  bool? isCorrect,
  String answer,
);

class LessonBlockCard extends StatefulWidget {
  final LessonBlock block;
  final VoidCallback? onStartTutor;
  final List<LessonBlock>? allBlocks;
  final int? blockIndex;

  /// Called once when a quiz or exercise answer is submitted.
  final LessonAnswerCallback? onAnswered;

  /// Parent-owned answer state for this block.
  ///
  /// When supplied, submitted (and in-progress) quiz/exercise answers live
  /// in this object rather than in the card's [State], so they survive the
  /// card being disposed when it scrolls out of a `ListView.builder` /
  /// `PageView` and rebuilt when it scrolls back. When omitted, the card
  /// falls back to an internal instance scoped to its own [State] lifetime.
  final LessonBlockAnswerState? answerState;

  const LessonBlockCard({
    super.key,
    required this.block,
    this.onStartTutor,
    this.allBlocks,
    this.blockIndex,
    this.onAnswered,
    this.answerState,
  });

  @override
  State<LessonBlockCard> createState() => _LessonBlockCardState();
}

/// Mutable quiz/exercise answer state for a single [LessonBlock].
///
/// Owned by the parent screen (one instance per block id) so answers
/// outlive the [LessonBlockCard] State when the card is scrolled out of
/// view and disposed.
class LessonBlockAnswerState {
  String quizAnswer = '';
  bool quizSubmitted = false;

  /// `null` while a submitted quiz answer awaits manual review.
  bool? quizCorrect;
  String exerciseAnswer = '';
  bool exerciseSubmitted = false;

  /// `null` while a submitted exercise answer awaits manual review.
  bool? exerciseCorrect;
}

/// Outcome of submitting a quiz or exercise answer.
enum _AnswerVerdict { correct, incorrect, manualReview }

class _LessonBlockCardState extends State<LessonBlockCard>
    with AutomaticKeepAliveClientMixin<LessonBlockCard> {
  static final Logger _logger = const Logger('LessonBlockCard');

  /// Quiz and exercise state normally lives in the parent-owned
  /// [LessonBlockAnswerState] (see [LessonBlockCard.answerState]); the
  /// internal fallback below covers standalone use. Keeping those cards
  /// alive as well preserves a submitted verdict (and a half-typed answer)
  /// across scrolling (#2348).
  @override
  bool get wantKeepAlive =>
      widget.block.type == LessonBlockType.quiz ||
      widget.block.type == LessonBlockType.exercise;

  final LessonBlockAnswerState _internalAnswers = LessonBlockAnswerState();

  LessonBlockAnswerState get _answers =>
      widget.answerState ?? _internalAnswers;

  late final TextEditingController _quizController;
  late final TextEditingController _exerciseController;

  /// Receives focus when a verdict appears so the submitted state is reached
  /// by keyboard and screen-reader users too (#3673): the Submit button that
  /// had focus is removed from the tree on submit.
  final FocusNode _verdictFocusNode = FocusNode(
    debugLabel: 'LessonBlockCard verdict',
  );

  @override
  void initState() {
    super.initState();
    _quizController = TextEditingController(text: _answers.quizAnswer);
    _exerciseController =
        TextEditingController(text: _answers.exerciseAnswer);
  }

  @override
  void didUpdateWidget(LessonBlockCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.answerState != widget.answerState ||
        oldWidget.block.id != widget.block.id) {
      _quizController.text = _answers.quizAnswer;
      _exerciseController.text = _answers.exerciseAnswer;
    }
  }

  @override
  void dispose() {
    _quizController.dispose();
    _exerciseController.dispose();
    _verdictFocusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    switch (widget.block.type) {
      case LessonBlockType.slide:
        return _buildSlideCard(context);
      case LessonBlockType.quiz:
        return _buildQuizCard(context);
      case LessonBlockType.exercise:
        return _buildExerciseCard(context);
      case LessonBlockType.example:
        return _buildExampleCard(context);
      case LessonBlockType.summary:
        return _buildSummaryCard(context);
      case LessonBlockType.text:
        return _buildTextCard(context);
      case LessonBlockType.visual:
        return _buildVisualCard(context, isAnalogy: false);
      case LessonBlockType.analogy:
        return _buildVisualCard(context, isAnalogy: true);
    }
  }

  Widget _buildSlideCard(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final slideIcon = _slideTypeIcon(widget.block.slideType);
    final slideLabel = _slideTypeLabel(widget.block.slideType);
    final chapterLabel = widget.block.chapterTitle;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Semantics(
        button: true,
        child: InkWell(
          onTap: () => _showSlideFullScreenDialog(context),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [cs.primaryContainer, cs.secondaryContainer],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                ),
                child: Column(
                  children: [
                    Icon(slideIcon, size: AppIconSize.display, color: cs.onPrimaryContainer),
                    const SizedBox(height: 16),
                    RichContentRenderer(
                      content: widget.block.content,
                      textStyle: theme.textTheme.titleLarge?.copyWith(
                        color: cs.onPrimaryContainer,
                        fontWeight: AppWeight.emphasis,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(12),
                child: Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  alignment: WrapAlignment.center,
                  children: [
                    Icon(slideIcon, size: AppIconSize.small, color: cs.primary),
                    const SizedBox(width: 4),
                    Text(
                      slideLabel,
                      style: theme.textTheme.bodySmall?.copyWith(color: cs.primary),
                    ),
                    if (chapterLabel != null) ...[
                      const SizedBox(width: 12),
                      Icon(Icons.bookmark, size: AppIconSize.badge, color: cs.onSurfaceVariant),
                      const SizedBox(width: 2),
                      Text(
                        chapterLabel,
                        style: theme.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  IconData _slideTypeIcon(SlideType? slideType) {
    return switch (slideType) {
      SlideType.title => Icons.title,
      SlideType.concept => Icons.lightbulb_outline,
      SlideType.definition => Icons.menu_book,
      SlideType.formula => Icons.functions,
      SlideType.example => Icons.calculate,
      SlideType.summary => Icons.checklist,
      SlideType.quiz => Icons.quiz_outlined,
      SlideType.reference => Icons.library_books,
      SlideType.tableOfContents => Icons.list,
      null => Icons.slideshow,
    };
  }

  String _slideTypeLabel(SlideType? slideType) {
    final l10n = AppLocalizations.of(context);
    // The card only renders under MaterialApp with the app's localization
    // delegates, so this never falls through in practice; the guard keeps
    // the label free of hardcoded English without adding a forced unwrap
    // (#514).
    if (l10n == null) return '';
    return switch (slideType) {
      SlideType.example => l10n.blockTypeExample,
      SlideType.summary => l10n.blockTypeSummary,
      SlideType.quiz => l10n.blockTypeQuiz,
      _ => l10n.blockTypeSlide,
    };
  }

  void _showSlideFullScreenDialog(BuildContext context) {
    final blocks = widget.allBlocks ?? [widget.block];
    final startIndex = widget.blockIndex ?? 0;

    Navigator.of(context).push(
      PageRouteBuilder(
        pageBuilder: (ctx, animation, secondaryAnimation) => _SlideFullScreenView(
          blocks: blocks,
          startIndex: startIndex,
        ),
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          return FadeTransition(opacity: animation, child: child);
        },
      ),
    );
  }

  /// Minimum number of consecutive `- ` lines before a legacy block (one
  /// persisted before [LessonBlock.options] existed) is treated as a
  /// multiple-choice options section.
  static const int _minOptionLines = 2;

  /// A dash line is only an option candidate when it looks like a markdown
  /// list item (`- ` followed by content). A math line such as
  /// `-2x + 6 = 0` is therefore never mistaken for an option.
  static bool _isOptionLine(String trimmed) =>
      trimmed.startsWith('- ') && trimmed.substring(2).trim().isNotEmpty;

  /// Splits quiz content into the question to display and its options.
  ///
  /// [LessonBlock.options] is the contract: when the producer provided it
  /// (even as an empty list) it is authoritative, and dash lines in the
  /// content are ordinary question text. The dash heuristic below only runs
  /// for legacy blocks persisted without the field, where option mode still
  /// requires a run of at least [_minOptionLines] option lines; a lone dash
  /// line stays in the question. Previously any dash line flipped the quiz
  /// into option mode and was stripped from the question, eating math like
  /// `-2x + 6 = 0` (#2240).
  ///
  /// The legacy `?` marker line is always dropped. Legacy `answer:` prose is
  /// left untouched: it is content, never a grading key (#2347).
  ({String question, List<String> options}) _parseQuizContent() {
    final structuredOptions = widget.block.options;
    final lines = widget.block.content.split('\n');
    final questionLines = <String>[];
    final legacyOptions = <String>[];

    var i = 0;
    while (i < lines.length) {
      final trimmed = lines[i].trim();
      if (trimmed == '?') {
        // Legacy multiple-choice marker line; never rendered.
        i++;
        continue;
      }
      if (structuredOptions == null && _isOptionLine(trimmed)) {
        var end = i;
        while (end < lines.length && _isOptionLine(lines[end].trim())) {
          end++;
        }
        if (end - i >= _minOptionLines) {
          for (var j = i; j < end; j++) {
            legacyOptions.add(lines[j].trim().substring(2).trim());
          }
        } else {
          questionLines.addAll(lines.sublist(i, end));
        }
        i = end;
        continue;
      }
      questionLines.add(lines[i]);
      i++;
    }
    return (
      question: questionLines.join('\n').trim(),
      options: structuredOptions ?? legacyOptions,
    );
  }

  /// First expected answer from the structured [LessonBlock.answerKey], for
  /// the post-submit reveal only.
  ///
  /// Legacy `answer:` prose is deliberately not consulted: it is display
  /// content and must never act as a key (#2347).
  String _expectedAnswer() {
    for (final alternative in widget.block.answerKey.split('||')) {
      final trimmed = alternative.trim();
      if (trimmed.isNotEmpty) return trimmed;
    }
    return '';
  }

  Widget _buildQuizCard(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final cs = theme.colorScheme;
    final parsed = _parseQuizContent();
    final options = parsed.options;
    final isShortAnswer = options.isEmpty;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.quiz_outlined, color: cs.tertiary),
                const SizedBox(width: 8),
                Text(
                  l10n.blockTypeQuiz,
                  style: theme.textTheme.titleSmall?.copyWith(fontWeight: AppWeight.title),
                ),
              ],
            ),
            const SizedBox(height: 12),
            RichContentRenderer(
              content: parsed.question,
              textStyle: theme.textTheme.bodyLarge,
            ),
            const SizedBox(height: 16),
            if (!_answers.quizSubmitted) ...[
              if (isShortAnswer)
                TextField(
                  controller: _quizController,
                  decoration: InputDecoration(
                    labelText: l10n.yourAnswer,
                    border: const OutlineInputBorder(),
                    isDense: true,
                  ),
                  enabled: !_grading,
                  onChanged: (v) => setState(() => _answers.quizAnswer = v),
                )
              else
                ..._buildQuizOptions(context, options),
              const SizedBox(height: 12),
              if (_grading)
                // The disabled button alone is silent; announce the wait and
                // keep the visible progress text out of the semantics tree
                // twice (#3673).
                Semantics(
                  container: true,
                  liveRegion: true,
                  excludeSemantics: true,
                  label: l10n.gradingAnswer,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const SizedBox.square(
                        dimension: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                      const SizedBox(width: 8),
                      Text(l10n.gradingAnswer),
                    ],
                  ),
                )
              else
                FilledButton(
                  onPressed: _answers.quizAnswer.trim().isEmpty
                      ? null
                      : () => _submit(_answers.quizAnswer),
                  child: Text(l10n.submitAnswer),
                ),
            ] else ...[
              _buildVerdict(context, l10n, _verdictFor(_answers.quizCorrect)),
              const SizedBox(height: 8),
              if (widget.onStartTutor != null)
                OutlinedButton.icon(
                  onPressed: widget.onStartTutor,
                  icon: const Icon(Icons.smart_toy, size: AppIconSize.small),
                  label: Text(l10n.aiTutor),
                ),
            ],
          ],
        ),
      ),
    );
  }

  /// Post-submit verdict shared by quiz and exercise blocks.
  ///
  /// [_AnswerVerdict.manualReview] is the fail-closed outcome when the block
  /// has no structured answer key: the answer is neither correct nor
  /// incorrect, it is kept for a tutor to review (#2345, #2347, #3394).
  Widget _buildVerdict(
    BuildContext context,
    AppLocalizations l10n,
    _AnswerVerdict verdict,
  ) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final (IconData icon, Color color, String label) = switch (verdict) {
      _AnswerVerdict.correct => (Icons.check_circle, cs.primary, l10n.correct),
      _AnswerVerdict.incorrect => (Icons.cancel, cs.error, l10n.incorrectAnswer),
      _AnswerVerdict.manualReview => (
          Icons.rate_review_outlined,
          cs.tertiary,
          l10n.answerSubmittedForReview,
        ),
    };
    // One merged live region: the verdict and the correct-answer line are
    // announced once as a whole instead of once per inner Text, and the
    // focused node carries the same label (#3673).
    return MergeSemantics(
      key: const Key('lesson-block-verdict'),
      child: Semantics(
        liveRegion: true,
        child: Focus(
          key: const Key('lesson-block-verdict-focus'),
          focusNode: _verdictFocusNode,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(icon, color: color, size: AppIconSize.large),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      label,
                      style: theme.textTheme.titleMedium?.copyWith(color: color),
                    ),
                  ),
                ],
              ),
              if (_expectedAnswer().isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  l10n.correctAnswerIs(_expectedAnswer()),
                  style: theme.textTheme.bodyMedium,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _buildQuizOptions(BuildContext context, List<String> options) {
    if (options.isEmpty) return [];

    return [
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: options.map((clean) {
          final selected = _answers.quizAnswer == clean;
          return ChoiceChip(
            label: Text(clean),
            selected: selected,
            onSelected: _grading ? null : (v) => setState(() => _answers.quizAnswer = v ? clean : ''),
          );
        }).toList(),
      ),
    ];
  }

  bool _grading = false;

  Future<void> _submit(String answer) async {
    if (_grading || _answers.quizSubmitted || _answers.exerciseSubmitted) {
      return;
    }
    final block = widget.block;
    final keys = block.answerKey.split('||').where((key) => key.trim().isNotEmpty).toList();
    bool? correct;
    if (keys.isNotEmpty && answer.trim().isNotEmpty) {
      setState(() => _grading = true);
      try {
        final evaluator = ProviderScope.containerOf(context, listen: false).read(llmAnswerEvaluatorProvider);
        final result = await evaluator.evaluateTextAnswer(
          question: block.content,
          options: block.options ?? const [],
          answer: answer,
          markscheme: Markscheme(correctAnswer: keys.first, acceptableAnswers: keys.skip(1).toList()),
        );
        final grade = result.data;
        if (grade != null && !grade.needsManualReview) correct = grade.isCorrect;
      } catch (error, stack) {
        _logger.w('Lesson grading failed', error, stack);
      }
      if (!mounted) return;
      if (widget.block.id != block.id) {
        setState(() => _grading = false);
        return;
      }
    }
    setState(() {
      _grading = false;
      if (block.type == LessonBlockType.quiz) {
        _answers.quizSubmitted = true;
        _answers.quizCorrect = correct;
      } else {
        _answers.exerciseSubmitted = true;
        _answers.exerciseCorrect = correct;
      }
    });
    widget.onAnswered?.call(block, correct, answer);
    // The focused Submit button is gone; move focus to the verdict once it
    // is mounted so assistive-technology users land on the outcome (#3673).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _verdictFocusNode.requestFocus();
    });
  }

  /// Single mapping from the reported correctness to the displayed verdict,
  /// shared by quiz and exercise so the UI can never drift from
  /// [LessonBlockCard.onAnswered].
  _AnswerVerdict _verdictFor(bool? correct) => switch (correct) {
    true => _AnswerVerdict.correct,
    false => _AnswerVerdict.incorrect,
    null => _AnswerVerdict.manualReview,
  };

  Widget _buildExerciseCard(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final cs = theme.colorScheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.edit_note, color: cs.secondary),
                const SizedBox(width: 8),
                Text(
                  l10n.blockTypeExercise,
                  style: theme.textTheme.titleSmall?.copyWith(fontWeight: AppWeight.title),
                ),
              ],
            ),
            const SizedBox(height: 12),
            RichContentRenderer(
              content: widget.block.content,
              textStyle: theme.textTheme.bodyLarge,
            ),
            const SizedBox(height: 16),
            if (!_answers.exerciseSubmitted) ...[
              TextField(
                controller: _exerciseController,
                maxLines: 4,
                decoration: InputDecoration(
                  labelText: l10n.yourAnswer,
                  border: const OutlineInputBorder(),
                  alignLabelWithHint: true,
                ),
                enabled: !_grading,
                onChanged: (v) => setState(() => _answers.exerciseAnswer = v),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 12,
                runSpacing: 8,
                children: [
                  if (_grading)
                    Semantics(
                      container: true,
                      liveRegion: true,
                      excludeSemantics: true,
                      label: l10n.gradingAnswer,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const SizedBox.square(
                            dimension: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                          const SizedBox(width: 8),
                          Text(l10n.gradingAnswer),
                        ],
                      ),
                    )
                  else
                    FilledButton(
                      onPressed: _answers.exerciseAnswer.trim().isEmpty
                          ? null
                          : () => _submit(_answers.exerciseAnswer),
                      child: Text(l10n.submitAnswer),
                    ),
                ],
              ),
            ] else ...[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: cs.secondaryContainer.withValues(alpha: 0.3),
                  borderRadius: AppRadius.circularSm,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(l10n.yourAnswer, style: theme.textTheme.labelMedium),
                    const SizedBox(height: 4),
                    Text(_answers.exerciseAnswer, style: theme.textTheme.bodyMedium),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              _buildVerdict(
                context,
                l10n,
                _verdictFor(_answers.exerciseCorrect),
              ),
              if (widget.onStartTutor != null) ...[
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: widget.onStartTutor,
                  icon: const Icon(Icons.smart_toy, size: AppIconSize.small),
                  label: Text(l10n.aiTutor),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildExampleCard(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Card(
      color: cs.tertiaryContainer.withValues(alpha: 0.3),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.lightbulb, color: cs.tertiary, size: AppIconSize.inline),
                const SizedBox(width: 8),
                Text(
                  AppLocalizations.of(context)!.blockTypeExample,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: AppWeight.title,
                    color: cs.onTertiaryContainer,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            RichContentRenderer(
              content: widget.block.content,
              textStyle: theme.textTheme.bodyLarge?.copyWith(
                color: cs.onTertiaryContainer,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSummaryCard(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Card(
      color: cs.primaryContainer.withValues(alpha: 0.3),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.checklist, color: cs.primary, size: AppIconSize.inline),
                const SizedBox(width: 8),
                Text(
                  AppLocalizations.of(context)!.blockTypeSummary,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: AppWeight.title,
                    color: cs.onPrimaryContainer,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            RichContentRenderer(
              content: widget.block.content,
              textStyle: theme.textTheme.bodyLarge?.copyWith(
                color: cs.onPrimaryContainer,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTextCard(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.description, color: theme.colorScheme.primary, size: AppIconSize.inline),
                const SizedBox(width: 8),
                Text(
                  AppLocalizations.of(context)!.blockTypeExplanation,
                  style: theme.textTheme.titleSmall?.copyWith(fontWeight: AppWeight.title),
                ),
              ],
            ),
            const SizedBox(height: 12),
            RichContentRenderer(
              content: widget.block.content,
              textStyle: theme.textTheme.bodyLarge,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildVisualCard(BuildContext context, {required bool isAnalogy}) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final cs = theme.colorScheme;
    final icon = isAnalogy ? Icons.compare : Icons.insights;
    final label = isAnalogy ? l10n.blockTypeAnalogy : l10n.blockTypeVisual;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, color: cs.tertiary, size: AppIconSize.inline),
                const SizedBox(width: 8),
                Text(
                  label,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: AppWeight.title,
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Semantics(
              label: label,
              child: RichContentRenderer(
                content: widget.block.content,
                textStyle: theme.textTheme.bodyLarge,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Fullscreen slide viewer pushed by [_showSlideFullScreenDialog].
///
/// A raw [PageRouteBuilder] has no lifecycle of its own, so the
/// [PageController] must be owned by a [State] to be disposed in
/// [State.dispose] — otherwise every open/close leaks a controller
/// (with its scroll position and listeners).
class _SlideFullScreenView extends StatefulWidget {
  const _SlideFullScreenView({required this.blocks, required this.startIndex});

  final List<LessonBlock> blocks;
  final int startIndex;

  @override
  State<_SlideFullScreenView> createState() => _SlideFullScreenViewState();
}

class _SlideFullScreenViewState extends State<_SlideFullScreenView> {
  late final PageController _pageController =
      PageController(initialPage: widget.startIndex);

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _showPage(int index) {
    if (MediaQuery.disableAnimationsOf(context)) {
      _pageController.jumpToPage(index);
      return;
    }
    unawaited(
      _pageController.animateToPage(
        index,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeInOut,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final blocks = widget.blocks;
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.blockTypeSlide),
        leading: IconButton(
          icon: const Icon(Icons.close),
          tooltip: l10n.close,
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: PageView.builder(
              controller: _pageController,
              // Nothing else tells a screen reader it changed (#3677).
              onPageChanged: (index) => unawaited(
                SemanticsService.sendAnnouncement(
                  View.of(context),
                  l10n.pageIndicator(index + 1, blocks.length),
                  Directionality.of(context),
                ),
              ),
              itemCount: blocks.length,
              itemBuilder: (context, i) {
                final block = blocks[i];
                return InteractiveViewer(
                  minScale: 1.0,
                  maxScale: 4.0,
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(32),
                    physics: const AlwaysScrollableScrollPhysics(),
                    child: Column(
                      children: [
                        Text(
                          l10n.pageIndicator(i + 1, blocks.length),
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 24),
                        RichContentRenderer(
                          content: block.content,
                          textStyle: Theme.of(context).textTheme.headlineMedium?.copyWith(
                            fontWeight: AppWeight.emphasis,
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          if (blocks.length > 1)
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconButton(
                      icon: const Icon(Icons.chevron_left),
                      tooltip: AppLocalizations.of(context)!.previous,
                      onPressed: () {
                        final current = _pageController.page?.round() ?? 0;
                        if (current > 0) {
                          _showPage(current - 1);
                        }
                      },
                    ),
                    const SizedBox(width: 16),
                    ListenableBuilder(
                      listenable: _pageController,
                      builder: (context, _) {
                        final current = (_pageController.page?.round() ?? 0) + 1;
                        return Text(
                          l10n.pageIndicator(current, blocks.length),
                          style: Theme.of(context).textTheme.bodyMedium,
                        );
                      },
                    ),
                    const SizedBox(width: 16),
                    IconButton(
                      icon: const DirectionalChevron(),
                      tooltip: AppLocalizations.of(context)!.next,
                      onPressed: () {
                        final current = _pageController.page?.round() ?? 0;
                        if (current < blocks.length - 1) {
                          _showPage(current + 1);
                        }
                      },
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
