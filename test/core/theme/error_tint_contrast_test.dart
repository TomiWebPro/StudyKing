import 'dart:math' as math;

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/theme/app_theme.dart';

double _ratio(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return (math.max(x, y) + .05) / (math.min(x, y) + .05);
}

void main() {
  // The tinted error notes put `error` text on a 30% `errorContainer` (#251).
  for (final (name, theme) in [
    ('light', AppTheme.lightTheme()),
    ('dark', AppTheme.darkTheme()),
    ('high-contrast light', AppTheme.highContrastLightTheme()),
    ('high-contrast dark', AppTheme.highContrastDarkTheme()),
  ]) {
    test('error text on the tinted error note is readable in $name', () {
      final colors = theme.colorScheme;
      for (final under in [
        theme.scaffoldBackgroundColor,
        theme.cardTheme.color ?? colors.surface,
        theme.dialogTheme.backgroundColor ?? colors.surface,
      ]) {
        final tint = Color.alphaBlend(
          colors.errorContainer.withValues(alpha: .3),
          under,
        );
        expect(_ratio(colors.error, tint), greaterThanOrEqualTo(4.5));
      }
      expect(
        _ratio(colors.onErrorContainer, colors.errorContainer),
        greaterThanOrEqualTo(4.5),
      );
    });
  }
}
