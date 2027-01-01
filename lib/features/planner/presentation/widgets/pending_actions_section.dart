import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/theme/app_icon_size.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/features/planner/data/models/pending_action_model.dart';
import 'package:studyking/features/planner/providers/planner_providers.dart';
import 'pending_action_card.dart';
import '../../../../../l10n/generated/app_localizations.dart';

class PendingActionsSection extends ConsumerStatefulWidget {
  const PendingActionsSection({super.key});

  @override
  ConsumerState<PendingActionsSection> createState() =>
      _PendingActionsSectionState();
}

class _PendingActionsSectionState extends ConsumerState<PendingActionsSection> {
  /// Ids whose accept call is in flight; their buttons stay disabled
  /// until the call settles so a double tap cannot execute twice.
  final Set<String> _acceptingIds = {};

  Future<void> _accept(PendingActionModel action, AppLocalizations l10n) async {
    if (!_acceptingIds.add(action.id)) return;
    setState(() {});
    try {
      await ref
          .read(plannerProvider.notifier)
          .acceptPendingAction(action.id, l10n);
    } finally {
      _acceptingIds.remove(action.id);
      if (mounted) setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final state = ref.watch(plannerProvider);
    final actions = state.pendingActions;
    final needingReview = state.actionsNeedingReview;
    if (actions.isEmpty && needingReview.isEmpty) {
      return const SizedBox.shrink();
    }

    return FocusTraversalGroup(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.notifications_active,
                  size: AppIconSize.inline, color: Theme.of(context).colorScheme.primary),
              const SizedBox(width: 8),
              Text(l10n.pendingActions,
                  style: Theme.of(context).textTheme.titleMedium),
            ],
          ),
          const SizedBox(height: 8),
          ...actions.map((action) => PendingActionCard(
                action: action,
                isAccepting: _acceptingIds.contains(action.id),
                onAccept: () => _accept(action, l10n),
                onDismiss: () => ref
                    .read(plannerProvider.notifier)
                    .dismissPendingAction(action.id, l10n),
              )),
          for (final action in needingReview)
            PendingActionCard(
              action: action,
              onAccept: null,
              onDismiss: () => ref
                  .read(plannerProvider.notifier)
                  .dismissPendingAction(action.id, l10n),
            ),
        ],
      ),
    );
  }
}
