import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/theme/n77_style.dart';
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/theme/room_behind.dart';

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
///
/// Inside a room (the R99 archive or the 2077 city) the message renders as
/// the paper strip with the kind's mark instead of the Material container
/// colors.
void showAppSnackBar(
  BuildContext context,
  String message, {
  AppSnackBarKind kind = AppSnackBarKind.info,
  SnackBarAction? action,
  Duration? duration,
}) {
  final colorScheme = Theme.of(context).colorScheme;
  // The archive keeps the established R99 paper marks (pinned by
  // test/core/widgets/r99/r99_paper_test.dart); the Material variant carries
  // the semantic icon.
  final (background, foreground, icon, markIcon, markColor) = switch (kind) {
    AppSnackBarKind.success => (
      colorScheme.primaryContainer,
      colorScheme.onPrimaryContainer,
      Icons.check_circle_outline,
      Icons.check,
      R99Style.paperDay.positive,
    ),
    AppSnackBarKind.error => (
      colorScheme.errorContainer,
      colorScheme.onErrorContainer,
      Icons.error_outline,
      Icons.error_outline,
      R99Style.paperDay.alarm,
    ),
    AppSnackBarKind.info => (
      colorScheme.tertiaryContainer,
      colorScheme.onTertiaryContainer,
      Icons.info_outline,
      Icons.info_outline,
      R99Style.rustOnPaper,
    ),
  };
  final width = MediaQuery.sizeOf(context).width > 452 ? 420.0 : null;
  final city = N77Style.maybeOf(context);
  final stripMarkColor = city == null
      ? markColor
      : switch (kind) {
          AppSnackBarKind.success => city.good,
          AppSnackBarKind.error => city.danger,
          AppSnackBarKind.info => city.signalText,
        };
  final inRoom = hasRoomBehind(context);
  final recoloredAction = action == null
      ? null
      : SnackBarAction(
          label: action.label,
          onPressed: action.onPressed,
          textColor: inRoom ? stripMarkColor : foreground,
        );
  ScaffoldMessenger.of(context).showSnackBar(
    !inRoom
        ? SnackBar(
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
            width: width,
            action: recoloredAction,
            duration: duration ?? const Duration(seconds: 4),
          )
        // Every message is the same strip; the mark tells them apart.
        : SnackBar(
            content: Row(
              spacing: 12,
              children: [
                Icon(markIcon, color: stripMarkColor, size: 20),
                Expanded(child: Text(message)),
              ],
            ),
            behavior: SnackBarBehavior.floating,
            width: width,
            action: recoloredAction,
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
