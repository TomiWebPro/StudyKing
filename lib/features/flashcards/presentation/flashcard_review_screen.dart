// ignore_for_file: discarded_futures, unawaited_futures
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/widgets/r99/r99_press.dart';
import 'package:studyking/core/widgets/n77/n77_sheet.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/routes/app_router.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/core/theme/n77_shapes.dart';
import 'package:studyking/core/theme/n77_style.dart';
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/theme/room_behind.dart';
import 'package:studyking/core/widgets/r99/r99_ledger.dart';
import 'package:studyking/core/widgets/r99/r99_marks.dart';
import 'package:studyking/core/widgets/r99/r99_paper.dart';
import 'package:studyking/core/widgets/n77/n77_parts.dart';
import 'package:studyking/core/widgets/loading_indicator.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/widgets/error_retry_widget.dart';
import 'package:studyking/features/flashcards/data/models/flashcard_model.dart';
import 'package:studyking/features/flashcards/providers/flashcard_providers.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

/// Student-facing review surface for the flashcards generated from ingested
/// material.
///
/// Without this screen the flashcard subsystem was a dead end: the ingestion
/// pipeline could generate cards and the [FlashcardReviewService] could schedule
/// SM-2 reviews, but nothing in the app ever displayed a card. This screen
/// closes the learning loop â€” due cards are listed, the answer can be revealed,
/// and a recall grade is persisted so the next review date advances.
class FlashcardReviewScreen extends ConsumerStatefulWidget {
  /// Optional subject scope. When omitted every due card is reviewed, which is
  /// what the dashboard entry uses.
  final String? subjectId;

  const FlashcardReviewScreen({super.key, this.subjectId});

  @override
  ConsumerState<FlashcardReviewScreen> createState() =>
      _FlashcardReviewScreenState();
}

class _FlashcardReviewScreenState extends ConsumerState<FlashcardReviewScreen> {
  static final Logger _logger = const Logger('FlashcardReviewScreen');

  List<Flashcard> _cards = const [];
  int _index = 0;
  int _reviewedCount = 0;
  bool _revealed = false;
  bool _isLoading = true;
  bool _loadFailed = false;
  bool _isSaving = false;

  /// Receives focus when the answer is revealed: the Show-answer button that
  /// had focus is removed from the tree, so keyboard/switch users would
  /// otherwise restart navigation from the scope root (#3805). It is not a
  /// traversal stop (skipTraversal), only a programmatic announcement target.
  final FocusNode _answerFocusNode = FocusNode(
    debugLabel: 'Flashcard revealed answer',
  );

  @override
  void initState() {
    super.initState();
    _loadDueCards();
  }

  @override
  void dispose() {
    _answerFocusNode.dispose();
    super.dispose();
  }

  Future<void> _loadDueCards() async {
    setState(() {
      _isLoading = true;
      _loadFailed = false;
    });

    final result = await ref
        .read(flashcardReviewServiceProvider)
        .getDueFlashcards(subjectId: widget.subjectId);

    if (!mounted) return;
    if (result.isFailure) {
      _logger.w('Failed to load due flashcards: ${result.error}');
    }
    setState(() {
      _isLoading = false;
      _loadFailed = result.isFailure;
      _cards = result.data ?? const [];
      _index = 0;
      _reviewedCount = 0;
      _revealed = false;
    });
  }

  void _revealAnswer() {
    setState(() => _revealed = true);
    // The focused Show-answer button is gone; land on the revealed answer
    // so it is announced instead of losing focus to the scope root (#3805).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _revealed) _answerFocusNode.requestFocus();
    });
  }

  /// Persists a recall grade on the SM-2 scale (0â€“5, `>= 3` is a pass).
  ///
  /// A failed save must not advance the card: the student would otherwise
  /// "review" a card whose next review date never moved, silently losing the
  /// schedule.
  Future<void> _grade(int grade) async {
    if (_isSaving || _index >= _cards.length) return;
    final card = _cards[_index];

    setState(() => _isSaving = true);
    final result = await ref
        .read(flashcardReviewServiceProvider)
        .recordReview(flashcardId: card.id, grade: grade);

    if (!mounted) return;
    if (result.isFailure) {
      _logger.w(
        'Failed to record flashcard review for ${card.id}',
        result.error,
      );
      setState(() => _isSaving = false);
      final l10n = AppLocalizations.of(context)!;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(l10n.flashcardSaveFailed)));
      return;
    }

    // The dashboard's FutureProvider caches the due count for the life of
    // the process; refresh it so the badge reflects this review now.
    ref.invalidate(flashcardDueCountProvider);

    setState(() {
      _isSaving = false;
      _reviewedCount++;
      _index++;
      _revealed = false;
    });
    // The dashboard keeps this provider subscribed (wantKeepAlive), so a
    // cached Future would otherwise show the pre-review due count until an
    // app restart. Invalidate so the next read refetches.
    ref.invalidate(flashcardDueCountProvider);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Scaffold(
      appBar: AppBar(
        title: N77Head(
          l10n.flashcards,
          fact: _cards.isEmpty
              ? null
              : l10n.flashcardProgress(_index + 1, _cards.length),
        ),
      ),
      body: SafeArea(child: _buildBody(l10n)),
    );
  }

  Widget _buildBody(AppLocalizations l10n) {
    if (_isLoading) {
      return const Center(child: LoadingIndicator());
    }

    if (_loadFailed) {
      return ErrorRetryWidget(
        message: l10n.flashcardLoadFailed,
        onRetry: _loadDueCards,
      );
    }

    if (_cards.isEmpty) {
      return _buildEmptyState(l10n);
    }

    if (_index >= _cards.length) {
      return _buildCompletionState(l10n);
    }

    return _buildReviewCard(l10n);
  }

  Widget _buildEmptyState(AppLocalizations l10n) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.style_outlined,
              size: 64,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 16),
            Text(
              l10n.flashcardNoDue,
              style: theme.textTheme.bodyLarge,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            FilledButton.tonalIcon(
              style: AppTheme.tonalButtonStyle(context),
              onPressed: _loadDueCards,
              icon: const Icon(Icons.refresh),
              label: Text(l10n.checkAgain),
            ),
            const SizedBox(height: 8),
            // Cards are made from material, so this is where they come from.
            TextButton(
              onPressed: () => Navigator.pushNamed(context, AppRoutes.upload),
              child: Text(l10n.uploadMaterials),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCompletionState(AppLocalizations l10n) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.check_circle_outline,
              size: 64,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(height: 16),
            Text(
              l10n.flashcardReviewComplete(_reviewedCount),
              style: theme.textTheme.bodyLarge,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: () => Navigator.pop(context),
              child: Text(l10n.close),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildReviewCard(AppLocalizations l10n) {
    final theme = Theme.of(context);
    final card = _cards[_index];
    final archive = R99Style.maybeOf(context) != null;
    final city = N77Style.maybeOf(context);

    return Padding(
      // A card is held in the hand: it does not grow with the screen.
      padding: EdgeInsets.symmetric(
        vertical: 16,
        horizontal: hasRoomBehind(context)
            ? math.max(
                city == null ? 16 : ResponsiveUtils.screenPadding(context).left,
                ResponsiveUtils.columnInset(context, 860),
              )
            : 16,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: LinearProgressIndicator(
                  // In 2077 it shows what is done.
                  value:
                      (city != null && !_revealed ? _index : _index + 1) /
                      _cards.length,
                ),
              ),
              // With a large title it stands below that.
              if (N77Head.of(context) == null) ...[
                const SizedBox(width: 12),
                Text(
                  l10n.flashcardProgress(_index + 1, _cards.length),
                  style: theme.textTheme.labelMedium,
                ),
              ],
            ],
          ),
          const SizedBox(height: 16),
          Flexible(
            // The key stands right below a plate, which has its own height.
            fit: city != null ? FlexFit.loose : FlexFit.tight,
            // One merged node: the child text would otherwise be read a
            // second time on top of the label. When the answer is revealed
            // the node becomes a live region so a screen reader announces it.
            // The Focus wrapper is the programmatic landing target after
            // revealing (#3805); it is not part of the traversal order.
            child: Focus(
              key: const ValueKey('flashcard-answer-focus'),
              focusNode: _answerFocusNode,
              skipTraversal: true,
              child: Semantics(
                container: true,
                excludeSemantics: true,
                liveRegion: _revealed,
                label: _revealed ? '${card.front}\n${card.back}' : card.front,
                child: archive
                    ? _indexCard(card.front, _revealed ? card.back : null)
                    : city != null
                    ? _plate(city, card.front, _revealed ? card.back : null)
                    : Card(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(card.front, style: theme.textTheme.headlineSmall),
                        if (_revealed) ...[
                          const Divider(height: 32),
                          Text(card.back, style: theme.textTheme.bodyLarge),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          if (!_revealed)
            _key(
              city,
              FilledButton(
                onPressed: _isSaving ? null : _revealAnswer,
                child: Text(l10n.flashcardShowAnswer),
              ),
            )
          else
            Wrap(
              alignment: city == null
                  ? WrapAlignment.center
                  : WrapAlignment.start,
              spacing: 8,
              runSpacing: 8,
              children: [
                _gradeButton(l10n.flashcardAgain, 0, N77Style.lowOf(context)),
                _gradeButton(l10n.flashcardHard, 3, theme.colorScheme.tertiary),
                _gradeButton(l10n.flashcardGood, 4, theme.colorScheme.primary),
                _gradeButton(
                  l10n.flashcardEasy,
                  5,
                  theme.colorScheme.secondary,
                ),
              ],
            ),
        ],
      ),
    );
  }

  /// A plate as large as a card, with the next one behind it.
  Widget _key(N77Style? city, Widget key) =>
      city == null ? key : N77Key(child: key);

  Widget _plate(N77Style style, String front, String? back) => LayoutBuilder(
    builder: (context, constraints) {
      final text = Theme.of(context).textTheme;
      final more = _index + 1 < _cards.length;
      return SizedBox(
          height: math.min(constraints.maxHeight, 440),
          child: Stack(
            children: [
              if (more)
                Positioned.fill(
                  left: 14,
                  right: 14,
                  top: 40,
                  child: N77Panel(
                    style: style,
                    cuts: const N77Cuts.end(22),
                    color: style.well,
                    child: const SizedBox(),
                  ),
                ),
              Positioned.fill(
                bottom: more ? 12 : 0,
                child: N77Panel(
                  style: style,
                  cuts: const N77Cuts.across(22),
                  edge: style.lineStrong,
                  child: Center(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(28),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            front,
                            textAlign: TextAlign.center,
                            style: text.headlineMedium?.copyWith(
                              color: style.text,
                            ),
                          ),
                          if (back != null) ...[
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 22),
                              child: SizedBox(
                                width: 56,
                                height: 3,
                                child: ColoredBox(color: style.signal),
                              ),
                            ),
                            Text(
                              back,
                              textAlign: TextAlign.center,
                              style: text.bodyLarge?.copyWith(fontSize: 20),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
      );
    },
  );

  /// A real card out of the drawer, the brightest thing on the page.
  Widget _indexCard(String front, String? back) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 8, 4, 12),
    child: R99Paper(
      padding: EdgeInsets.zero,
      child: Builder(
        builder: (context) {
          final text = Theme.of(context).textTheme;
          final style = R99Style.maybeOf(context)!;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              R99PaperHead(
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: R99Index(_index + 1, color: style.accentText),
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(front, style: text.headlineMedium),
                      if (back != null) ...[
                        const SizedBox(height: 22),
                        R99Heading(style: style, title: '', ruled: true),
                        const SizedBox(height: 18),
                        Text(back, style: text.bodyLarge),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    ),
  );

  Widget _gradeButton(String label, int grade, Color color) {
    return OutlinedButton(
      onPressed: _isSaving ? null : () => _grade(grade),
      style: R99Press.on(context, outlined: true, OutlinedButton.styleFrom(
        foregroundColor: color,
        side: BorderSide(color: color),
      )),
      child: Text(label),
    );
  }
}
