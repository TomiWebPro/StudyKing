import 'package:flutter/material.dart';
import 'package:studyking/core/theme/app_typography.dart';
import 'package:studyking/core/theme/app_icon_size.dart';
import 'package:studyking/core/theme/r99_shapes.dart';
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/utils/number_format_utils.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/core/widgets/r99/r99_ledger.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class PracticeSessionStatsBar extends StatelessWidget {
  final String? elapsedTime;
  final int correctAnswers;
  final int answeredCount;

  const PracticeSessionStatsBar({
    super.key,
    required this.elapsedTime,
    required this.correctAnswers,
    required this.answeredCount,
  });

  Color _getColorForScore(BuildContext context, double score) {
    final cs = Theme.of(context).colorScheme;
    if (score >= 0.8) return cs.primary;
    if (score >= 0.5) return cs.tertiary;
    return cs.error;
  }

  Widget _buildMiniStat(BuildContext context, String label, String value, IconData icon, [Color? color]) {
    return Column(
      children: [
        Icon(icon, size: AppIconSize.small, color: color ?? Theme.of(context).colorScheme.primary),
        const SizedBox(height: 4),
        Text(
          value,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
            fontWeight: AppWeight.emphasis,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final score = answeredCount > 0 ? correctAnswers / answeredCount : 0.0;
    final scoreValue = formatPercentWhole(score * 100, l10n.localeName);
    if (R99Style.maybeOf(context) case final archive?) {
      final correct = formatDecimal(
        correctAnswers.toDouble(),
        l10n.localeName,
      );
      return Container(
        padding: ResponsiveUtils.cardPadding(context),
        decoration: ShapeDecoration(shape: R99RuleBorder(color: archive.line)),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 16,
          children: [
            for (final (label, value) in [
              (l10n.time, elapsedTime ?? '0:00'),
              (l10n.score, scoreValue),
              (l10n.correct, correct),
            ])
              Expanded(
                child: Semantics(
                  label: '$label: $value',
                  excludeSemantics: true,
                  child: R99Figure(
                    style: archive,
                    value: value,
                    label: label,
                    scale: 0.8,
                    ruled: false,
                  ),
                ),
              ),
          ],
        ),
      );
    }
    return Container(
      padding: ResponsiveUtils.cardPadding(context),
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          Semantics(
            label: '${l10n.time}: $elapsedTime',
            child: _buildMiniStat(context, l10n.time, elapsedTime ?? '0:00', Icons.access_time, Theme.of(context).colorScheme.primary),
          ),
          Semantics(
            label: '${l10n.score}: $scoreValue',
            child: _buildMiniStat(context, l10n.score, scoreValue, Icons.star, _getColorForScore(context, score)),
          ),
          Semantics(
            label: '${l10n.correct}: ${formatDecimal(correctAnswers.toDouble(), l10n.localeName)}',
            child: _buildMiniStat(context, l10n.correct, formatDecimal(correctAnswers.toDouble(), l10n.localeName), Icons.check_circle, Theme.of(context).colorScheme.primary),
          ),
        ],
      ),
    );
  }
}
