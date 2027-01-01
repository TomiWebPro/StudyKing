import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/widgets/r99/r99_paper.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

/// Shows a confirmation dialog and resolves to whether the user confirmed.
///
/// [destructive] is required so every caller decides explicitly whether the
/// action is destructive: destructive confirmations always render one anatomy
/// - an error-tinted warning icon beside the title, the cancel action first,
/// and an error-filled confirm action with `onError` content (#283).
Future<bool> showConfirmationDialog(
  BuildContext context, {
  required String title,
  required String message,
  required bool destructive,
  String? confirmLabel,
  String? cancelLabel,
}) async {
  final l10n = AppLocalizations.of(context);
  List<Widget> answers(BuildContext ctx) => [
    TextButton(
      onPressed: () => Navigator.of(ctx).pop(false),
      child: Text(cancelLabel ?? l10n?.cancel ?? 'Cancel'),
    ),
    if (destructive)
      FilledButton(
        style: AppTheme.destructiveButtonStyle(ctx),
        onPressed: () => Navigator.of(ctx).pop(true),
        child: Text(confirmLabel ?? l10n?.delete ?? 'Delete'),
      )
    else
      TextButton(
        onPressed: () => Navigator.of(ctx).pop(true),
        child: Text(confirmLabel ?? l10n?.confirm ?? 'Confirm'),
      ),
  ];
  if (R99Style.maybeOf(context) != null) {
    final answer = await R99Notice.show<bool>(
      context,
      notice: R99Notice(title: title, message: message, actions: answers),
    );
    return answer ?? false;
  }
  final result = await showDialog<bool>(
    context: context,
    builder: (ctx) {
      // Enlarged text on a phone needs the width that margins would take.
      final tight =
          MediaQuery.sizeOf(ctx).width < 600 &&
          MediaQuery.textScalerOf(ctx).scale(16) > 20;
      return AlertDialog(
      scrollable: true,
      insetPadding: tight
          ? const EdgeInsets.symmetric(horizontal: 12, vertical: 24)
          : null,
      titlePadding: tight ? const EdgeInsets.fromLTRB(16, 16, 16, 0) : null,
      contentPadding: tight ? const EdgeInsets.all(16) : null,
      actionsPadding: tight ? const EdgeInsets.fromLTRB(16, 0, 16, 16) : null,
      constraints: MediaQuery.sizeOf(ctx).width >= 640
          ? const BoxConstraints.tightFor(width: 560)
          : null,
      title: destructive
          ? Row(
              children: [
                Icon(
                  Icons.warning_amber_rounded,
                  color: Theme.of(ctx).colorScheme.error,
                ),
                const SizedBox(width: 12),
                Expanded(child: Text(title)),
              ],
            )
          : Text(title),
      content: Text(message),
      actions: answers(ctx),
      );
    },
  );
  return result ?? false;
}
