import 'package:flutter/material.dart';
import 'package:studyking/core/theme/app_icon_size.dart';
import 'package:studyking/core/widgets/row_leading.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/core/utils/plan_text.dart';
import 'package:studyking/core/widgets/status_badge.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import '../../../../../l10n/generated/app_localizations.dart';

class DailyPlanCard extends StatelessWidget {
  final DailyPlan day;
  final DateTime? asOf;
  final void Function(String topicId, String topicTitle, String subjectId)
  onStartTutoring;
  final void Function(String topicId, String topicTitle, String subjectId)?
  onScheduleLesson;
  final VoidCallback? onCatchUp;

  const DailyPlanCard({
    super.key,
    required this.day,
    this.asOf,
    required this.onStartTutoring,
    this.onScheduleLesson,
    this.onCatchUp,
  });

  /// Resolves a persisted focus descriptor with the current locale. Legacy
  /// rows keep their stored string; days without a focus fall back to the
  /// generic study-day label (#3930).
  String _focusLabel(AppLocalizations l10n) {
    final focus = PlanText.resolve(day.focus, l10n);
    return focus.isEmpty ? l10n.studyDay : focus;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final today = DateUtils.dateOnly(asOf ?? SystemClock().now());
    final isPast = day.date.isBefore(today);
    final isToday = DateUtils.isSameDay(day.date, today);
    final opacity = isPast && day.isCompleted ? 0.6 : 1.0;

    return Opacity(
      opacity: opacity,
      child: Card(
        margin: EdgeInsets.only(
          bottom: ResponsiveUtils.verticalSpacing(context),
        ),
        child: Padding(
          padding: ResponsiveUtils.cardPadding(context),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  RowLeading.avatar(
                    compact: true,
                    backgroundColor: day.isCompleted
                        ? theme.colorScheme.primary
                        : theme.colorScheme.primaryContainer,
                    child: day.isCompleted
                        ? Icon(
                            Icons.check,
                            size: AppIconSize.small,
                            color: theme.colorScheme.onPrimary,
                          )
                        : Text(
                            '${day.dayNumber}',
                            style: theme.textTheme.bodySmall,
                          ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _focusLabel(l10n),
                      style: theme.textTheme.titleSmall?.copyWith(
                        decoration: day.isCompleted
                            ? TextDecoration.lineThrough
                            : null,
                      ),
                    ),
                  ),
                  if (isToday && !day.isCompleted)
                    StatusBadge(
                      label: l10n.today,
                      background: theme.colorScheme.primaryContainer,
                      foreground: theme.colorScheme.onPrimaryContainer,
                    ),
                  if (isPast && !day.isCompleted && !day.isRestDay)
                    StatusBadge(
                      label: l10n.missedLessonLabel,
                      background: theme.colorScheme.errorContainer,
                      foreground: theme.colorScheme.onErrorContainer,
                    ),
                  if (day.isRestDay) StatusBadge(label: l10n.rest),
                  if (!day.isRestDay)
                    Text(
                      l10n.questionsAndMinutes(
                        day.targetQuestions,
                        day.targetMinutes,
                      ),
                      style: theme.textTheme.bodySmall,
                    ),
                ],
              ),
              if (!day.isRestDay && day.priorityTopics.isNotEmpty) ...[
                const SizedBox(height: 8),
                ...day.priorityTopics.map(
                  (topic) => ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 48),
                    child: ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        Icons.school,
                        size: AppIconSize.action,
                        color: theme.colorScheme.primary,
                      ),
                      title: Text(
                        topic.topicTitle,
                        style: theme.textTheme.bodyMedium,
                      ),
                      subtitle: Text(
                        l10n.topicQuestionsAndMinutes(
                          topic.estimatedQuestions,
                          topic.estimatedMinutes,
                        ),
                        style: theme.textTheme.bodySmall,
                      ),
                      trailing: topic.topicId.isNotEmpty && !isPast
                          ? onScheduleLesson == null
                                ? IconButton(
                                    icon: const Icon(Icons.smart_toy_outlined),
                                    tooltip: l10n.startTutoring,
                                    onPressed: () => onStartTutoring(
                                      topic.topicId,
                                      topic.topicTitle,
                                      topic.subjectId,
                                    ),
                                  )
                                : PopupMenuButton<bool>(
                                    tooltip: l10n.moreOptions,
                                    onSelected: (schedule) =>
                                        (schedule
                                        ? onScheduleLesson!
                                        : onStartTutoring)(
                                          topic.topicId,
                                          topic.topicTitle,
                                          topic.subjectId,
                                        ),
                                    itemBuilder: (context) => [
                                      PopupMenuItem(
                                        value: false,
                                        child: ListTile(
                                          leading: const Icon(
                                            Icons.smart_toy_outlined,
                                          ),
                                          title: Text(l10n.startTutoring),
                                        ),
                                      ),
                                      PopupMenuItem(
                                        value: true,
                                        child: ListTile(
                                          leading: const Icon(Icons.event),
                                          title: Text(l10n.scheduleLesson),
                                        ),
                                      ),
                                    ],
                                  )
                          : (isPast && !day.isCompleted && onCatchUp != null
                                ? TextButton.icon(
                                    onPressed: onCatchUp,
                                    icon: const Icon(
                                      Icons.refresh,
                                      size: AppIconSize.small,
                                    ),
                                    label: Text(l10n.catchUp),
                                  )
                                : null),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
