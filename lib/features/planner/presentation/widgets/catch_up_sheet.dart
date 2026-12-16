import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/core/widgets/dialog_utils.dart';
import 'package:studyking/core/services/plan_adherence_orchestrator.dart';
import 'package:studyking/features/planner/providers/planner_providers.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

void showCatchUpSheet(BuildContext context, WidgetRef ref) {
  final state = ref.read(plannerProvider);
  final deviation = state.adherenceDeviation;
  final today = DateUtils.dateOnly(ref.read(clockProvider).now());
  final daysAway = deviation is AbsenceDeviation
      ? deviation.daysSinceLastActivity
      : state.plan?.dailyPlans
                .where(
                  (day) =>
                      !day.isRestDay &&
                      !day.isCompleted &&
                      day.date.isBefore(today),
                )
                .length ??
            0;
  final notifier = ref.read(plannerProvider.notifier);
  final l10n = AppLocalizations.of(context)!;
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => CatchUpSheet(
      daysAway: daysAway,
      onStrategy: (strategy) =>
          notifier.catchUpWithStrategy(strategy, daysAway, l10n),
    ),
  );
}

class CatchUpSheet extends StatelessWidget {
  const CatchUpSheet({
    super.key,
    required this.daysAway,
    required this.onStrategy,
  });

  final int daysAway;
  final ValueChanged<String> onStrategy;

  /// Every strategy rewrites the stored plan, so ask first (same invariant
  /// as the planner app-bar actions) and do nothing on cancel.
  Future<void> _confirmAndApply(
    BuildContext context, {
    required String strategy,
    required String title,
    required String message,
    required String confirmLabel,
    bool destructive = false,
  }) async {
    final confirmed = await showConfirmationDialog(
      context,
      title: title,
      message: message,
      confirmLabel: confirmLabel,
      destructive: destructive,
    );
    if (!confirmed || !context.mounted) return;
    Navigator.of(context).pop();
    onStrategy(strategy);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return SafeArea(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: SingleChildScrollView(
          padding: ResponsiveUtils.sheetPadding(context, vertical: 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                l10n.catchUpTitle,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              Text(
                l10n.catchUpDescription(daysAway),
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              const SizedBox(height: 24),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: () => _confirmAndApply(
                    context,
                    strategy: 'redistribute:all',
                    title: l10n.catchUpRedistribute,
                    message: l10n.redistributeConfirm,
                    confirmLabel: l10n.redistribute,
                  ),
                  icon: const Icon(Icons.refresh),
                  label: Text(l10n.catchUpRedistribute),
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: () => _confirmAndApply(
                    context,
                    strategy: 'extend',
                    title: l10n.catchUpExtend(daysAway),
                    message: l10n.catchUpExtendConfirm(daysAway),
                    confirmLabel: l10n.confirm,
                  ),
                  icon: const Icon(Icons.date_range),
                  label: Text(l10n.catchUpExtend(daysAway)),
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Theme.of(context).colorScheme.error,
                    side: BorderSide(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                  onPressed: () => _confirmAndApply(
                    context,
                    strategy: 'regenerate',
                    title: l10n.regeneratePlan,
                    message: l10n.regeneratePlanConfirm,
                    confirmLabel: l10n.regeneratePlan,
                    destructive: true,
                  ),
                  icon: const Icon(Icons.restart_alt),
                  label: Text(l10n.regeneratePlan),
                ),
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }
}
