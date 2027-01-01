import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/utils/number_format_utils.dart';
import 'package:studyking/core/widgets/chart_legend.dart';
import 'package:studyking/features/dashboard/data/models/dashboard_models.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class DueReviewsCard extends StatelessWidget {
  final DueReviewsData data;

  const DueReviewsCard({super.key, required this.data});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);

    return Padding(
      padding: ResponsiveUtils.cardPadding(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            headingLevel: 2,
            child: Row(
              children: [
                Icon(Icons.autorenew, color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: RichText(
                    text: TextSpan(
                      style: AppTheme.kpiStyle(context),
                      children: [
                        TextSpan(
                          text: formatDecimal(
                            data.totalDue.toDouble(),
                            l10n.localeName,
                            minFractionDigits: 0,
                          ),
                        ),
                        WidgetSpan(
                          child: Text(
                            ' ${l10n.dueForReview}',
                            style: theme.textTheme.titleSmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (data.subjectBreakdown.isNotEmpty) ...[
            const SizedBox(height: 12),
            ...data.subjectBreakdown
                .where((s) => s.dueCount > 0)
                .take(5)
                .map(
                  (subject) => Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(
                      children: [
                        Expanded(
                          child: ChartLegendEntry.compact(
                            label: subject.subjectName,
                            color: theme.colorScheme.secondary,
                          ),
                        ),
                        Text(
                          l10n.dueQuestionsCount(subject.dueCount),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
          ],
        ],
      ),
    );
  }
}
