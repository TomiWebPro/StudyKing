// ignore_for_file: discarded_futures, unawaited_futures
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/widgets/r99/r99_press.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/core/services/plan_adherence_orchestrator.dart';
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
                  onPressed: () {
                    Navigator.pop(context);
                    onStrategy('redistribute:all');
                  },
                  icon: Icon(Icons.refresh, size: ResponsiveUtils.iconSize(context, 18)),
                  label: Text(l10n.catchUpRedistribute),
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: () {
                    Navigator.pop(context);
                    onStrategy('extend');
                  },
                  icon: Icon(Icons.date_range, size: ResponsiveUtils.iconSize(context, 18)),
                  label: Text(l10n.catchUpExtend(daysAway)),
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  style: R99Press.on(context, outlined: true, OutlinedButton.styleFrom(
                    foregroundColor: Theme.of(context).colorScheme.error,
                    side: BorderSide(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  )),
                  onPressed: () {
                    Navigator.pop(context);
                    onStrategy('regenerate');
                  },
                  icon: Icon(Icons.restart_alt, size: ResponsiveUtils.iconSize(context, 18)),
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
