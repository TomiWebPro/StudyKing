import 'package:flutter/material.dart';
import 'package:studyking/core/theme/r99_style.dart';

void showSuccessSnackBar(BuildContext context, String message) {
  final cs = Theme.of(context).colorScheme;
  _show(
    context,
    message,
    background: cs.primaryContainer,
    foreground: cs.onPrimaryContainer,
    mark: (Icons.check, R99Style.paperDay.positive),
  );
}

void showErrorSnackBar(BuildContext context, String message) {
  final cs = Theme.of(context).colorScheme;
  _show(
    context,
    message,
    background: cs.errorContainer,
    foreground: cs.onErrorContainer,
    mark: (Icons.error_outline, R99Style.paperDay.alarm),
  );
}

void showInfoSnackBar(BuildContext context, String message) {
  final cs = Theme.of(context).colorScheme;
  _show(
    context,
    message,
    background: cs.tertiaryContainer,
    foreground: cs.onTertiaryContainer,
    mark: (Icons.info_outline, R99Style.rustOnPaper),
  );
}

void _show(
  BuildContext context,
  String message, {
  required Color background,
  required Color foreground,
  required (IconData, Color) mark,
}) {
  final width = MediaQuery.sizeOf(context).width > 452 ? 420.0 : null;
  final archive = R99Style.maybeOf(context);
  ScaffoldMessenger.of(context).showSnackBar(
    archive == null
        ? SnackBar(
            content: Text(message, style: TextStyle(color: foreground)),
            backgroundColor: background,
            behavior: SnackBarBehavior.floating,
            width: width,
          )
        // Every message is the same strip of paper; the mark tells them apart.
        : SnackBar(
            content: Row(
              spacing: 12,
              children: [
                Icon(mark.$1, color: mark.$2, size: 20),
                Expanded(child: Text(message)),
              ],
            ),
            behavior: SnackBarBehavior.floating,
            width: width,
          ),
  );
}
