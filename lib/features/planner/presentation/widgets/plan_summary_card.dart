import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/widgets/section_header.dart';
import 'package:studyking/core/theme/app_typography.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/widgets/r99/r99_ledger.dart';
import 'package:studyking/core/utils/number_format_utils.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import '../../../../../l10n/generated/app_localizations.dart';

class PlanSummaryCard extends StatelessWidget {
  final PlanSummary summary;
  final List<SyllabusGoal>? syllabusGoals;

  /// Optional advisor output stored on the plan metadata under
  /// `advisor_analysis` (workload estimate, suggested pathway, ...). When
  /// present it is shown below the summary chips so the advice the planner
  /// produced is actually visible instead of being written and forgotten.
  final Map<String, dynamic>? advisorAnalysis;

  const PlanSummaryCard({
    super.key,
    required this.summary,
    this.syllabusGoals,
    this.advisorAnalysis,
  });

  String? _advisorText(String key) {
    final value = advisorAnalysis?[key];
    if (value is! String) return null;
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  /// Extracts the advisor output persisted under `advisor_analysis` on the
  /// plan metadata, or null when the plan has none.
  static Map<String, dynamic>? analysisFromPlan(PersonalLearningPlan? plan) {
    final raw = plan?.metadata?['advisor_analysis'];
    if (raw is! Map) return null;
    return Map<String, dynamic>.from(raw);
  }

  Widget _advisorLine({
    required IconData icon,
    required String label,
    required String text,
  }) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: '$label: ',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  TextSpan(text: text),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final hasMultipleSubjects =
        syllabusGoals != null && syllabusGoals!.length > 1;
    final workloadEstimate = _advisorText('workloadEstimate');
    final pathwaySuggestion = _advisorText('pathwaySuggestion');
    final hasAdvisorOutput =
        workloadEstimate != null || pathwaySuggestion != null;

    final theme = Theme.of(context);
    // The figure leads and its name stays quiet, so the numbers can be
    // scanned (#4262).
    final figure = switch (R99Style.maybeOf(context)) {
      final archive? => R99Figure.valueStyle(
        context,
        archive,
      ).apply(fontSizeFactor: 0.76),
      null => theme.textTheme.titleLarge?.copyWith(
        fontWeight: AppWeight.title,
      ),
    };
    Widget metric(String value, String label) {
      return MergeSemantics(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(value, style: figure),
            Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      );
    }

    return Card(
      child: Padding(
        padding: ResponsiveUtils.cardPadding(context),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SectionHeader(icon: Icons.summarize, title: l10n.planSummary),
            if (hasMultipleSubjects)
              Text(
                l10n.subjectsCount(syllabusGoals!.length),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            const Divider(),
            // Equal columns, so the figures of one row stand under those of
            // the row above.
            LayoutBuilder(
              builder: (context, constraints) => ResponsiveUtils.cardRows(
                [
                metric(
                  formatDecimal(
                    summary.totalQuestions.toDouble(),
                    l10n.localeName,
                  ),
                  l10n.totalQuestions,
                ),
                metric(
                  l10n.minutesCountMetric(summary.totalMinutes),
                  l10n.totalTime,
                ),
                metric(
                  formatDecimal(summary.newTopics.toDouble(), l10n.localeName),
                  l10n.summaryNewTopics,
                ),
                metric(
                  formatDecimal(
                    summary.reviewTopics.toDouble(),
                    l10n.localeName,
                  ),
                  l10n.summaryReviewTopics,
                ),
                metric(
                  formatPercent(
                    summary.estimatedCoverage * 100,
                    l10n.localeName,
                    minFractionDigits: 0,
                    maxFractionDigits: 0,
                  ),
                  l10n.coverage,
                ),
                ],
                columns:
                    (constraints.maxWidth /
                            MediaQuery.textScalerOf(context).scale(110))
                        .floor()
                        .clamp(1, 5),
                gap: 16,
                keepColumnWidth: true,
              ),
            ),
            if (summary.focusAreas.isNotEmpty) ...[
              const SizedBox(height: 16),
              Text(
                l10n.focusLabel(summary.focusAreas.join(', ')),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
            if (hasAdvisorOutput) ...[
              const Divider(),
              if (workloadEstimate != null)
                _advisorLine(
                  icon: Icons.fitness_center,
                  label: l10n.advisorWorkloadEstimate,
                  text: workloadEstimate,
                ),
              if (pathwaySuggestion != null)
                _advisorLine(
                  icon: Icons.route,
                  label: l10n.advisorPathwaySuggestion,
                  text: pathwaySuggestion,
                ),
            ],
          ],
        ),
      ),
    );
  }
}
