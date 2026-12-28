import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/widgets/status_badge.dart';
import 'package:studyking/core/constants/app_radius.dart';
import 'package:studyking/core/theme/app_typography.dart';
import 'package:studyking/core/theme/app_icon_size.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:intl/intl.dart';
import 'package:studyking/core/utils/number_format_utils.dart';
import 'package:studyking/core/utils/plan_text.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/features/planner/data/models/roadmap_model.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/features/subjects/providers/topic_repository_provider.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'milestone_timeline.dart';

class RoadmapCard extends ConsumerStatefulWidget {
  final RoadmapModel roadmap;
  final DateTime? asOf;
  final Future<void> Function(
    String roadmapId,
    String milestoneId,
    bool isCompleted,
  )? onToggleMilestone;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  const RoadmapCard({
    super.key,
    required this.roadmap,
    this.asOf,
    this.onToggleMilestone,
    this.onEdit,
    this.onDelete,
  });

  @override
  ConsumerState<RoadmapCard> createState() => _RoadmapCardState();
}

class _RoadmapCardState extends ConsumerState<RoadmapCard> {
  /// Milestone ids with a toggle call in flight (#2301): their checkbox is
  /// disabled so a tap cannot send the same intent twice, and it shows the
  /// optimistic value below instead of the not-yet-persisted one.
  final Set<String> _pendingMilestoneIds = {};
  final Map<String, bool> _optimisticValues = {};

  static final Logger _logger = const Logger('RoadmapCard');

  /// Topic id -> title, resolved from the topic repository. Milestones only
  /// persist topic ids, so the card must resolve them before display.
  final Map<String, String> _topicTitles = {};

  @override
  void initState() {
    super.initState();
    unawaited(_loadTopicTitles());
  }

  @override
  void didUpdateWidget(RoadmapCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldIds = oldWidget.roadmap.milestones
        .expand((m) => m.topicsCovered)
        .toSet();
    final newIds = widget.roadmap.milestones
        .expand((m) => m.topicsCovered)
        .toSet();
    if (!setEquals(oldIds, newIds)) unawaited(_loadTopicTitles());
  }

  Future<void> _loadTopicTitles() async {
    final ids = widget.roadmap.milestones
        .expand((m) => m.topicsCovered)
        .toSet();
    if (ids.isEmpty) return;
    // A card embedded outside a ProviderScope (previews, isolated tests)
    // has no repository to resolve through: keep the raw ids.
    TopicRepository repo;
    try {
      repo = ref.read(topicRepositoryProvider);
    } on StateError catch (e) {
      _logger.w('No topic repository available for roadmap titles', e);
      return;
    }
    final initResult = await repo.init();
    if (initResult.isFailure) {
      _logger.w(
        'Failed to open topic repository for roadmap titles',
        initResult.error,
      );
      return;
    }
    final allResult = await repo.getAll();
    if (allResult.isFailure) {
      _logger.w('Failed to load topics for roadmap titles', allResult.error);
      return;
    }
    if (!mounted) return;
    final titles = <String, String>{
      for (final topic in allResult.data ?? [])
        if (ids.contains(topic.id)) topic.id: topic.title,
    };
    setState(() {
      _topicTitles
        ..clear()
        ..addAll(titles);
    });
  }

  String _formatTopicNames(List<String> topicIds, AppLocalizations l10n) {
    if (topicIds.isEmpty) return '';
    // Unknown ids fall back to the raw id rather than disappearing.
    final names = topicIds.map((id) => _topicTitles[id] ?? id).toList();
    if (names.length <= 2) return names.join(', ');
    return '${names.take(2).join(', ')}${l10n.andMoreCount(names.length - 2)}';
  }

  Future<void> _toggleMilestone(MilestoneModel milestone, bool value) async {
    if (_pendingMilestoneIds.contains(milestone.id)) return;
    setState(() {
      _pendingMilestoneIds.add(milestone.id);
      _optimisticValues[milestone.id] = value;
    });
    try {
      await widget.onToggleMilestone!(widget.roadmap.id, milestone.id, value);
    } finally {
      if (mounted) {
        setState(() {
          _pendingMilestoneIds.remove(milestone.id);
          _optimisticValues.remove(milestone.id);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final roadmap = widget.roadmap;
    final onToggleMilestone = widget.onToggleMilestone;
    final onEdit = widget.onEdit;
    final onDelete = widget.onDelete;
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final completedMilestones = widget.roadmap.milestones
        .where((m) => m.isCompleted)
        .length;
    final totalMilestones = widget.roadmap.milestones.length;
    final progress = totalMilestones > 0
        ? completedMilestones / totalMilestones
        : widget.roadmap.completionPercentage / 100.0;
    final statusColor = widget.roadmap.status == 'active'
        ? theme.colorScheme.primary
        : widget.roadmap.status == 'completed'
        ? theme.colorScheme.tertiary
        : theme.colorScheme.error;
    final statusLabel = switch (widget.roadmap.status) {
      'active' => l10n.inProgress,
      'completed' => l10n.completed,
      _ => l10n.notStarted,
    };
    final stackStatus =
        ResponsiveUtils.breakpointOf(context).isXs &&
        MediaQuery.textScalerOf(context).scale(14) > 14;
    final status = StatusBadge(
      label: statusLabel,
      foreground: theme.colorScheme.onSurface,
      background: statusColor.withValues(alpha: 0.15),
    );

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: ResponsiveUtils.cardPadding(context),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (!stackStatus) ...[
                  Flexible(child: status),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: Text(
                    widget.roadmap.goal,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: AppWeight.title,
                    ),
                    maxLines: stackStatus ? null : 3,
                    overflow: stackStatus ? null : TextOverflow.ellipsis,
                  ),
                ),
                if (widget.onEdit != null || widget.onDelete != null)
                  PopupMenuButton<String>(
                    onSelected: (value) {
                      if (value == 'edit') widget.onEdit?.call();
                      if (value == 'delete') widget.onDelete?.call();
                    },
                    itemBuilder: (ctx) => [
                      if (widget.onEdit != null)
                        PopupMenuItem(
                          value: 'edit',
                          child: Row(
                            children: [
                              Icon(
                                Icons.edit,
                                size: AppIconSize.inline,
                                color: theme.colorScheme.primary,
                              ),
                              const SizedBox(width: 8),
                              Text(l10n.edit),
                            ],
                          ),
                        ),
                      if (widget.onDelete != null)
                        PopupMenuItem(
                          value: 'delete',
                          child: Row(
                            children: [
                              Icon(
                                Icons.delete,
                                size: AppIconSize.inline,
                                color: theme.colorScheme.error,
                              ),
                              const SizedBox(width: 8),
                              Text(l10n.delete),
                            ],
                          ),
                        ),
                    ],
                  ),
              ],
            ),
            if (stackStatus) ...[const SizedBox(height: 8), status],
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: AppRadius.circularXs,
              child: LinearProgressIndicator(
                value: progress.clamp(0.0, 1.0),
                minHeight: AppTheme.regularProgressHeight,
                borderRadius: AppTheme.progressRadius,
                backgroundColor: theme.colorScheme.surfaceContainerHighest,
              ),
            ),
            const SizedBox(height: 8),
            OverflowBar(
              alignment: MainAxisAlignment.spaceBetween,
              spacing: 8,
              overflowSpacing: 4,
              children: [
                Text(
                  l10n.completionOfValue(
                    formatPercent(progress * 100, l10n.localeName),
                  ),
                  style: theme.textTheme.bodySmall,
                ),
                Text(
                  '$completedMilestones/$totalMilestones ${l10n.milestones}',
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
            if (widget.roadmap.targetCompletionDate != null) ...[
              const SizedBox(height: 4),
              Text(
                '${l10n.targetCompletion}: ${DateFormat.yMMMd(l10n.localeName).format(widget.roadmap.targetCompletionDate!)}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
            if (widget.onToggleMilestone != null &&
                widget.roadmap.milestones.isNotEmpty) ...[
              const SizedBox(height: 8),
              const Divider(height: 1),
              const SizedBox(height: 8),
              ...widget.roadmap.milestones.map(
                (milestone) => ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 56),
                  child: CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: Text(
                      PlanText.resolve(milestone.title, l10n),
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontWeight: milestone.isCompleted
                            ? AppWeight.medium
                            : AppWeight.regular,
                        decoration: milestone.isCompleted
                            ? TextDecoration.lineThrough
                            : null,
                      ),
                    ),
                    subtitle: milestone.topicsCovered.isNotEmpty
                        ? Text(
                            _formatTopicNames(milestone.topicsCovered, l10n),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          )
                        : null,
                    value: _optimisticValues[milestone.id] ??
                        milestone.isCompleted,
                    onChanged: _pendingMilestoneIds.contains(milestone.id)
                        ? null
                        : (val) => _toggleMilestone(milestone, val ?? false),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 8),
            MilestoneTimeline(roadmap: widget.roadmap, asOf: widget.asOf),
          ],
        ),
      ),
    );
  }
}
