import 'package:flutter/material.dart';
import 'package:studyking/core/theme/app_theme.dart';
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
  final result = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      scrollable: true,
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
      actions: [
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
      ],
    ),
  );
  return result ?? false;
}
