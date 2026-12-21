import 'package:flutter/material.dart';

/// Semantic meaning of a snackbar message.
///
/// The kind drives the container/on-container color pair and the leading
/// icon, so a success, a failure and an informational message never render
/// identically.
enum AppSnackBarKind { success, error, info }

/// Single entry point for app snackbars.
///
/// Renders a floating snackbar with a semantic leading icon, the matching
/// Material container/on-container color pair, an optional [action] and a
/// width capped at 420 logical pixels on wide windows (centered by the
/// [SnackBar] itself when [SnackBar.width] is set).
void showAppSnackBar(
  BuildContext context,
  String message, {
  AppSnackBarKind kind = AppSnackBarKind.info,
  SnackBarAction? action,
  Duration? duration,
}) {
  final colorScheme = Theme.of(context).colorScheme;
  final (background, foreground, icon) = switch (kind) {
    AppSnackBarKind.success => (
      colorScheme.primaryContainer,
      colorScheme.onPrimaryContainer,
      Icons.check_circle_outline,
    ),
    AppSnackBarKind.error => (
      colorScheme.errorContainer,
      colorScheme.onErrorContainer,
      Icons.error_outline,
    ),
    AppSnackBarKind.info => (
      colorScheme.tertiaryContainer,
      colorScheme.onTertiaryContainer,
      Icons.info_outline,
    ),
  };
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Row(
        children: [
          Icon(icon, color: foreground),
          const SizedBox(width: 12),
          Expanded(
            child: Text(message, style: TextStyle(color: foreground)),
          ),
        ],
      ),
      backgroundColor: background,
      behavior: SnackBarBehavior.floating,
      width: MediaQuery.sizeOf(context).width > 452 ? 420 : null,
      action: action == null
          ? null
          : SnackBarAction(
              label: action.label,
              onPressed: action.onPressed,
              textColor: foreground,
            ),
      duration: duration ?? const Duration(seconds: 4),
    ),
  );
}

void showSuccessSnackBar(BuildContext context, String message) {
  showAppSnackBar(context, message, kind: AppSnackBarKind.success);
}

void showErrorSnackBar(BuildContext context, String message) {
  showAppSnackBar(context, message, kind: AppSnackBarKind.error);
}

void showInfoSnackBar(BuildContext context, String message) {
  showAppSnackBar(context, message, kind: AppSnackBarKind.info);
}
