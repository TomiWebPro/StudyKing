import 'dart:async';

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/theme/app_icon_size.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/constants/app_radius.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/core/services/plan_adherence_orchestrator.dart';
import 'package:studyking/features/planner/presentation/widgets/planner_commands.dart';
import 'package:studyking/features/planner/providers/planner_providers.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

void showCatchUpSheet(BuildContext context, WidgetRef ref) {
  final state = ref.read(plannerProvider);
  final deviation = state.adherenceDeviation;
  final today = DateUtils.dateOnly(ref.read(clockProvider).now());
  final completedDays = state.completedDays;
  final daysAway = deviation is AbsenceDeviation
      ? deviation.daysSinceLastActivity
      : state.plan?.dailyPlans
                .where(
                  (day) =>
                      !day.isRestDay &&
                      !completedDays.contains(DateUtils.dateOnly(day.date)) &&
                      day.date.isBefore(today),
                )
                .length ??
            0;
  final notifier = ref.read(plannerProvider.notifier);
  final l10n = AppLocalizations.of(context)!;
  unawaited(
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => CatchUpSheet(
        daysAway: daysAway,
        onStrategy: (strategy) =>
            unawaited(notifier.catchUpWithStrategy(strategy, daysAway, l10n)),
      ),
    ),
  );
}

class CatchUpSheet extends StatefulWidget {
  const CatchUpSheet({
    super.key,
    required this.daysAway,
    required this.onStrategy,
  });

  final int daysAway;
  final ValueChanged<String> onStrategy;

  @override
  State<CatchUpSheet> createState() => _CatchUpSheetState();
}

class _CatchUpSheetState extends State<CatchUpSheet> {
  // The least disruptive choice: the end date does not move.
  PlannerCommand _selected = PlannerCommand.redistribute;

  Future<void> _apply() async {
    final command = _selected;
    final confirmed = await confirmPlannerCommand(
      context,
      command,
      extraDays: widget.daysAway,
    );
    if (!confirmed || !mounted) return;
    Navigator.pop(context);
    widget.onStrategy(switch (command) {
      PlannerCommand.redistribute => 'redistribute:all',
      PlannerCommand.extend => 'extend',
      PlannerCommand.regenerate => 'regenerate',
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    Widget option(
      PlannerCommand command,
      IconData icon,
      String title,
      String hint,
    ) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: _StrategyTile(
        icon: icon,
        title: title,
        hint: hint,
        selected: _selected == command,
        destructive: command == PlannerCommand.regenerate,
        onTap: () => setState(() => _selected = command),
      ),
    );

    return SafeArea(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: SingleChildScrollView(
          padding: ResponsiveUtils.sheetPadding(context, vertical: 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // The way out is in view before any scrolling, at any text size.
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(
                        l10n.catchUpTitle,
                        style: theme.textTheme.titleLarge,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  const CloseButton(),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                l10n.catchUpDescription(widget.daysAway),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 16),
              option(
                PlannerCommand.redistribute,
                Icons.refresh,
                l10n.catchUpRedistribute,
                l10n.catchUpRedistributeHint,
              ),
              option(
                PlannerCommand.extend,
                Icons.date_range,
                l10n.catchUpExtend(widget.daysAway),
                l10n.catchUpExtendHint(widget.daysAway),
              ),
              option(
                PlannerCommand.regenerate,
                Icons.restart_alt,
                l10n.regeneratePlan,
                l10n.catchUpRegenerateHint,
              ),
              const SizedBox(height: 8),
              FilledButton(
                style: _selected == PlannerCommand.regenerate
                    ? AppTheme.destructiveButtonStyle(context)
                    : null,
                onPressed: () => unawaited(_apply()),
                child: Text(l10n.catchUpApply),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One selectable strategy: what it is called and what it will change.
class _StrategyTile extends StatelessWidget {
  const _StrategyTile({
    required this.icon,
    required this.title,
    required this.hint,
    required this.selected,
    required this.destructive,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String hint;
  final bool selected;
  final bool destructive;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final accent = destructive ? colors.error : colors.primary;
    return MergeSemantics(
      child: Semantics(
        inMutuallyExclusiveGroup: true,
        checked: selected,
        child: Material(
          color: selected ? colors.surfaceContainerHighest : Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: AppRadius.circularMd,
            side: BorderSide(
              color: selected ? accent : colors.outlineVariant,
              width: selected ? 2 : 1,
            ),
          ),
          child: InkWell(
            onTap: onTap,
            borderRadius: AppRadius.circularMd,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(icon, size: AppIconSize.action, color: accent),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title, style: theme.textTheme.titleSmall),
                        const SizedBox(height: 4),
                        Text(
                          hint,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(
                    selected
                        ? Icons.radio_button_checked
                        : Icons.radio_button_unchecked,
                    size: AppIconSize.action,
                    color: selected ? accent : colors.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
