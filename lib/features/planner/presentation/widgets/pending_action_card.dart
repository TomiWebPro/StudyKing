import 'package:flutter/material.dart';
import 'package:studyking/core/theme/app_typography.dart';
import 'package:studyking/core/theme/app_icon_size.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/core/utils/date_utils.dart';
import 'package:studyking/features/planner/data/models/pending_action_model.dart';
import '../../../../../l10n/generated/app_localizations.dart';

class PendingActionCard extends StatelessWidget {
  final PendingActionModel action;
  final VoidCallback onAccept;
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
                ],
              ),
            ),
            const SizedBox(width: 8),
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
      default:
        return l10n.actionNeeded;
    }
  }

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
  String _timingDetail(AppLocalizations l10n) {
    final timeStr = action.payload['scheduledTime'] as String?;
    final time = timeStr == null ? null : DateTime.tryParse(timeStr);
    final duration = (action.payload['durationMinutes'] as num?)?.toInt();
    final when = time == null ? '' : localizedDateTime(time, l10n.localeName);
    if (duration == null) return when;
    final durationLabel = l10n.minutesValue(duration);
    return when.isEmpty ? durationLabel : '$when · $durationLabel';
  }
}
