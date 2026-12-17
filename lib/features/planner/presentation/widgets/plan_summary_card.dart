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
