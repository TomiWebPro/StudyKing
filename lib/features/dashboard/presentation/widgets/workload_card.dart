import 'package:flutter/material.dart';
import 'package:studyking/core/theme/app_icon_size.dart';
import 'package:studyking/core/widgets/section_header.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/routes/app_router.dart';
import 'package:studyking/core/services/remaining_workload_estimator.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class WorkloadCard extends StatelessWidget {
  final SubjectWorkload? workload;
  final String Function(String) resolveTopicName;

  const WorkloadCard({
    super.key,
    required this.workload,
    required this.resolveTopicName,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;

    if (workload == null || workload!.totalQuestions == 0) {
      return Padding(
        padding: ResponsiveUtils.cardPadding(context),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              l10n.noTopicsYetAddSome,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 12),
            TextButton.icon(
              onPressed: () => Navigator.pushNamed(context, AppRoutes.upload),
              icon: const Icon(Icons.upload_file),
              label: Text(l10n.uploadMaterials),
            ),
          ],
        ),
      );
    }

    final totalLessons = workload!.estimatedLessonsRemaining;
    final hasRange =
        workload!.estimatedLessonsMax > workload!.estimatedLessonsMin;
    // Round up (#2056): the estimator returns fractional lessons (e.g.
    // 0.625) and truncating showed "0 lessons" while topics still needed
    // attention. A non-zero estimate must never display as zero.
    final singleLessons = workload!.estimatedLessonsMax > 0
        ? workload!.estimatedLessonsMax
        : totalLessons.ceil();
    final topicsNeedingAttention = workload!.topicWorkloads
        .where((t) => t.estimatedLessonsRemaining > 0)
        .toList();

    return Padding(
      padding: ResponsiveUtils.cardPadding(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeader(icon: Icons.trending_up, title: l10n.remainingWorkload),
          const Divider(),
          Row(
            children: [
              RichText(
                text: TextSpan(
                  style: AppTheme.kpiStyle(context),
                  children: [
                    TextSpan(
                      text: hasRange
                          ? l10n.lessonsRange(workload!.estimatedLessonsMin,
                              workload!.estimatedLessonsMax)
                          : l10n.lessonsCount(singleLessons),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            l10n.topicsNeedAttention(topicsNeedingAttention.length),
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          if (workload!.paceIsAssumed) ...[
            const SizedBox(height: 4),
            Text(
              l10n.lessonPaceAssumed,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
          if (topicsNeedingAttention.isNotEmpty) ...[
            const SizedBox(height: 12),
            ...topicsNeedingAttention
                .take(5)
                .map(
                  (topic) => Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(
                      children: [
                        Icon(
                          Icons.error_outline,
                          size: AppIconSize.small,
                          color: Theme.of(context).colorScheme.error,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            resolveTopicName(topic.topicId),
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ),
                        Text(
                          _masteryLabel(topic.masteryLevel, l10n),
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                color: Theme.of(
                                  context,
                                ).colorScheme.onSurfaceVariant,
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

  String _masteryLabel(double masteryLevel, AppLocalizations l10n) {
    if (masteryLevel >= 0.9) return l10n.masteryLevelExpert;
    if (masteryLevel >= 0.7) return l10n.masteryLevelProficient;
    if (masteryLevel >= 0.5) return l10n.masteryLevelDeveloping;
    if (masteryLevel >= 0.3) return l10n.masteryLevelBrowsing;
    return l10n.masteryLevelNovice;
  }
}
