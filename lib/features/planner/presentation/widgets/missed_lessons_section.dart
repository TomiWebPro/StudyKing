import 'dart:async';

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/theme/app_icon_size.dart';
import 'package:studyking/core/widgets/dialog_utils.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:studyking/features/planner/providers/planner_providers.dart';
import '../../../../../l10n/generated/app_localizations.dart';

class MissedLessonsSection extends ConsumerWidget {
  const MissedLessonsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final state = ref.watch(plannerProvider);
    final missedLessons = state.missedLessons;

    if (state.missedLessonsFailed) {
      // #525: a failed read is not "all caught up" -- surface the error
      // and let the student retry.
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            Icon(Icons.error_outline,
                size: AppIconSize.inline,
                color: Theme.of(context).colorScheme.error),
            const SizedBox(width: 8),
            Expanded(
              child: Text(l10n.somethingWentWrong,
                  style: Theme.of(context).textTheme.bodyMedium),
            ),
            TextButton(
              onPressed: () {
                unawaited(ref.read(plannerProvider.notifier).loadMissedLessons());
              },
              child: Text(l10n.retry),
            ),
          ],
        ),
      );
    }

    if (missedLessons.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            Icon(Icons.check_circle, size: AppIconSize.inline, color: Theme.of(context).colorScheme.primary),
            const SizedBox(width: 8),
            Expanded(
              child: Text(l10n.allCaughtUp,
                  style: Theme.of(context).textTheme.bodyMedium),
            ),
          ],
        ),
      );
    }

    return FocusTraversalGroup(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.warning_amber_rounded,
                  size: AppIconSize.inline, color: Theme.of(context).colorScheme.error),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  l10n.missedLessonsCount(missedLessons.length),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ...missedLessons.take(3).map((lesson) {
            final date = DateFormat.MMMd(l10n.localeName).format(lesson.startTime);
            final time = DateFormat.jm(l10n.localeName).format(lesson.startTime);
            final title = lesson.tutorMetadata?.topicTitle ?? lesson.topicId ?? '';
            return Card(
              margin: const EdgeInsets.only(bottom: 4),
              child: ListTile(
                dense: true,
                leading: Icon(Icons.cancel_outlined,
                    size: AppIconSize.inline, color: Theme.of(context).colorScheme.error),
                title: Text(title,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      decoration: TextDecoration.lineThrough,
                    )),
                subtitle: Text(
                  // Reuse the shared lesson time pattern so the label and the
                  // date/time ordering stay localized.
                  l10n.lessonTimeStatus(
                    l10n.missedLessonLabel,
                    l10n.lessonDateTime(date, time),
                    '',
                  ),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                trailing: IconButton(
                  // #368: per-item dismiss; the dismiss-all button stays
                  // with #2134 / PR #3194.
                  icon: Icon(Icons.close, size: AppIconSize.inline),
                  tooltip: l10n.dismiss,
                  onPressed: () {
                    unawaited(ref
                        .read(plannerProvider.notifier)
                        .dismissMissed(lesson.id, l10n));
                  },
                ),
              ),
            );
          }),
          if (missedLessons.length > 3)
            TextButton(
              // Dismissing cancels every missed lesson and cannot be undone,
              // so ask first like the other destructive planner actions.
              onPressed: () async {
                final confirmed = await showConfirmationDialog(
                  context,
                  title: l10n.dismissAllMissed,
                  message: l10n.dismissAllMissedConfirm,
                  confirmLabel: l10n.confirm,
                  destructive: true,
                );
                if (confirmed && context.mounted) {
                  await ref
                      .read(plannerProvider.notifier)
                      .dismissAllMissed(l10n);
                }
              },
              child: Text(l10n.dismissAllMissed),
            ),
        ],
      ),
    );
  }
}
