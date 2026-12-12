import 'package:flutter/material.dart';

void showSuccessSnackBar(BuildContext context, String message) {
  final cs = Theme.of(context).colorScheme;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(message, style: TextStyle(color: cs.onPrimaryContainer)),
      backgroundColor: cs.primaryContainer,
      behavior: SnackBarBehavior.floating,
      width: MediaQuery.sizeOf(context).width > 452 ? 420 : null,
    ),
  );
}

void showErrorSnackBar(BuildContext context, String message) {
  final cs = Theme.of(context).colorScheme;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(message, style: TextStyle(color: cs.onErrorContainer)),
      backgroundColor: cs.errorContainer,
      behavior: SnackBarBehavior.floating,
      width: MediaQuery.sizeOf(context).width > 452 ? 420 : null,
    ),
  );
}

void showInfoSnackBar(BuildContext context, String message) {
  final cs = Theme.of(context).colorScheme;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(message, style: TextStyle(color: cs.onTertiaryContainer)),
      backgroundColor: cs.tertiaryContainer,
      behavior: SnackBarBehavior.floating,
      width: MediaQuery.sizeOf(context).width > 452 ? 420 : null,
    ),
  );
}
