import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/theme/r99_shapes.dart';
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/theme/r99_theme.dart';

double _contrast(Color foreground, Color background) {
  final a = Color.alphaBlend(foreground, background).computeLuminance() + 0.05;
  final b = background.computeLuminance() + 0.05;
  return a > b ? a / b : b / a;
}

void main() {
  for (final brightness in Brightness.values) {
    group('1999 ${brightness.name}', () {
      final style = R99Style.forBrightness(brightness);
      final theme = AppTheme.archive1999Theme(brightness: brightness);
      final grounds = {
        'background': style.background,
        'deep background': style.backgroundDeep,
        'panel': Color.alphaBlend(style.panel, style.background),
        'dialog': style.panelSolid,
      };

      test('text reads on every ground', () {
        for (final MapEntry(key: name, value: ground) in grounds.entries) {
          for (final (role, color, floor) in [
            ('text', style.text, 7.0),
            ('muted text', style.textMuted, 4.5),
            ('accent text', style.accentText, 4.5),
            ('positive', style.positive, 4.5),
            ('middling', style.middling, 4.5),
            ('pending', style.pending, 4.5),
            ('alarm', style.alarm, 4.5),
          ]) {
            expect(
              _contrast(color, ground),
              greaterThanOrEqualTo(floor),
              reason: '$role on $name',
            );
          }
        }
      });

      test('paired scheme colours read on each other', () {
        final scheme = R99Theme.scheme(brightness);
        for (final (name, foreground, background) in [
          ('primary', scheme.onPrimary, scheme.primary),
          (
            'primaryContainer',
            scheme.onPrimaryContainer,
            scheme.primaryContainer,
          ),
          ('secondary', scheme.onSecondary, scheme.secondary),
          (
            'secondaryContainer',
            scheme.onSecondaryContainer,
            scheme.secondaryContainer,
          ),
          ('tertiary', scheme.onTertiary, scheme.tertiary),
          (
            'tertiaryContainer',
            scheme.onTertiaryContainer,
            scheme.tertiaryContainer,
          ),
          ('error', scheme.onError, scheme.error),
          ('errorContainer', scheme.onErrorContainer, scheme.errorContainer),
          ('inverse', scheme.onInverseSurface, scheme.inverseSurface),
          ('filled button', style.onAccent, style.accent),
        ]) {
          expect(
            _contrast(foreground, background),
            greaterThanOrEqualTo(4.5),
            reason: name,
          );
        }
      });

      test('carries the style next to the touch-target setting', () {
        final large = AppTheme.archive1999Theme(
          brightness: brightness,
          largeTouchTargets: true,
        );
        expect(large.extension<R99Style>(), style);
        expect(
          large.extension<AppTouchTargetsExtension>()?.largeTouchTargets,
          isTrue,
        );
        expect(
          large.filledButtonTheme.style?.minimumSize?.resolve({}),
          const Size(56, 56),
        );
      });

      test('follows the font size setting', () {
        final large = AppTheme.archive1999Theme(
          brightness: brightness,
          fontSize: 24,
        );
        expect(
          large.textTheme.bodyLarge!.fontSize,
          theme.textTheme.bodyLarge!.fontSize! * 24 / 16,
        );
        expect(large.textTheme.bodyLarge!.fontFamily, R99Type.family);
      });

      test('two builds with the same settings are equal', () {
        // Unequal themes would rebuild every dependent on each app rebuild.
        expect(AppTheme.archive1999Theme(brightness: brightness), theme);
      });

      test('pages are transparent so the backdrop shows', () {
        expect(theme.scaffoldBackgroundColor, Colors.transparent);
        expect(theme.dialogTheme.backgroundColor, style.panelSolid);
        expect(theme.dialogTheme.backgroundColor!.a, 1);
      });
    });
  }

  test('the regular themes do not carry the 1999 style', () {
    for (final theme in [
      AppTheme.lightTheme(),
      AppTheme.darkTheme(),
      AppTheme.highContrastLightTheme(),
      AppTheme.highContrastDarkTheme(),
    ]) {
      expect(theme.extension<R99Style>(), isNull);
    }
  });

  group('R99CutBorder', () {
    const rect = Rect.fromLTWH(0, 0, 100, 60);
    const border = R99CutBorder(cut: 20);

    test('cuts the top end corner and keeps the other three', () {
      final path = border.getOuterPath(rect, textDirection: TextDirection.ltr);
      expect(path.contains(const Offset(97, 3)), isFalse);
      for (final corner in const [
        Offset(1, 1),
        Offset(1, 59),
        Offset(99, 59),
      ]) {
        expect(path.contains(corner), isTrue, reason: '$corner');
      }
    });

    test('mirrors the cut in right-to-left layouts', () {
      final path = border.getOuterPath(rect, textDirection: TextDirection.rtl);
      expect(path.contains(const Offset(3, 3)), isFalse);
      expect(path.contains(const Offset(99, 1)), isTrue);
    });

    test('never cuts more than half of a small control', () {
      final path = const R99CutBorder(
        cut: 40,
      ).getOuterPath(const Rect.fromLTWH(0, 0, 20, 20));
      expect(path.contains(const Offset(2, 2)), isTrue);
      expect(path.contains(const Offset(18, 18)), isTrue);
    });
  });
}
