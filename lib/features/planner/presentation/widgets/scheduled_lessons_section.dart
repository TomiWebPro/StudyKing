import 'dart:async';

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/theme/app_icon_size.dart';
import 'package:studyking/core/widgets/section_header.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:studyking/core/routes/app_router.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/features/planner/providers/planner_providers.dart';
import '../../../../../l10n/generated/app_localizations.dart';
import 'lesson_booking_sheet.dart';

class ScheduledLessonsSection extends ConsumerWidget {
  const ScheduledLessonsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final state = ref.watch(plannerProvider);
    final lessons = state.scheduledLessons;

    if (lessons.isEmpty) return const SizedBox.shrink();

    return FocusTraversalGroup(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeader(icon: Icons.schedule, title: l10n.scheduledLessons),
          ...lessons
              .take(3)
              .map((lesson) => _buildLessonTile(context, ref, lesson, l10n)),
          if (lessons.length > 3)
            TextButton(
              // The count covers every remaining scheduled lesson, so the
              // destination must list them all: a topic-filtered lesson list
              // made lessons of other topics unreachable (#1593).
              onPressed: () => _showAllLessons(context, ref, lessons, l10n),
              child: Text(l10n.moreLessonsCount(lessons.length - 3)),
            ),
        ],
      ),
    );
  }

  void _showAllLessons(
    BuildContext context,
    WidgetRef ref,
    List<Session> lessons,
    AppLocalizations l10n,
  ) {
    unawaited(showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.8,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: SectionHeader(
                  icon: Icons.schedule,
                  title: l10n.scheduledLessons,
                ),
              ),
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  itemCount: lessons.length,
                  itemBuilder: (tileContext, index) =>
                      _buildLessonTile(tileContext, ref, lessons[index], l10n),
                ),
              ),
            ],
          ),
        ),
      ),
    ));
  }

  Widget _buildLessonTile(
    BuildContext context,
    WidgetRef ref,
    Session lesson,
    AppLocalizations l10n,
  ) {
    final date = DateFormat.MMMd(l10n.localeName).format(lesson.startTime);
    final time = DateFormat.jm(l10n.localeName).format(lesson.startTime);
    final title = lesson.tutorMetadata?.topicTitle ?? lesson.topicId ?? '';
    // Cancelled is distinct from completed (#master): never render as done.
    final isCompleted =
        lesson.status == SessionStatus.completed ||
        (lesson.completed && lesson.status != SessionStatus.cancelled);
    return Card(
      margin: const EdgeInsets.only(bottom: 4),
      child: ListTile(
        dense: true,
        leading: Icon(
          isCompleted ? Icons.check_circle : Icons.menu_book,
          size: AppIconSize.action,
          color: isCompleted ? Theme.of(context).colorScheme.primary : null,
        ),
        title: Text(
          title,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
            decoration: isCompleted ? TextDecoration.lineThrough : null,
          ),
        ),
        subtitle: Text(
          // The title already names the lesson; no internal id (#242).
          '${l10n.lessonDateTime(date, time)}'
          '${isCompleted ? ', ${l10n.completed}' : ''}',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        trailing: isCompleted
            ? null
            : PopupMenuButton<String>(
                tooltip: l10n.moreOptions,
                itemBuilder: (context) => [
                  PopupMenuItem(
                    value: 'start',
                    child: Text(l10n.startTutoring),
                  ),
                  PopupMenuItem(
                    value: 'reschedule',
                    child: Text(l10n.rescheduleLesson),
                  ),
                  PopupMenuItem(
                    value: 'cancel',
                    child: Text(l10n.cancel),
                  ),
                ],
                onSelected: (action) {
                  switch (action) {
                    case 'start':
                      Navigator.pushNamed(
                        context,
                        AppRoutes.tutor,
                        arguments: TutorArgs(
                          topicId: lesson.topicId ?? '',
                          topicTitle: title,
                          subjectId: lesson.subjectId ?? '',
                          durationMinutes: lesson.plannedDurationMinutes ?? 45,
                          scheduledSessionId: lesson.id,
                        ),
                      );
                    case 'reschedule':
                      unawaited(
                          _openRescheduleLesson(context, ref, lesson, l10n));
                    case 'cancel':
                      unawaited(
                          _confirmCancelLesson(context, ref, lesson, l10n));
                  }
                },
              ),
      ),
    );
  }

  Future<void> _confirmCancelLesson(
    BuildContext context,
    WidgetRef ref,
    Session lesson,
    AppLocalizations l10n,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.cancel),
        content: Text(l10n.cancelLessonConfirmation),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(l10n.noThanks),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: AppTheme.destructiveButtonStyle(context),
            child: Text(l10n.cancel),
          ),
        ],
      ),
    );
    if (confirmed == true && context.mounted) {
      await ref.read(plannerProvider.notifier).cancelLesson(lesson.id, l10n);
    }
  }

  Future<void> _openRescheduleLesson(
    BuildContext context,
    WidgetRef ref,
    Session lesson,
    AppLocalizations l10n,
  ) async {
    final plannerService = ref.read(plannerServiceProvider);
    if (!context.mounted) return;
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => LessonBookingSheet(
        topicId: lesson.topicId ?? '',
        topicTitle: lesson.tutorMetadata?.topicTitle ?? lesson.topicId ?? '',
        subjectId: lesson.subjectId ?? '',
        plannerService: plannerService,
        initialDate: lesson.startTime,
        initialDuration: lesson.plannedDurationMinutes ?? 30,
        excludeSessionId: lesson.id,
        onSchedule: (scheduledTime, durationMinutes) async {
          return ref
              .read(plannerProvider.notifier)
              .rescheduleLesson(
                sessionId: lesson.id,
                newStartTime: scheduledTime,
                durationMinutes: durationMinutes,
                l10n: l10n,
              );
        },
      ),
    );
  }
}
