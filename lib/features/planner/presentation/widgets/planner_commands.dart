import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/widgets/dialog_utils.dart';
import '../../../../l10n/generated/app_localizations.dart';

/// The planner actions that rewrite the stored plan.
enum PlannerCommand { redistribute, extend, regenerate }

/// The one confirmation every entry point (app bar, adherence banner,
/// catch-up sheet) passes before a [PlannerCommand] runs (#2051). False on
/// cancel, so the caller writes nothing.
Future<bool> confirmPlannerCommand(
  BuildContext context,
  PlannerCommand command, {
  int extraDays = 0,
}) {
  final l10n = AppLocalizations.of(context)!;
  final (title, message) = switch (command) {
    PlannerCommand.redistribute => (
      l10n.redistribute,
      l10n.redistributeConfirm,
    ),
    PlannerCommand.extend => (
      l10n.catchUpExtend(extraDays),
      l10n.catchUpExtendHint(extraDays),
    ),
    PlannerCommand.regenerate => (
      l10n.regeneratePlan,
      l10n.regeneratePlanConfirm,
    ),
  };
  return showConfirmationDialog(
    context,
    title: title,
    message: message,
    confirmLabel: title,
    destructive: command == PlannerCommand.regenerate,
  );
}
