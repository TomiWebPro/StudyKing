import 'package:flutter/material.dart';
import 'package:studyking/core/widgets/section_header.dart';
import 'package:studyking/core/widgets/status_badge.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/core/utils/number_format_utils.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import '../../../../../l10n/generated/app_localizations.dart';

class PlanSummaryCard extends StatelessWidget {
  final PlanSummary summary;
  final List<SyllabusGoal>? syllabusGoals;

  const PlanSummaryCard({super.key, required this.summary, this.syllabusGoals});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final hasMultipleSubjects =
        syllabusGoals != null && syllabusGoals!.length > 1;

    Widget buildSummaryChip(String value, String label) {
      return StatusBadge(label: '$value · $label');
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
            Wrap(
              spacing: 16,
              runSpacing: ResponsiveUtils.verticalSpacing(context),
              children: [
                buildSummaryChip(
                  l10n.questionsAbbreviation(summary.totalQuestions),
                  l10n.total,
                ),
                buildSummaryChip(
                  l10n.minutesCountMetric(summary.totalMinutes),
                  l10n.totalTime,
                ),
                buildSummaryChip(
                  '${formatDecimal(summary.newTopics.toDouble(), l10n.localeName)} ${l10n.newTopics}',
                  l10n.topics,
                ),
                buildSummaryChip(
                  '${formatDecimal(summary.reviewTopics.toDouble(), l10n.localeName)} ${l10n.reviewTopics}',
                  l10n.topics,
                ),
                buildSummaryChip(
                  formatPercent(
                    summary.estimatedCoverage * 100,
                    l10n.localeName,
                    minFractionDigits: 0,
                    maxFractionDigits: 0,
                  ),
                  l10n.coverage,
                ),
              ],
            ),
            if (summary.focusAreas.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                l10n.focusLabel(summary.focusAreas.join(', ')),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
