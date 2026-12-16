import 'package:flutter/material.dart';
import 'package:studyking/core/widgets/loading_indicator.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/widgets/error_retry_widget.dart';
import 'package:studyking/features/flashcards/data/models/flashcard_model.dart';
import 'package:studyking/features/flashcards/providers/flashcard_providers.dart';
import 'package:studyking/features/practice/providers/practice_providers.dart'
    show practiceClockProvider;
import 'package:studyking/l10n/generated/app_localizations.dart';

/// Student-facing review surface for the flashcards generated from ingested
/// material.
///
/// Without this screen the flashcard subsystem was a dead end: the ingestion
/// pipeline could generate cards and the [FlashcardReviewService] could schedule
/// SM-2 reviews, but nothing in the app ever displayed a card. This screen
/// closes the learning loop — due cards are listed, the answer can be revealed,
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

  /// When the current card became visible, so the review is recorded with the
  /// time the student actually spent recalling it (study time/streak input).
  DateTime? _cardShownAt;

  Clock get _clock => ref.read(practiceClockProvider);

  @override
  void initState() {
    super.initState();
    _loadDueCards();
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
      _cardShownAt = _clock.now();
    });
  }

  void _revealAnswer() {
    setState(() => _revealed = true);
  }

  /// Persists a recall grade on the SM-2 scale (0–5, `>= 3` is a pass).
  ///
  /// A failed save must not advance the card: the student would otherwise
  /// "review" a card whose next review date never moved, silently losing the
  /// schedule.
  Future<void> _grade(int grade) async {
    if (_isSaving || _index >= _cards.length) return;
    final card = _cards[_index];
    final now = _clock.now();
    final timeSpentMs = _cardShownAt == null
        ? 0
        : now.difference(_cardShownAt!).inMilliseconds;

    setState(() => _isSaving = true);
    final result = await ref
        .read(flashcardReviewServiceProvider)
        .recordReview(
          flashcardId: card.id,
          grade: grade,
          timeSpentMs: timeSpentMs < 0 ? 0 : timeSpentMs,
        );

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

    setState(() {
      _isSaving = false;
      _reviewedCount++;
      _index++;
      _revealed = false;
      _cardShownAt = _clock.now();
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.flashcards)),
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
              onPressed: _loadDueCards,
              icon: const Icon(Icons.refresh),
              label: Text(l10n.retry),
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

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: LinearProgressIndicator(
                  value: (_index + 1) / _cards.length,
                ),
              ),
              const SizedBox(width: 12),
              Text(
                l10n.flashcardProgress(_index + 1, _cards.length),
                style: theme.textTheme.labelMedium,
              ),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: Semantics(
              button: !_revealed,
              label: _revealed ? card.back : card.front,
              child: Card(
                child: InkWell(
                  onTap: _revealed ? null : _revealAnswer,
                  borderRadius: BorderRadius.circular(12),
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(card.front, style: theme.textTheme.headlineSmall),
                        if (_revealed) ...[
                          const Divider(height: 32),
                          Text(card.back, style: theme.textTheme.bodyLarge),
                        ] else ...[
                          const SizedBox(height: 24),
                          Text(
                            l10n.flashcardTapToReveal,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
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
            FilledButton(
              onPressed: _isSaving ? null : _revealAnswer,
              child: Text(l10n.flashcardShowAnswer),
            )
          else
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                _gradeButton(l10n.flashcardAgain, 0, theme.colorScheme.error),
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

  Widget _gradeButton(String label, int grade, Color color) {
    return OutlinedButton(
      onPressed: _isSaving ? null : () => _grade(grade),
      style: OutlinedButton.styleFrom(
        foregroundColor: color,
        side: BorderSide(color: color),
      ),
      child: Text(label),
    );
  }
}
