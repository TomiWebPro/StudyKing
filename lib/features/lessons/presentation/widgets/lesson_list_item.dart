import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:studyking/core/theme/room_behind.dart';
import 'package:studyking/core/widgets/row_leading.dart';
import 'package:studyking/core/widgets/status_badge.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/core/theme/app_icon_size.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/features/lessons/data/models/lesson_model.dart';
import '../../../../l10n/generated/app_localizations.dart';

class LessonListItem extends StatelessWidget {
  static const double rowHeight = 72;

  /// Vertical inset ListTile applies around the title column.
  static const double _tileVerticalPadding = 16;

  /// Meta style for the block-count line. Available rows use the caption
  /// role ([TextTheme.labelMedium]); unavailable rows keep their established
  /// [TextTheme.labelLarge] weight and ink.
  static TextStyle? _metaStyle(
    BuildContext context, {
    required bool unavailable,
  }) {
    final textTheme = Theme.of(context).textTheme;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return unavailable
        ? textTheme.labelLarge?.copyWith(
            color: muted,
            fontWeight: FontWeight.w600,
          )
        : textTheme.labelMedium?.copyWith(color: muted);
  }

  /// Height the tile needs for a one-line title and a one-line meta row at
  /// the current text scale - what the loading skeleton must reserve.
  ///
  /// Mirrors the tile's own math ([firstLineHeight] from `titleSmall`, the
  /// caption-role meta line from [_metaStyle]) so the skeleton never
  /// collapses to a fixed [rowHeight] when text scales up. Unavailable rows
  /// keep the taller `labelLarge` meta; that rare case may exceed this
  /// floor: ListTile treats `minTileHeight` as a minimum, and the skeleton
  /// has no content to measure.
  static double estimatedHeight(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final textTheme = Theme.of(context).textTheme;
    final titleStyle = textTheme.titleSmall!;
    final metaStyle =
        _metaStyle(context, unavailable: false) ??
        textTheme.labelLarge ??
        titleStyle;
    final firstLine =
        scaler.scale(titleStyle.fontSize!) * (titleStyle.height ?? 1.3);
    final metaLine =
        scaler.scale(metaStyle.fontSize!) * (metaStyle.height ?? 1.3);
    return math.max(rowHeight, firstLine + metaLine + _tileVerticalPadding);
  }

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
    // Block-count meta is a caption, not a second label (#226): labelMedium
    // (12sp w500) in onSurfaceVariant restores the title > meta > chip
    // hierarchy. Unavailable rows already render the intended caption role
    // (muted ink), so their established style is kept unchanged.
    final textStyle = _metaStyle(context, unavailable: unavailable);
    final titleStyle = Theme.of(context).textTheme.titleSmall!;
    final firstLineHeight =
        MediaQuery.textScalerOf(context).scale(titleStyle.fontSize!) *
        (titleStyle.height ?? 1.3);
    // The row icons follow the shared clamped text-scale rule, so the meta
    // line indent below must follow the same size instead of a fixed 40dp.
    final rowIconSize = ResponsiveUtils.iconSize(context, AppIconSize.action);
    Widget alignedIcon(Widget icon) => SizedBox(
      height: firstLineHeight,
      child: Center(child: icon),
    );
    return Card(
      margin: EdgeInsets.only(bottom: ResponsiveUtils.verticalSpacing(context)),
      child: ListTile(
        minTileHeight: rowHeight,
        enabled: !unavailable,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 16,
              children: [
                alignedIcon(
                  unavailable
                      ? RowLeading.icon(Icons.book, color: muted)
                      : _statusIcon(context),
                ),
                Expanded(
                  child: Text(
                    lesson.title,
                    style: titleStyle.copyWith(
                      color: unavailable
                          ? muted
                          : Theme.of(context).colorScheme.onSurface,
                    ),
                  ),
                ),
                alignedIcon(
                  unavailable
                      ? Icon(Icons.hourglass_empty, color: muted)
                      : const DirectionalChevron(),
                ),
              ],
            ),
            Padding(
              padding: EdgeInsetsDirectional.only(
                start: rowIconSize + 16,
                end: rowIconSize + 16,
              ),
              child: Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  // "0 blocks" says no more than the badge beside it (#4287).
                  if (!unavailable || hasRoomBehind(context))
                    Text(
                      l10n.blocksCount(lesson.blocks.length),
                      style: textStyle,
                    ),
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
            ),
          ],
        ),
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
