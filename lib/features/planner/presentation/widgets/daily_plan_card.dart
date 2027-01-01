import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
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

  /// Whether adherence marks this day completed. It is looked up from the
  /// planner's derived completed-day set - the day itself stores no
  /// completion state (#566).
  final bool isCompleted;
  final DateTime? asOf;
  final void Function(String topicId, String topicTitle, String subjectId)
  onStartTutoring;
  final void Function(String topicId, String topicTitle, String subjectId)?
  onScheduleLesson;
  final VoidCallback? onCatchUp;

  const DailyPlanCard({
    super.key,
    required this.day,
    this.isCompleted = false,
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
    return Card(
      margin: EdgeInsets.only(bottom: ResponsiveUtils.verticalSpacing(context)),
      child: Padding(
        padding: ResponsiveUtils.cardPadding(context),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            LayoutBuilder(
              builder: (context, constraints) {
                // One row while there is room; otherwise the title keeps the
                // full line and the badge and totals wrap under it (#4273).
                final inline =
                    constraints.maxWidth >=
                    MediaQuery.textScalerOf(context).scale(380);
                final title = Text(
                  _focusLabel(l10n),
                  style: theme.textTheme.titleSmall?.copyWith(
                    decoration: isCompleted ? TextDecoration.lineThrough : null,
                  ),
                );
                final meta = <Widget>[
                  if (isToday && !isCompleted)
                    StatusBadge(
                      label: l10n.today,
                      background: theme.colorScheme.primaryContainer,
                      foreground: theme.colorScheme.onPrimaryContainer,
                    ),
                  if (isPast && !isCompleted && !day.isRestDay)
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
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                ];
                Widget wrap() => Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: meta,
                );
                return Row(
                  children: [
                    RowLeading.avatar(
                      compact: true,
                      backgroundColor: isCompleted
                          ? theme.colorScheme.primary
                          : theme.colorScheme.primaryContainer,
                      child: isCompleted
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
                      child: inline
                          ? title
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                title,
                                const SizedBox(height: 4),
                                wrap(),
                              ],
                            ),
                    ),
                    if (inline) ...[const SizedBox(width: 8), wrap()],
                  ],
                );
              },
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
                    // A single topic with the day's own totals would only
                    // repeat the header (#4269).
                    subtitle:
                        day.priorityTopics.length == 1 &&
                            topic.estimatedQuestions == day.targetQuestions &&
                            topic.estimatedMinutes == day.targetMinutes
                        ? null
                        : Text(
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
                        : (isPast && !isCompleted && onCatchUp != null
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
    );
  }
}
