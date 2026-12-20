// ignore_for_file: discarded_futures, unawaited_futures
import 'package:flutter/material.dart';
import 'package:studyking/core/widgets/empty_state_widget.dart';
import 'package:studyking/core/theme/app_typography.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/core/widgets/loading_screen.dart';
import 'package:studyking/features/planner/data/models/roadmap_model.dart';
import 'package:studyking/features/planner/providers/planner_providers.dart';
import 'roadmap_card.dart';
import '../../../../../l10n/generated/app_localizations.dart';

class RoadmapsTab extends ConsumerWidget {
  final Future<void> Function({RoadmapModel? existing}) onCreateRoadmap;
  final void Function(RoadmapModel) onEdit;
  final void Function(RoadmapModel) onDelete;

  const RoadmapsTab({
    super.key,
    required this.onCreateRoadmap,
    required this.onEdit,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final state = ref.watch(plannerProvider);
    final now = ref.watch(clockProvider).now();
    final activeRoadmaps = state.roadmaps
        .where((r) => r.status == 'active')
        .toList();
    final completedRoadmapsList = state.roadmaps
        .where((r) => r.status == 'completed')
        .toList();

    final padding = ResponsiveUtils.centeredPadding(
      context,
      ResponsiveUtils.screenPadding(context),
      ResponsiveUtils.formMaxWidth,
    );
    return FocusTraversalGroup(
      child: Column(
        children: [
          if (state.roadmaps.isNotEmpty)
            Padding(
              padding: padding,
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: () => onCreateRoadmap(),
                  icon: const Icon(Icons.add_road),
                  label: Text(l10n.createRoadmap),
                ),
              ),
            ),
          if (state.roadmaps.isNotEmpty)
            Padding(
              padding: padding.copyWith(top: 4, bottom: 4),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  l10n.myRoadmaps,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: AppWeight.title,
                  ),
                ),
              ),
            ),
          if (state.isLoadingRoadmaps)
            const Expanded(child: LoadingScreen())
          else if (state.roadmaps.isEmpty)
            Expanded(
              child: EmptyStateWidget(
                icon: Icons.map,
                title: l10n.noRoadmapsYet,
                subtitle: l10n.roadmapsEmptyHelp,
                actionIcon: Icons.add_road,
                actionLabel: l10n.createRoadmap,
                onAction: () => onCreateRoadmap(),
              ),
            )
          else
            Expanded(
              child: ListView.builder(
                padding: padding,
                itemCount:
                    (activeRoadmaps.isNotEmpty ? 1 : 0) +
                    (completedRoadmapsList.isNotEmpty ? 1 : 0) +
                    state.roadmaps.length,
                itemBuilder: (context, index) {
                  var offset = 0;
                  if (activeRoadmaps.isNotEmpty) {
                    if (index == 0) {
                      return Padding(
                        padding: const EdgeInsets.only(top: 4, bottom: 4),
                        child: Text(
                          '${l10n.activeRoadmaps} (${activeRoadmaps.length})',
                          style: Theme.of(context).textTheme.titleSmall
                              ?.copyWith(
                                fontWeight: AppWeight.title,
                                color: Theme.of(context).colorScheme.primary,
                              ),
                        ),
                      );
                    }
                    offset = 1;
                  }
                  if (completedRoadmapsList.isNotEmpty &&
                      index == activeRoadmaps.length + offset) {
                    return Padding(
                      padding: const EdgeInsets.only(top: 12, bottom: 4),
                      child: Text(
                        '${l10n.completedRoadmaps} (${completedRoadmapsList.length})',
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: AppWeight.title,
                          color: Theme.of(context).colorScheme.tertiary,
                        ),
                      ),
                    );
                  }
                  // Adjust offset for completed header when present and index beyond it
                  var effectiveOffset = offset;
                  if (completedRoadmapsList.isNotEmpty &&
                      index > activeRoadmaps.length + offset) {
                    effectiveOffset += 1;
                  }
                  final adjustedIndex = index - effectiveOffset;
                  RoadmapModel roadmap;
                  if (adjustedIndex < activeRoadmaps.length) {
                    roadmap = activeRoadmaps[adjustedIndex];
                  } else if (adjustedIndex - activeRoadmaps.length <
                      completedRoadmapsList.length) {
                    roadmap =
                        completedRoadmapsList[adjustedIndex -
                            activeRoadmaps.length];
                  } else {
                    final other = state.roadmaps
                        .where(
                          (r) =>
                              r.status != 'active' && r.status != 'completed',
                        )
                        .toList();
                    final otherIndex =
                        adjustedIndex -
                        activeRoadmaps.length -
                        completedRoadmapsList.length;
                    if (otherIndex >= 0 && otherIndex < other.length) {
                      roadmap = other[otherIndex];
                    } else {
                      roadmap =
                          state.roadmaps[adjustedIndex.clamp(
                            0,
                            state.roadmaps.length - 1,
                          )];
                    }
                  }
                  return RoadmapCard(
                    roadmap: roadmap,
                    asOf: now,
                    onToggleMilestone: (roadmapId, milestoneId, isCompleted) {
                      ref
                          .read(plannerProvider.notifier)
                          .toggleMilestoneCompletion(
                            roadmapId: roadmapId,
                            milestoneId: milestoneId,
                            isCompleted: isCompleted,
                            l10n: l10n,
                          );
                    },
                    onEdit: () => onEdit(roadmap),
                    onDelete: () => onDelete(roadmap),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}
