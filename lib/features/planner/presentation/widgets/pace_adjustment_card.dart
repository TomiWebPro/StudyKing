// ignore_for_file: discarded_futures, unawaited_futures
import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/theme/app_typography.dart';
import 'package:studyking/core/theme/app_icon_size.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:studyking/core/utils/number_format_utils.dart';
import 'package:studyking/core/utils/time_utils.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import 'package:studyking/features/planner/providers/planner_providers.dart';
import 'package:studyking/features/planner/services/planner_service.dart';
import '../../../../../l10n/generated/app_localizations.dart';

class PaceAdjustmentCard extends ConsumerStatefulWidget {
  const PaceAdjustmentCard({super.key});

  @override
  ConsumerState<PaceAdjustmentCard> createState() => _PaceAdjustmentCardState();
}

class _PaceAdjustmentCardState extends ConsumerState<PaceAdjustmentCard> {
  /// The slider range, derived from the single pace bound declared on
  /// [PlannerService] (#2850) - never a second literal.
  static const double _minPaceHours = PlannerService.minPaceMinutesPerDay / 60.0;
  static const double _maxPaceHours = PlannerService.maxPaceMinutesPerDay / 60.0;
  static const int _paceDivisions =
      (PlannerService.maxPaceMinutesPerDay - PlannerService.minPaceMinutesPerDay) ~/ 30;

  double _paceHours = 1.0;

  /// The plan the local slider state was seeded from. Switching the active
  /// plan swaps `state.plan` in place while this card keeps its State, so a
  /// plain "initialized" flag would keep the previous plan's hours and Save
  /// would persist them onto the new plan.
  String? _initializedPlanId;

  /// Per-subject draft hours while a slider is being dragged. Persisting on
  /// every `onChanged` tick wrote the goal, reloaded the whole plan and
  /// queued a snackbar once per tick; the draft keeps the drag smooth and
  /// is persisted exactly once in `onChangeEnd`.
  final Map<String, double> _paceDrafts = {};

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final state = ref.watch(plannerProvider);

    if (state.plan == null) {
      return Card(
        child: Padding(
          padding: ResponsiveUtils.cardPadding(context),
          child: Row(
            children: [
              Icon(Icons.rocket_launch, size: AppIconSize.inline, color: Theme.of(context).colorScheme.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(l10n.noStudyPlanYet,
                    style: Theme.of(context).textTheme.titleMedium),
              ),
            ],
          ),
        ),
      );
    }

    if (_initializedPlanId != state.plan!.planId) {
      // Clamp into the slider range and snap onto its 0.5h division
      // grid: a persisted pace such as 100 min/day (1.667 h/day) is
      // off-grid and must not reach the Slider unaligned.
      final persistedHours = (state.plan!.targetMinutesPerDay / 60)
          .clamp(_minPaceHours, _maxPaceHours);
      _paceHours =
          ((persistedHours * 2).round() / 2).clamp(_minPaceHours, _maxPaceHours);
      _paceDrafts.clear();
      _initializedPlanId = state.plan!.planId;
    }

    final goals = state.plan!.syllabusGoals;
    final hasMultipleSubjects = goals.length > 1;
    final today = DateUtils.dateOnly(ref.watch(clockProvider).now());

    Widget buildPaceRow(double hours) {
      return Row(
        children: [
          Expanded(child: Text(l10n.dailyPace)),
          Text(
            l10n.hoursPerDayAbbrev(formatDecimal(hours, l10n.localeName)),
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
              color: Theme.of(context).colorScheme.primary,
              fontWeight: AppWeight.title,
            ),
          ),
        ],
      );
    }

    if (!hasMultipleSubjects) {
      // _paceHours is re-seeded only when the active plan changes (see the
      // plan-id guard above); rebuilding must not clobber it, or the slider
      // snaps back to the persisted pace on every drag.
      final estEndDate = _estimateCompletionDate(
        today,
        _paceHours,
        _remainingMinutes(state.plan!, today),
      );

      return _buildPaceAdjustmentCard(
        onApply: () {
          final newTargetMinutes =
              (_paceHours.clamp(_minPaceHours, _maxPaceHours) * 60).round();
          ref.read(plannerProvider.notifier).adjustPace(
            newTargetMinutes.toDouble(),
            l10n,
          );
        },
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            buildPaceRow(_paceHours),
            Text(
              l10n.estimatedFinish(DateFormat.yMd(l10n.localeName).format(estEndDate)),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            MergeSemantics(
              child: Semantics(
                label: l10n.dailyPace,
                slider: true,
                value: l10n.hoursPerDayAbbrev(formatDecimal(_paceHours, l10n.localeName)),
                child: Slider(
                  value: _paceHours,
                  min: _minPaceHours,
                  max: _maxPaceHours,
                  divisions: _paceDivisions,
                  label: '${formatDecimal(_paceHours, l10n.localeName, minFractionDigits: 1)} ${l10n.hoursPerDay}',
                  onChanged: (value) {
                    setState(() => _paceHours = value);
                  },
                ),
              ),

            ),
          ],
        ),
      );
    }

    return _buildPaceAdjustmentCard(
      onApply: () => _applyPerSubjectPace(state, l10n),
      child: Column(
        children: goals.asMap().entries.map((entry) {
          final goal = entry.value;
          // Stored goals can sit outside the slider's 1-8h range
          // (0h legacy values, 9h+ single subjects). Clamp before
          // handing the value to Slider so its range assert cannot
          // fire; whole hours stay on the 1h division grid.
          final goalHours = (_paceDrafts[goal.subjectId] ??
                  goal.targetHoursPerDay)
              .clamp(1, 8)
              .toDouble();
          return Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(goal.subjectTitle,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: AppWeight.title,
                    )),
                const SizedBox(height: 4),
                buildPaceRow(goalHours),
                // SyllabusGoal.targetHoursPerDay is an int, so the
                // per-subject slider only offers whole-hour steps;
                // half-hour steps would be rounded up on save.
                MergeSemantics(
                  child: Semantics(
                    label: '${goal.subjectTitle}, ${l10n.dailyPace}',
                    slider: true,
                    value: l10n.hoursPerDayAbbrev(formatDecimal(goalHours, l10n.localeName)),
                    child: Slider(
                      value: goalHours,
                      min: 1.0,
                      max: 8.0,
                      divisions: 7,
                      label: '${formatDecimal(goalHours, l10n.localeName, minFractionDigits: 1)} ${l10n.hoursPerDay}',
                      onChanged: (value) {
                        setState(() => _paceDrafts[goal.subjectId] = value);
                      },
                      onChangeEnd: (value) {
                        _updateSyllabusHours(goal, value);
                      },
                    ),
                  ),
                ),
              ],
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildPaceAdjustmentCard({
    required Widget child,
    required VoidCallback onApply,
  }) {
    final l10n = AppLocalizations.of(context)!;
    return Card(
      child: Padding(
        padding: ResponsiveUtils.cardPadding(context),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.speed, size: AppIconSize.inline, color: Theme.of(context).colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(l10n.studyPace,
                      style: Theme.of(context).textTheme.titleMedium),
                ),
              ],
            ),
            const SizedBox(height: 12),
            child,
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: onApply,
                icon: const Icon(Icons.check, size: AppIconSize.inline),
                label: Text(l10n.save),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Minutes still scheduled from [today] onward. Days before today are
  /// already spent, so dividing the *whole* plan's minutes by the new pace
  /// from the plan start can put the estimated finish in the past (#2136).
  /// With every day elapsed the estimate clamps to today instead of a date
  /// behind it.
  int _remainingMinutes(PersonalLearningPlan plan, DateTime today) {
    if (plan.dailyPlans.isEmpty) return plan.summary.totalMinutes;
    return plan.dailyPlans
        .where((day) => !DateUtils.dateOnly(day.date).isBefore(today))
        .fold<int>(0, (sum, day) => sum + day.targetMinutes);
  }

  DateTime _estimateCompletionDate(DateTime startDate, double hoursPerDay, int remainingMinutes) {
    if (hoursPerDay <= 0) return startDate;
    final daysNeeded = (remainingMinutes / (hoursPerDay * 60)).ceil();
    // Calendar-day arithmetic, not elapsed 24h Durations: across a DST
    // transition a local calendar day is 23h/25h, so
    // `startDate.add(Duration(days: n))` drifts off the calendar day
    // (skipping spring-forward / repeating fall-back) when the anchor's
    // time-of-day is late — the same class of bug fixed in the planner
    // date generation. `addCalendarDays` constructs the wall-clock local
    // date, normalizing day overflow.
    return addCalendarDays(startDate, daysNeeded);
  }

  Future<void> _updateSyllabusHours(SyllabusGoal goal, double newHours) async {
    final hours = newHours.clamp(1.0, 8.0);
    await ref.read(plannerProvider.notifier).updateSyllabusGoalHours(
      goal.subjectId,
      hours,
      AppLocalizations.of(context)!,
    );
    if (!mounted) return;
    // The notifier has reloaded the plan, so the persisted goal now
    // reflects this value: drop the draft unless a newer drag already
    // replaced it (overlapping write race).
    if (_paceDrafts[goal.subjectId] == hours) {
      setState(() => _paceDrafts.remove(goal.subjectId));
    }
  }

  void _applyPerSubjectPace(PlannerState state, AppLocalizations l10n) {
    // Clamp each stored goal again before persisting: a goal the
    // student never dragged may still hold an out-of-range legacy
    // value, and Save must not write it back as the pace total.
    final newTotalMinutes = state.plan!.syllabusGoals.fold<int>(
      0,
      (sum, goal) {
        return sum + (goal.targetHoursPerDay.clamp(1, 8) * 60);
      },
    );
    ref.read(plannerProvider.notifier).adjustPace(
      newTotalMinutes.toDouble(),
      l10n,
    );
  }
}
