import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/features/sessions/services/study_cap_guard.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

/// Pre-session Daily Study Cap gate shared by practice, exam and tutor
/// entry points (#3945).
///
/// Returns true when the session may start. A failed cap read is never
/// treated as "no cap": the student is asked to retry or cancel. When the
/// cap is already reached (or starting would exceed it) the student may
/// explicitly continue or cancel.
Future<bool> enforceStudyCapBeforeStart(
  BuildContext context, {
  required StudyCapGuard guard,
  int additionalMinutes = 0,
  int plannedMinutes = 0,
}) async {
  while (true) {
    final result = await guard.checkBeforeStart(
      additionalMinutes: additionalMinutes,
    );
    if (!context.mounted) return false;
    final l10n = AppLocalizations.of(context)!;

    if (result.isFailure) {
      final retry = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(l10n.somethingWentWrong),
          content: Text(l10n.errorOccurred),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(l10n.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(l10n.retry),
            ),
          ],
        ),
      );
      if (retry == true) continue;
      return false;
    }

    final decision = result.data!;
    if (!decision.capReached) return true;

    final remaining = decision.remainingMinutes < 0
        ? 0
        : decision.remainingMinutes;
    final proceed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.dailyCapWarningTitle),
        // Surfaces without a fixed duration (practice) get the plain
        // "daily limit reached" body instead of "0 min selected".
        content: Text(
          plannedMinutes > 0
              ? l10n.dailyCapWarningBody(plannedMinutes, remaining)
              : l10n.dailyLimitReachedBody,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(l10n.continueAnyway),
          ),
        ],
      ),
    );
    return proceed == true;
  }
}

/// Mid-session Daily Study Cap check shared by the surfaces that track their
/// own elapsed time (#3945).
///
/// Returns true to keep studying, false when the student chose to end the
/// session (or the cap state stayed unknown). A failed read fails closed:
/// the student is offered Retry or End Session instead of silently
/// continuing past the overwork limit (#1288).
Future<bool> enforceStudyCapMidSession(
  BuildContext context, {
  required StudyCapGuard guard,
  required Duration elapsed,
}) async {
  while (true) {
    final result = await guard.isMidSessionCapExceeded(
      currentSessionElapsed: elapsed,
    );
    if (!context.mounted) return true;
    final l10n = AppLocalizations.of(context)!;

    if (result.isFailure) {
      final retry = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(l10n.somethingWentWrong),
          content: Text(l10n.errorOccurred),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(l10n.endSession),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(l10n.retry),
            ),
          ],
        ),
      );
      if (retry == true) continue;
      return false;
    }

    if (result.data != true) return true;

    final keepGoing = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.dailyLimitReached),
        content: Text(l10n.dailyLimitReachedBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(l10n.endSession),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(l10n.continueAnyway),
          ),
        ],
      ),
    );
    // Only the End Session button ends it; a dismissal is not a choice
    // (#4141).
    return keepGoing != false;
  }
}
