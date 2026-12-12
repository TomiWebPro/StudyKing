import 'package:flutter/material.dart';
import 'package:studyking/core/widgets/row_leading.dart';
import 'package:studyking/core/widgets/status_badge.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/features/lessons/data/models/lesson_model.dart';
import '../../../../l10n/generated/app_localizations.dart';

class LessonListItem extends StatelessWidget {
  final Lesson lesson;
  final String topicTitle;
  final String? subjectId;
  final String? topicId;
  final LessonStatusDisplay? status;
  final VoidCallback? onTap;

  const LessonListItem({
    super.key,
    required this.lesson,
    required this.topicTitle,
    this.subjectId,
    this.topicId,
    this.status,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final unavailable = lesson.blocks.isEmpty;
    final textStyle = Theme.of(context).textTheme.labelLarge?.copyWith(
      color: unavailable ? muted : Theme.of(context).colorScheme.onSurface,
      fontWeight: FontWeight.w600,
    );
    return Card(
      margin: EdgeInsets.only(bottom: ResponsiveUtils.verticalSpacing(context)),
      child: ListTile(
        titleAlignment: ListTileTitleAlignment.top,
        enabled: lesson.blocks.isNotEmpty,
        leading: unavailable
            ? RowLeading.icon(Icons.book, color: muted)
            : _statusIcon(context),
        title: Text(
          lesson.title,
          style: Theme.of(context).textTheme.titleSmall?.copyWith(
            color: unavailable
                ? muted
                : Theme.of(context).colorScheme.onSurface,
          ),
        ),
        subtitle: Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(l10n.blocksCount(lesson.blocks.length), style: textStyle),
            if (lesson.generatedBy == GeneratedBy.ai &&
                lesson.validationStatus == ValidationStatus.pending)
              _reviewChip(context, l10n),
            if (lesson.blocks.isEmpty)
              StatusBadge(
                label: l10n.lessonUnavailable,
                foreground: muted,
                background: Theme.of(context).colorScheme.surface,
                outlined: true,
              )
            else if (status != null)
              _statusChip(context, status!, l10n),
          ],
        ),
        trailing: unavailable
            ? Icon(Icons.hourglass_empty, color: muted)
            : const DirectionalChevron(),
        onTap: lesson.blocks.isEmpty ? null : onTap,
      ),
    );
  }

  Widget _statusIcon(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    switch (status) {
      case LessonStatusDisplay.completed:
        return RowLeading.icon(Icons.check_circle, color: cs.primary);
      case LessonStatusDisplay.inProgress:
        return RowLeading.icon(Icons.play_circle_filled, color: cs.tertiary);
      case LessonStatusDisplay.notStarted:
      case null:
        return RowLeading.icon(Icons.book, color: cs.primary);
    }
  }

  /// Marks AI-generated lessons that have not been approved yet
  /// (vision_next_term.md §4.3) so unreviewed material is never silently
  /// presented as trusted.
  Widget _reviewChip(BuildContext context, AppLocalizations l10n) {
    final cs = Theme.of(context).colorScheme;
    return StatusBadge(
      label: l10n.needsReview,
      icon: Icons.auto_awesome,
      foreground: cs.tertiary,
      background: cs.tertiary.withValues(alpha: 0.1),
    );
  }

  Widget _statusChip(
    BuildContext context,
    LessonStatusDisplay status,
    AppLocalizations l10n,
  ) {
    final cs = Theme.of(context).colorScheme;
    final (label, color) = switch (status) {
      LessonStatusDisplay.completed => (l10n.completed, cs.primary),
      LessonStatusDisplay.inProgress => (l10n.inProgress, cs.tertiary),
      LessonStatusDisplay.notStarted => (l10n.notStarted, cs.onSurfaceVariant),
    };
    return StatusBadge(
      label: label,
      foreground: color,
      background: color.withValues(alpha: 0.1),
    );
  }
}

enum LessonStatusDisplay { notStarted, inProgress, completed }
