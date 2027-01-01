import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/constants/app_radius.dart';
import 'package:studyking/core/theme/app_typography.dart';
import 'package:studyking/core/theme/app_icon_size.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/utils/number_format_utils.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import '../../data/models/lesson_plan_model.dart';

class LessonProgressBar extends StatelessWidget {
  final int elapsedMinutes;
  final int plannedDurationMinutes;
  final int exerciseCount;
  final int correctCount;
  final String topicTitle;
  final bool showTopic;
  final LessonPlan? lessonPlan;

  const LessonProgressBar({
    super.key,
    required this.elapsedMinutes,
    required this.plannedDurationMinutes,
    required this.exerciseCount,
    required this.correctCount,
    required this.topicTitle,
    this.showTopic = true,
    this.lessonPlan,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    // A non-positive planned duration (zero/negative minutes from an
    // unvalidated route arg or a bad persisted plan, #2047) must render an
    // empty bar, not NaN/1.0 or an inverted clamp range that throws (#2563).
    final hasPlannedDuration = plannedDurationMinutes > 0;
    final progress = hasPlannedDuration
        ? (elapsedMinutes / plannedDurationMinutes).clamp(0.0, 1.0)
        : 0.0;
    final remaining = hasPlannedDuration
        ? (plannedDurationMinutes - elapsedMinutes).clamp(
            0,
            plannedDurationMinutes,
          )
        : 0;
    final isOvertime =
        hasPlannedDuration && elapsedMinutes > plannedDurationMinutes;

    return Container(
      padding: ResponsiveUtils.screenPadding(context),
      decoration: BoxDecoration(
        color: AppTheme.nestedSurface(Theme.of(context).colorScheme),
        border: Border(
          bottom: BorderSide(color: Theme.of(context).dividerColor),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              if (!showTopic)
                const Spacer()
              else
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      topicTitle,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: AppWeight.title,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              Flexible(
                child: Text(
                  isOvertime
                      ? l10n.overtimeLabel(
                          elapsedMinutes - plannedDurationMinutes,
                        )
                      : l10n.remainingMinLabel(remaining),
                  textAlign: TextAlign.end,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: isOvertime
                        ? Theme.of(context).colorScheme.error
                        : remaining <= 5
                        ? Theme.of(context).colorScheme.error
                        : Theme.of(context).colorScheme.onSurfaceVariant,
                    fontWeight: AppWeight.title,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Semantics(
            excludeSemantics: true,
            label: l10n.lessonProgress,
            value: formatPercent(
              progress * 100,
              l10n.localeName,
              minFractionDigits: 0,
              maxFractionDigits: 0,
            ),
            child: ClipRRect(
              borderRadius: AppRadius.circularXs,
              child: LinearProgressIndicator(
                value: progress,
                minHeight: AppTheme.regularProgressHeight,
                borderRadius: AppTheme.progressRadius,
                backgroundColor: Theme.of(
                  context,
                ).colorScheme.surfaceContainerHighest,
                valueColor: AlwaysStoppedAnimation<Color>(
                  isOvertime
                      ? Theme.of(context).colorScheme.error
                      : remaining <= 5
                      ? Theme.of(context).colorScheme.tertiary
                      : Theme.of(context).colorScheme.primary,
                ),
              ),
            ),
          ),
          if (lessonPlan != null && lessonPlan!.sections.isNotEmpty) ...[
            const SizedBox(height: 8),
            _buildSectionTimeline(context),
          ],
          const SizedBox(height: 8),
          Wrap(
            spacing: 12,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _statChip(
                context,
                Icons.quiz_outlined,
                l10n.questionsCountLabel(exerciseCount),
              ),

              _statChip(
                context,
                Icons.check_circle,
                l10n.correctCountLabel(correctCount),
                color: correctCount > 0
                    ? Theme.of(context).colorScheme.primary
                    : null,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSectionTimeline(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final plan = lessonPlan!;
    int cumulative = 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ...plan.sections.map((section) {
          final sectionStart = cumulative;
          cumulative += section.durationMinutes;
          final sectionEnd = cumulative;
          final isCurrentSection =
              elapsedMinutes >= sectionStart && elapsedMinutes < sectionEnd;
          final isCompleted = elapsedMinutes >= sectionEnd;

          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(
              children: [
                Icon(
                  isCompleted
                      ? Icons.check_circle
                      : isCurrentSection
                      ? Icons.play_circle_filled
                      : Icons.circle_outlined,
                  size: AppIconSize.small,
                  semanticLabel: isCompleted
                      ? l10n.completed
                      : isCurrentSection
                          ? l10n.inProgress
                          : l10n.notStarted,
                  color: isCompleted
                      ? Theme.of(context).colorScheme.primary
                      : isCurrentSection
                      ? Theme.of(context).colorScheme.tertiary
                      : Theme.of(context).colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    section.title,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      fontWeight: isCurrentSection ? AppWeight.title : null,
                      color: isCompleted
                          ? Theme.of(context).colorScheme.onSurfaceVariant
                          : isCurrentSection
                          ? Theme.of(context).colorScheme.onSurface
                          : Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                Text(
                  l10n.durationMinutes(section.durationMinutes),
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          );
        }),
      ],
    );
  }

  Widget _statChip(
    BuildContext context,
    IconData icon,
    String label, {
    Color? color,
  }) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          icon,
          size: AppIconSize.small,
          color: color ?? Theme.of(context).colorScheme.onSurfaceVariant,
        ),
        const SizedBox(width: 4),
        Text(
          label,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
            color: color ?? Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}
