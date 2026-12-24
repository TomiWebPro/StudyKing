import 'package:flutter/material.dart';
import 'package:studyking/core/theme/n77_style.dart';
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/theme/room_behind.dart';

void showSuccessSnackBar(BuildContext context, String message) {
  final cs = Theme.of(context).colorScheme;
  _show(
    context,
    message,
    background: cs.primaryContainer,
    foreground: cs.onPrimaryContainer,
    mark: (Icons.check, R99Style.paperDay.positive, _good),
  );
}

void showErrorSnackBar(BuildContext context, String message) {
  final cs = Theme.of(context).colorScheme;
  _show(
    context,
    message,
    background: cs.errorContainer,
    foreground: cs.onErrorContainer,
    mark: (Icons.error_outline, R99Style.paperDay.alarm, _danger),
  );
}

void showInfoSnackBar(BuildContext context, String message) {
  final cs = Theme.of(context).colorScheme;
  _show(
    context,
    message,
    background: cs.tertiaryContainer,
    foreground: cs.onTertiaryContainer,
    mark: (Icons.info_outline, R99Style.rustOnPaper, _signal),
  );
}

Color _good(N77Style style) => style.good;
Color _danger(N77Style style) => style.danger;
Color _signal(N77Style style) => style.signalText;

void _show(
  BuildContext context,
  String message, {
  required Color background,
  required Color foreground,
  required (IconData, Color, Color Function(N77Style)) mark,
}) {
  final width = MediaQuery.sizeOf(context).width > 452 ? 420.0 : null;
  final city = N77Style.maybeOf(context);
  ScaffoldMessenger.of(context).showSnackBar(
    !hasRoomBehind(context)
        ? SnackBar(
            content: Text(message, style: TextStyle(color: foreground)),
            backgroundColor: background,
            behavior: SnackBarBehavior.floating,
            width: width,
          )
        // Every message is the same strip; the mark tells them apart.
        : SnackBar(
            content: Row(
              spacing: 12,
              children: [
                Icon(
                  mark.$1,
                  color: city == null ? mark.$2 : mark.$3(city),
                  size: 20,
                ),
                Expanded(child: Text(message)),
              ],
            ),
            behavior: SnackBarBehavior.floating,
            width: width,
          ),
  );
}
