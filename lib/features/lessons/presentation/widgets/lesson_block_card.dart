import 'package:flutter/material.dart';
import 'package:studyking/core/widgets/row_leading.dart';
import 'package:studyking/core/constants/app_radius.dart';
import 'package:studyking/core/theme/app_typography.dart';
import 'package:studyking/core/theme/app_icon_size.dart';
import '../../../../core/data/enums.dart';
import 'package:studyking/features/lessons/data/models/lesson_block_model.dart';
import 'package:studyking/core/utils/string_extensions.dart';
import '../../../../core/widgets/rich_content_renderer.dart';
import '../../../../l10n/generated/app_localizations.dart';

class LessonBlockCard extends StatefulWidget {
  final LessonBlock block;
  final VoidCallback? onStartTutor;
  final List<LessonBlock>? allBlocks;
  final int? blockIndex;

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
  bool quizCorrect = false;
  String exerciseAnswer = '';
  bool exerciseSubmitted = false;
}

class _LessonBlockCardState extends State<LessonBlockCard> {
  static final RegExp _declaredAnswerPattern =
      RegExp(r'answer\s*:\s*(.+)', caseSensitive: false);

  final LessonBlockAnswerState _internalAnswers = LessonBlockAnswerState();

  LessonBlockAnswerState get _answers =>
      widget.answerState ?? _internalAnswers;

  late final TextEditingController _quizController;
  late final TextEditingController _exerciseController;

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
    if (oldWidget.answerState != widget.answerState) {
      _quizController.text = _answers.quizAnswer;
      _exerciseController.text = _answers.exerciseAnswer;
    }
  }

  @override
  void dispose() {
    _quizController.dispose();
    _exerciseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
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
    return switch (slideType) {
      SlideType.title => AppLocalizations.of(context)?.blockTypeSlide ?? 'Slide',
      SlideType.concept => AppLocalizations.of(context)?.blockTypeSlide ?? 'Slide',
      SlideType.definition => AppLocalizations.of(context)?.blockTypeSlide ?? 'Slide',
      SlideType.formula => AppLocalizations.of(context)?.blockTypeSlide ?? 'Slide',
      SlideType.example => AppLocalizations.of(context)?.blockTypeExample ?? 'Example',
      SlideType.summary => AppLocalizations.of(context)?.blockTypeSummary ?? 'Summary',
      SlideType.quiz => AppLocalizations.of(context)?.blockTypeQuiz ?? 'Quiz',
      SlideType.reference => AppLocalizations.of(context)?.blockTypeSlide ?? 'Slide',
      SlideType.tableOfContents => AppLocalizations.of(context)?.blockTypeSlide ?? 'Slide',
      null => AppLocalizations.of(context)?.blockTypeSlide ?? 'Slide',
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

  List<String> _quizOptions() {
    final options = <String>[];
    for (final line in widget.block.content.split('\n')) {
      final trimmed = line.trim();
      if (!trimmed.startsWith('-')) continue;
      final clean = trimmed.substring(1).trim();
      if (clean.isNotEmpty) options.add(clean);
    }
    return options;
  }

  /// Question text shown to the student before submission.
  ///
  /// Strips option lines (`- ...`), the legacy `?` marker line, and any
  /// declared-answer segment (`answer: ...`, on its own line or inline
  /// after the question) — that segment is exactly what [_submitQuiz]
  /// grades against, so rendering it would spoil the answer. Grading
  /// still reads [LessonBlock.content] directly, so the declared answer
  /// is only hidden from display, and is revealed after submission via
  /// [_expectedQuizAnswer].
  String _quizQuestionContent() {
    final questionLines = <String>[];
    for (final line in widget.block.content.split('\n')) {
      final trimmed = line.trim();
      if (trimmed == '?') continue;
      if (trimmed.startsWith('-') && trimmed.substring(1).trim().isNotEmpty) {
        continue;
      }
      final answerMatch = _declaredAnswerPattern.firstMatch(line);
      if (answerMatch != null) {
        final visible = line.substring(0, answerMatch.start).trim();
        if (visible.isNotEmpty) questionLines.add(visible);
        continue;
      }
      questionLines.add(line);
    }
    return questionLines.join('\n').trim();
  }

  /// First expected answer (from `answerKey`, else the declared
  /// `answer:` segment), for the post-submit reveal only.
  String _expectedQuizAnswer() {
    final keyed = widget.block.answerKey.trim();
    final source = keyed.isNotEmpty
        ? keyed
        : (_declaredAnswerPattern.firstMatch(widget.block.content)
                ?.group(1) ??
            '');
    for (final alternative in source.split('||')) {
      final trimmed = alternative.trim();
      if (trimmed.isNotEmpty) return trimmed;
    }
    return '';
  }

  Widget _buildQuizCard(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final cs = theme.colorScheme;
    final options = _quizOptions();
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
              content: _quizQuestionContent(),
              textStyle: theme.textTheme.bodyLarge,
            ),
            const SizedBox(height: 16),
            if (!_answers.quizSubmitted) ...[
              if (isShortAnswer)
                TextField(
                  controller: _quizController,
                  decoration: InputDecoration(
                    hintText: l10n.yourAnswer,
                    border: const OutlineInputBorder(),
                    isDense: true,
                  ),
                  onChanged: (v) => setState(() => _answers.quizAnswer = v),
                )
              else
                ..._buildQuizOptions(context, options),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: _answers.quizAnswer.trim().isEmpty ? null : _submitQuiz,
                child: Text(l10n.submitAnswer),
              ),
            ] else ...[
              Icon(
                _answers.quizCorrect ? Icons.check_circle : Icons.cancel,
                color: _answers.quizCorrect ? cs.primary : cs.error,
                size: AppIconSize.large,
              ),
              const SizedBox(height: 8),
              Text(
                _answers.quizCorrect ? l10n.correct : l10n.incorrectAnswer,
                style: theme.textTheme.titleMedium?.copyWith(
                  color: _answers.quizCorrect ? cs.primary : cs.error,
                ),
              ),
              if (_expectedQuizAnswer().isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  l10n.correctAnswerIs(_expectedQuizAnswer()),
                  style: theme.textTheme.bodyMedium,
                ),
              ],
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
            onSelected: (v) => setState(() => _answers.quizAnswer = v ? clean : ''),
          );
        }).toList(),
      ),
    ];
  }

  void _submitQuiz() {
    final answer = _answers.quizAnswer.trim();
    final answerKey = widget.block.answerKey;
    bool correct;
    if (answer.normalized.isEmpty) {
      // A blank answer can never be correct; every string contains ''.
      correct = false;
    } else if (answerKey.isNotEmpty) {
      final keys = answerKey.split('||').map((k) => k.normalized);
      correct = keys.any((k) => k.isNotEmpty && answer.normalized == k);
    } else {
      final declared =
          _declaredAnswerPattern.firstMatch(widget.block.content)?.group(1) ??
              '';
      final keys = declared.split('||').map((k) => k.normalized);
      correct = keys.any((k) => k.isNotEmpty && answer.normalized == k);
    }
    setState(() {
      _answers.quizSubmitted = true;
      _answers.quizCorrect = correct;
    });
  }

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
                  hintText: l10n.yourAnswer,
                  border: const OutlineInputBorder(),
                  alignLabelWithHint: true,
                ),
                onChanged: (v) => setState(() => _answers.exerciseAnswer = v),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  FilledButton(
                    onPressed: _answers.exerciseAnswer.isEmpty ? null : _submitExercise,
                    child: Text(l10n.submitAnswer),
                  ),
                  const SizedBox(width: 12),
                  if (widget.onStartTutor != null)
                    OutlinedButton.icon(
                      onPressed: widget.onStartTutor,
                      icon: const Icon(Icons.smart_toy, size: AppIconSize.small),
                      label: Text(l10n.aiTutor),
                    ),
                ],
              ),
            ] else ...[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: cs.secondaryContainer.withValues(alpha: 0.3),
                  borderRadius: BorderRadius.circular(AppRadius.sm),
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
            ],
          ],
        ),
      ),
    );
  }

  void _submitExercise() {
    setState(() => _answers.exerciseSubmitted = true);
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
                          _pageController.previousPage(
                            duration: const Duration(milliseconds: 300),
                            curve: Curves.easeInOut,
                          );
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
                          _pageController.nextPage(
                            duration: const Duration(milliseconds: 300),
                            curve: Curves.easeInOut,
                          );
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
