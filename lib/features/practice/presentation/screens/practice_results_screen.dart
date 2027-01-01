import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/widgets/n77/n77_sheet.dart';
import 'package:studyking/core/theme/app_typography.dart';
import 'package:intl/intl.dart';
import 'package:studyking/core/theme/app_icon_size.dart';
import 'package:studyking/core/theme/n77_style.dart';
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/theme/room_behind.dart';
import 'package:studyking/core/widgets/n77/n77_parts.dart';
import 'package:studyking/core/widgets/r99/r99_ledger.dart';
import 'package:share_plus/share_plus.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/services/answer_validation_service.dart';
import 'package:studyking/core/utils/share_origin.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/multi_answer_codec.dart';
import 'package:studyking/core/utils/number_format_utils.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/core/utils/share_helper.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/core/data/models/question_model.dart';

class QuestionReviewData {
  final Question question;
  final String? userAnswer;
  final String? correctAnswer;
  final bool isCorrect;

  const QuestionReviewData({
    required this.question,
    this.userAnswer,
    this.correctAnswer,
    required this.isCorrect,
  });

  bool get isManual => question.model == null;

  /// A review entry with no user answer was never answered (skipped or
  /// never reached) and must not be displayed or counted as incorrect.
  bool get isAnswered => userAnswer != null;
}

class PracticeResultsScreen extends StatelessWidget {
  static final Logger _logger = const Logger('PracticeResultsScreen');

  final int totalQuestions;
  final int correctAnswers;

  /// Number of questions the student actually answered. Skipped or
  /// never-reached questions are excluded from the accuracy denominator,
  /// matching the exam result accuracy. Defaults to [totalQuestions] when
  /// the caller has no answered count (e.g. a plain results preview).
  final int? answeredQuestions;
  final VoidCallback onPracticeAgain;
  final Map<String, double> topicBreakdown;
  final List<QuestionReviewData>? reviewQuestions;

  /// Local clock used for the 1999 result stamp date.
  final DateTime Function() clock;

  const PracticeResultsScreen({
    super.key,
    required this.totalQuestions,
    required this.correctAnswers,
    required this.onPracticeAgain,
    this.answeredQuestions,
    this.topicBreakdown = const {},
    this.reviewQuestions,
    this.clock = DateTime.now,
  });

  List<QuestionReviewData> get _answeredReviewQuestions =>
      (reviewQuestions ?? const <QuestionReviewData>[])
          .where((r) => r.isAnswered)
          .toList();

  int get _accuracyDenominator => answeredQuestions ?? totalQuestions;

  double get _accuracy {
    final denominator = _accuracyDenominator;
    if (denominator <= 0) return 0.0;
    return (correctAnswers / denominator) * 100;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final accuracy = _accuracy;
    final archive = R99Style.maybeOf(context);
    final city = N77Style.maybeOf(context);

    return Scaffold(
      appBar: AppBar(
        title: N77Head(l10n.sessionResults),
        actions: [
          IconButton(
            icon: const Icon(Icons.share),
            tooltip: l10n.share,
            onPressed: () async {
              await _shareResults(context);
            },
          ),
        ],
      ),
      body: FocusTraversalGroup(
        // Makes the FocusTraversalOrder below count (#3440).
        policy: OrderedTraversalPolicy(),
        child: SingleChildScrollView(
          padding: !hasRoomBehind(context)
              ? ResponsiveUtils.screenPadding(context)
              // Label and figure of a row must be read together.
              : ResponsiveUtils.screenPadding(context).add(
                  EdgeInsets.symmetric(
                    horizontal: ResponsiveUtils.columnInset(context, 920),
                  ),
                ),
          physics: const AlwaysScrollableScrollPhysics(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (archive != null)
                _verdict(context, archive, l10n)
              else if (city != null)
                _score(context, city, l10n)
              else
                Text(
                  l10n.practiceComplete,
                  style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                    fontWeight: AppWeight.emphasis,
                  ),
                ),
              SizedBox(height: ResponsiveUtils.verticalSpacing(context) * 2),
              if (city != null)
                N77Strip(
                  style: city,
                  items: [
                    (
                      l10n.totalQuestions,
                      formatDecimal(totalQuestions.toDouble(), l10n.localeName),
                    ),
                    (
                      l10n.correctAnswers,
                      formatDecimal(correctAnswers.toDouble(), l10n.localeName),
                    ),
                  ],
                )
              else ...[
                MergeSemantics(
                  child: _buildStatRow(
                    context,
                    l10n.totalQuestions,
                    formatDecimal(totalQuestions.toDouble(), l10n.localeName),
                  ),
                ),
                SizedBox(height: ResponsiveUtils.verticalSpacing(context)),
                MergeSemantics(
                  child: _buildStatRow(
                    context,
                    l10n.correctAnswers,
                    '${formatDecimal(correctAnswers.toDouble(), l10n.localeName)} / ${formatDecimal(totalQuestions.toDouble(), l10n.localeName)}',
                  ),
                ),
              ],
              // Told by the figure at the top.
              if (!hasRoomBehind(context)) ...[
                SizedBox(height: ResponsiveUtils.verticalSpacing(context)),
                MergeSemantics(
                  child: _buildStatRow(
                    context,
                    l10n.accuracy,
                    formatPercentWhole(accuracy, l10n.localeName),
                  ),
                ),
              ],
              if (topicBreakdown.isNotEmpty) ...[
                SizedBox(height: ResponsiveUtils.verticalSpacing(context) * 2),
                Text(
                  l10n.topicBreakdown,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: AppWeight.title,
                  ),
                ),
                SizedBox(height: ResponsiveUtils.verticalSpacing(context)),
                if (city != null)
                  _topics(context, city, l10n)
                else
                  ...topicBreakdown.entries.map(
                    (e) => _buildStatRow(
                      context,
                      e.key,
                      formatPercentWhole(e.value * 100, l10n.localeName),
                    ),
                  ),
              ],
              if (_answeredReviewQuestions.isNotEmpty) ...[
                SizedBox(height: ResponsiveUtils.verticalSpacing(context) * 2),
                _buildManualAiBreakdown(context),
                SizedBox(height: ResponsiveUtils.verticalSpacing(context) * 2),
              ],
              if (_answeredReviewQuestions.isNotEmpty) ...[
                SizedBox(height: ResponsiveUtils.verticalSpacing(context)),
                _placed(
                  city,
                  Semantics(
                    label: l10n.reviewMistakes,
                    child: OutlinedButton.icon(
                      onPressed: () => _showReviewDialog(context),
                      icon: const Icon(Icons.rate_review_outlined),
                      label: Text(l10n.reviewMistakes),
                    ),
                  ),
                ),
              ],
              SizedBox(height: ResponsiveUtils.verticalSpacing(context) * 2),
              _placed(
                city,
                FocusTraversalOrder(
                  order: const NumericFocusOrder(1),
                  child: Semantics(
                    label: l10n.practiceAgain,
                    child: ElevatedButton.icon(
                      onPressed: onPracticeAgain,
                      icon: const Icon(Icons.refresh),
                      label: Text(l10n.practiceAgain),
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

  /// The result, and the stamp that makes it official.
  Widget _verdict(BuildContext context, R99Style style, AppLocalizations l10n) {
    final wide = MediaQuery.sizeOf(context).width >= 560;
    final text = Theme.of(context).textTheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l10n.practiceComplete, style: text.headlineMedium),
              const SizedBox(height: 20),
              MergeSemantics(
                child: R99Figure(
                  style: style,
                  value: formatPercentWhole(_accuracy, l10n.localeName),
                  label: l10n.accuracy,
                  scale: wide ? 2.5 : 1.9,
                  ruled: false,
                ),
              ),
            ],
          ),
        ),
        R99Stamp(
          style: style,
          value: '$correctAnswers/$_accuracyDenominator',
          date: DateFormat('dd . MM . yy', 'en').format(clock()),
          size: wide ? 176 : 124,
        ),
      ],
    );
  }

  Widget _placed(N77Style? city, Widget key) =>
      city == null ? Center(child: key) : N77Key(child: key);

  /// What went well and what did not, to be compared at a glance.
  Widget _topics(BuildContext context, N77Style style, AppLocalizations l10n) {
    final wide = !ResponsiveUtils.breakpointOf(context).isXs;
    return N77Panel(
      style: style,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      child: Column(
        children: [
          for (final MapEntry(key: name, value: share)
              in topicBreakdown.entries)
            MergeSemantics(
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44),
                child: Row(
                  spacing: 14,
                  children: [
                    Expanded(
                      child: Text(
                        name,
                        style: Theme.of(context).textTheme.bodyLarge,
                      ),
                    ),
                    ExcludeSemantics(
                      child: SizedBox(
                        width: wide ? 260 : 96,
                        child: LinearProgressIndicator(
                          value: share.clamp(0.0, 1.0),
                          minHeight: 8,
                        ),
                      ),
                    ),
                    SizedBox(
                      width: MediaQuery.textScalerOf(context).scale(48),
                      child: Text(
                        formatPercentWhole(share * 100, l10n.localeName),
                        textAlign: TextAlign.end,
                        style: N77Type.style(size: 17, color: style.text),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// The result as one large figure, and one mark for each answer.
  Widget _score(BuildContext context, N77Style style, AppLocalizations l10n) {
    final wide = MediaQuery.sizeOf(context).width >= 560;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          l10n.practiceComplete,
          style: Theme.of(context).textTheme.headlineMedium,
        ),
        const SizedBox(height: 18),
        MergeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                formatPercentWhole(_accuracy, l10n.localeName),
                textScaler: MediaQuery.textScalerOf(
                  context,
                ).clamp(maxScaleFactor: 1.3),
                style: N77Type.style(
                  size: wide ? 112 : 84,
                  color: style.text,
                  height: 1,
                ),
              ),
              Text(
                l10n.accuracy,
                style: Theme.of(
                  context,
                ).textTheme.bodyLarge?.copyWith(color: style.textSoft),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        N77Tally(
          style: style,
          filled: correctAnswers,
          count: _accuracyDenominator,
        ),
      ],
    );
  }

  void _showReviewDialog(BuildContext context) {
    final answeredReviews = _answeredReviewQuestions;
    final l10n = AppLocalizations.of(context)!;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        semanticLabel: l10n.reviewMistakes,
        title: Text(l10n.reviewMistakes),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: answeredReviews.length,
            itemBuilder: (ctx, i) {
              final item = answeredReviews[i];
              final isMultiChoice =
                  item.question.type == QuestionType.multiChoice;
              final rawUserAnswer = item.userAnswer ?? '';
              final userAnswer = isMultiChoice
                  ? MultiAnswerCodec.display(rawUserAnswer)
                  : isBinaryAnswer(rawUserAnswer)
                  ? l10n.binaryAnswerPlaceholder
                  : rawUserAnswer;
              final correctAnswer = isMultiChoice
                  ? MultiAnswerCodec.display(item.correctAnswer ?? '')
                  : item.correctAnswer;
              return Card(
                margin: const EdgeInsets.only(bottom: 12),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      MergeSemantics(
                        child: Row(
                          children: [
                            Icon(
                              item.isCorrect
                                  ? Icons.check_circle
                                  : Icons.cancel,
                              color: item.isCorrect
                                  ? Theme.of(ctx).colorScheme.primary
                                  : Theme.of(ctx).colorScheme.error,
                              size: AppIconSize.inline,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                l10n.questionNumber(i + 1),
                                style: Theme.of(ctx).textTheme.titleSmall
                                    ?.copyWith(fontWeight: AppWeight.title),
                              ),
                            ),
                            // The verdict must not rely on colour alone
                            // (WCAG 1.4.1) and must reach screen readers
                            // (WCAG 4.1.2) - #3742.
                            Text(
                              item.isCorrect
                                  ? l10n.correctFeedback
                                  : l10n.incorrectFeedback,
                              style: Theme.of(ctx).textTheme.labelMedium
                                  ?.copyWith(
                                    color: item.isCorrect
                                        ? Theme.of(ctx).colorScheme.primary
                                        : Theme.of(ctx).colorScheme.error,
                                    fontWeight: AppWeight.title,
                                  ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        item.question.text,
                        style: Theme.of(ctx).textTheme.bodyMedium,
                      ),
                      const SizedBox(height: 8),
                      if (item.userAnswer != null &&
                          item.userAnswer!.isNotEmpty)
                        Text(
                          '${l10n.yourAnswer}: $userAnswer',
                          style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                            color: item.isCorrect
                                ? Theme.of(ctx).colorScheme.primary
                                : Theme.of(ctx).colorScheme.error,
                          ),
                        ),
                      if (!item.isCorrect && item.correctAnswer != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            '${l10n.correctAnswer}: $correctAnswer',
                            style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                              color: Theme.of(ctx).colorScheme.primary,
                              fontWeight: AppWeight.title,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(l10n.close),
          ),
        ],
      ),
    );
  }

  Widget _buildManualAiBreakdown(BuildContext context) {
    final answeredReviews = _answeredReviewQuestions;
    if (answeredReviews.isEmpty) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context)!;
    final manualQs = answeredReviews.where((r) => r.isManual).toList();
    final aiQs = answeredReviews.where((r) => !r.isManual).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          l10n.answerSourceBreakdown,
          style: Theme.of(
            context,
          ).textTheme.titleMedium?.copyWith(fontWeight: AppWeight.title),
        ),
        SizedBox(height: ResponsiveUtils.verticalSpacing(context)),
        if (manualQs.isNotEmpty) ...[
          _buildStatRow(
            context,
            l10n.manual,
            '${manualQs.where((r) => r.isCorrect).length}/${manualQs.length} (${formatPercentWhole(manualQs.where((r) => r.isCorrect).length / manualQs.length * 100, l10n.localeName)})',
          ),
        ],
        if (aiQs.isNotEmpty) ...[
          SizedBox(height: 4),
          _buildStatRow(
            context,
            l10n.aiGenerated,
            '${aiQs.where((r) => r.isCorrect).length}/${aiQs.length} (${formatPercentWhole(aiQs.where((r) => r.isCorrect).length / aiQs.length * 100, l10n.localeName)})',
          ),
        ],
      ],
    );
  }

  Future<void> _shareResults(BuildContext context) async {
    final l10n = AppLocalizations.of(context)!;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final accuracy = _accuracy;
    final buffer = StringBuffer();
    buffer.writeln(l10n.sessionResults);
    buffer.writeln('${l10n.totalQuestions}: $totalQuestions');
    buffer.writeln(
      '${l10n.correctAnswers}: ${l10n.correctOf(correctAnswers, totalQuestions)}',
    );
    buffer.writeln(
      '${l10n.accuracy}: ${formatPercentWhole(accuracy, l10n.localeName)}',
    );
    if (topicBreakdown.isNotEmpty) {
      buffer.writeln(l10n.topicBreakdown);
      for (final entry in topicBreakdown.entries) {
        buffer.writeln(
          '${entry.key}: ${formatPercentWhole(entry.value * 100, l10n.localeName)}',
        );
      }
    }
    final answeredReviews = _answeredReviewQuestions;
    if (answeredReviews.isNotEmpty) {
      final manualQs = answeredReviews.where((r) => r.isManual).toList();
      final aiQs = answeredReviews.where((r) => !r.isManual).toList();
      if (manualQs.isNotEmpty) {
        buffer.writeln(
          '${l10n.manual}: ${manualQs.where((r) => r.isCorrect).length}/${manualQs.length}',
        );
      }
      if (aiQs.isNotEmpty) {
        buffer.writeln(
          '${l10n.aiGenerated}: ${aiQs.where((r) => r.isCorrect).length}/${aiQs.length}',
        );
      }
    }
    final shareResult = await ShareHelper.shareWithOutcome(
      ShareParams(
        text: buffer.toString(),
        subject: l10n.sessionResults,
        sharePositionOrigin: defaultSharePositionOrigin(),
      ),
    );
    if (!context.mounted) return;
    if (shareResult.isFailure) {
      _logger.w('Failed to share practice results', shareResult.error);
      messenger?.showSnackBar(SnackBar(content: Text(l10n.shareFailed)));
      return;
    }
    final outcome = shareResult.data!;
    _logger.d('Share finished with status ${outcome.name}');
    final message = ShareHelper.outcomeMessage(l10n, outcome);
    if (message != null) {
      messenger?.showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Widget _buildStatRow(BuildContext context, String label, String value) {
    final textStyle = Theme.of(context).textTheme.bodyLarge;
    if (R99Style.maybeOf(context) case final archive?) {
      return R99LedgerRow(
        style: archive,
        title: label,
        dense: true,
        trailing: Text(
          value,
          style: R99Figure.valueStyle(
            context,
            archive,
          ).apply(fontSizeFactor: 0.62),
        ),
      );
    }
    if (N77Style.maybeOf(context) case final city?) {
      return N77Row(
        style: city,
        title: label,
        trailing: Text(value, style: N77Type.style(size: 19, color: city.text)),
      );
    }
    return Row(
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
    );
  }
}
