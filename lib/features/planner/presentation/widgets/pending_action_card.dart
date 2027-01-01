import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:intl/intl.dart';
import 'package:studyking/core/theme/app_typography.dart';
import 'package:studyking/core/theme/app_icon_size.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/core/utils/date_utils.dart';
import 'package:studyking/core/utils/plan_text.dart';
import 'package:studyking/features/planner/data/models/pending_action_model.dart';
import '../../../../../l10n/generated/app_localizations.dart';

class PendingActionCard extends StatelessWidget {
  final PendingActionModel action;

  /// Null for an action that already ran without its result being confirmed
  /// (#4096): the student checks and dismisses it, but cannot run it again.
  final VoidCallback? onAccept;
  final VoidCallback onDismiss;
  /// True while this action's accept call is in flight; both buttons
  /// are disabled (null onPressed) so a double tap cannot execute the
  /// same action twice.
  final bool isAccepting;

  const PendingActionCard({
    super.key,
    required this.action,
    required this.onAccept,
    required this.onDismiss,
    this.isAccepting = false,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: ResponsiveUtils.cardPadding(context),
        child: Row(
          children: [
            Icon(
              _actionIcon,
              color: theme.colorScheme.primary,
              size: AppIconSize.action,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _actionTitle(l10n),
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: AppWeight.title,
                    ),
                  ),
                  if (action.actionType == 'createPlan') ...[
                    const SizedBox(height: 2),
                    Text(
                      _createPlanDetail(l10n),
                      style: theme.textTheme.bodySmall,
                    ),
                  ] else if (action.actionType == 'reschedule') ...[
                    if (action.topicTitle.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(action.topicTitle, style: theme.textTheme.bodySmall),
                    ],
                    const SizedBox(height: 2),
                    Text(
                      _timingDetail(l10n),
                      style: theme.textTheme.bodySmall,
                    ),
                  ] else if (action.actionType == 'toolChange') ...[
                    for (final line in _toolChangeDetails(l10n)) ...[
                      const SizedBox(height: 2),
                      Text(line, style: theme.textTheme.bodySmall),
                    ],
                  ] else ...[
                    if (action.topicTitle.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        action.topicTitle,
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                    // Accept books exactly this time, so it must be visible.
                    if (_timingDetail(l10n).isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        _timingDetail(l10n),
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ],
                  if (onAccept == null) ...[
                    const SizedBox(height: 4),
                    Text(
                      l10n.pendingActionReviewHint,
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            if (onAccept != null)
              Semantics(
                button: true,
                label: l10n.accept,
                child: IconButton(
                  icon: isAccepting
                      ? SizedBox(
                          width: AppIconSize.action,
                          height: AppIconSize.action,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: theme.colorScheme.primary,
                          ),
                        )
                      : Icon(Icons.check_circle,
                          color: theme.colorScheme.primary),
                  tooltip: l10n.accept,
                  onPressed: isAccepting ? null : onAccept,
                ),
              ),
            Semantics(
              button: true,
              label: l10n.dismiss,
              child: IconButton(
                icon: Icon(Icons.cancel_outlined,
                    color: theme.colorScheme.error),
                tooltip: l10n.dismiss,
                onPressed: isAccepting ? null : onDismiss,
              ),
            ),
          ],
        ),
      ),
    );
  }

  IconData get _actionIcon {
    switch (action.actionType) {
      case 'schedule':
        return Icons.event;
      case 'reschedule':
        return Icons.event_busy;
      case 'planAdjustment':
        return Icons.tune;
      case 'createPlan':
        return Icons.playlist_add;
      case 'toolChange':
        return switch (action.payload['tool']) {
          'cancel_lesson' => Icons.event_busy,
          'schedule_rest_day' => Icons.weekend,
          'wellbeing_adjust_schedule' => Icons.alarm,
          'add_subject_to_plan' => Icons.playlist_add,
          'update_roadmap' => Icons.flag,
          _ => Icons.tune,
        };
      default:
        return Icons.notifications;
    }
  }

  String _actionTitle(AppLocalizations l10n) {
    switch (action.actionType) {
      case 'schedule':
        return l10n.scheduleALesson;
      case 'reschedule':
        return l10n.rescheduleLesson;
      case 'planAdjustment':
        return l10n.planAdjustmentTitle;
      case 'createPlan':
        return l10n.createPlanActionTitle;
      case 'toolChange':
        return switch (action.payload['tool']) {
          'modify_plan' => l10n.changePlanActionTitle,
          'add_subject_to_plan' => l10n.addSubjectActionTitle,
          'schedule_rest_day' => l10n.calendarRestDay,
          'wellbeing_adjust_schedule' => l10n.wellbeingReminderNotificationTitle,
          'switch_provider' => l10n.switchProviderActionTitle,
          'switch_syllabus_focus' => l10n.switchFocusActionTitle,
          'update_roadmap' => l10n.changeRoadmapActionTitle,
          'cancel_lesson' => l10n.cancelLessonActionTitle,
          _ => l10n.actionNeeded,
        };
      default:
        return l10n.actionNeeded;
    }
  }

  /// What accepting a tool change does, read from the very arguments that will
  /// be applied (#166). Falls back to the title when they are malformed.
  List<String> _toolChangeDetails(AppLocalizations l10n) {
    final args = action.payload['args'];
    if (args is! Map) return [action.topicTitle];
    String text(String key) => args[key]?.toString() ?? '';
    int number(String key) => (args[key] as num?)?.toInt() ?? 0;
    final date = DateTime.tryParse(text('date'));
    final details = switch (action.payload['tool']) {
      'modify_plan' => [
          if (args.containsKey('newTargetMinutesPerDay'))
            l10n.changePlanPaceDetail(number('newTargetMinutesPerDay')),
          if (args.containsKey('newDailyMinutes'))
            l10n.changePlanPaceDetail(number('newDailyMinutes')),
          if (args.containsKey('newDailyQuestions'))
            l10n.changePlanQuestionsDetail(number('newDailyQuestions')),
          if (args.containsKey('extendDays'))
            l10n.changePlanExtendDetail(number('extendDays')),
          if (args.containsKey('missedMinutes'))
            l10n.changePlanCatchUpDetail(
              number('missedMinutes'),
              text('redistributionStrategy') == 'all_remaining'
                  ? 'all'
                  : 'next',
            ),
          if (args.containsKey('targetHoursPerDay'))
            l10n.changePlanSubjectHoursDetail(
              text('subjectTitle'),
              number('targetHoursPerDay'),
            ),
        ],
      'add_subject_to_plan' => [
          l10n.addSubjectActionDetail(
            text('subjectTitle'),
            number('targetDays'),
            number('targetHoursPerDay'),
          ),
        ],
      'schedule_rest_day' => [
          if (date != null) DateFormat.yMMMEd(l10n.localeName).format(date),
          if (args['lessons'] case final List lessons when lessons.isNotEmpty)
            l10n.restDayCancelsLessonsDetail(lessons.length),
        ],
      'wellbeing_adjust_schedule' => [
          args['enabled'] == false
              ? l10n.reminderOffActionDetail(text('reminderType'))
              : l10n.reminderActionDetail(text('reminderType'), text('time')),
        ],
      'switch_provider' => ['${text('provider')} · ${text('model')}'],
      'switch_syllabus_focus' => [
          if (args['action'] == 'clear')
            l10n.clearFocusActionDetail
          else
            [
              action.topicTitle,
              if (args.containsKey('days')) l10n.daysCount(number('days')),
            ].join(' · '),
        ],
      'update_roadmap' => [
          if (args.containsKey('goal'))
            '${text('goal')} · ${l10n.daysCount(number('days'))}'
          else
            action.topicTitle,
          if (args.containsKey('milestoneId'))
            args['milestoneCompleted'] == true
                ? l10n.milestoneDoneActionDetail(_milestoneTitle(args, l10n))
                : l10n.milestoneReopenActionDetail(_milestoneTitle(args, l10n)),
        ],
      'cancel_lesson' => [text('topicTitle'), _timing(args, l10n)],
      _ => [action.topicTitle],
    };
    return details.where((line) => line.isNotEmpty).toList();
  }

  /// Generated milestone titles are stored as text keys.
  String _milestoneTitle(Map<dynamic, dynamic> args, AppLocalizations l10n) =>
      PlanText.resolve(args['milestoneTitle']?.toString() ?? '', l10n);

  /// Course and duration of a mentor-proposed plan, read from the persisted
  /// proposal payload. Falls back to the stored topic title when the payload
  /// is malformed so the card still says what the action is about.
  String _createPlanDetail(AppLocalizations l10n) {
    final args = action.payload['args'];
    if (args is Map) {
      final course = args['course']?.toString() ?? '';
      final days = (args['daysValue'] as num?)?.toInt() ?? 0;
      if (course.isNotEmpty && days > 0) {
        return l10n.createPlanActionDetail(course, days);
      }
    }
    return action.topicTitle;
  }

  /// Proposed date/time and duration of a booking or reschedule (#363): the
  /// student must see what they are confirming, not just "Reschedule lesson".
  String _timingDetail(AppLocalizations l10n) => _timing(action.payload, l10n);

  String _timing(Map<dynamic, dynamic> source, AppLocalizations l10n) {
    final timeStr = source['scheduledTime'] as String?;
    final time = timeStr == null ? null : DateTime.tryParse(timeStr);
    final duration = (source['durationMinutes'] as num?)?.toInt();
    final when = time == null ? '' : localizedDateTime(time, l10n.localeName);
    if (duration == null) return when;
    final durationLabel = l10n.minutesValue(duration);
    return when.isEmpty ? durationLabel : '$when · $durationLabel';
  }
}
