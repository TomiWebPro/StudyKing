import 'package:flutter/material.dart';
import 'package:studyking/core/constants/app_radius.dart';
import 'package:studyking/core/theme/app_icon_size.dart';
import 'package:studyking/core/widgets/section_header.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/utils/number_format_utils.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class PlanAdherenceCard extends StatelessWidget {
  final double averageAdherence;
  final double weeklyAdherence;
  final int daysSinceLastActivity;

  const PlanAdherenceCard({
    super.key,
    required this.averageAdherence,
    required this.weeklyAdherence,
    this.daysSinceLastActivity = 0,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
          SectionHeader(icon: Icons.event_note, title: l10n.planAdherence),
        if (daysSinceLastActivity >= 1) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.tertiaryContainer,
              borderRadius: BorderRadius.circular(AppRadius.sm),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.info_outline,
                  size: AppIconSize.small,
                  color: Theme.of(context).colorScheme.tertiary,
                ),
                const SizedBox(width: 6),
                Text(
                  l10n.welcomeBackDays(daysSinceLastActivity),
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.tertiary,
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _buildAdherenceMetric(
                context,
                l10n.overall,
                formatPercent(
                  averageAdherence * 100,
                  l10n.localeName,
                  minFractionDigits: 0,
                  maxFractionDigits: 0,
                ),
                averageAdherence,
              ),
            ),
            Expanded(
              child: _buildAdherenceMetric(
                context,
                l10n.thisWeek,
                formatPercent(
                  weeklyAdherence * 100,
                  l10n.localeName,
                  minFractionDigits: 0,
                  maxFractionDigits: 0,
                ),
                weeklyAdherence,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildAdherenceMetric(
    BuildContext context,
    String label,
    String value,
    double score,
  ) {
    final color = score >= 0.7
        ? Theme.of(context).colorScheme.primary
        : score >= 0.4
        ? Theme.of(context).colorScheme.tertiary
        : Theme.of(context).colorScheme.error;
    return Column(
      children: [
        Text(value, style: AppTheme.kpiStyle(context, color: color)),
        Text(label, style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }
}
