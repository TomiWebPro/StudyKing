import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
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
            ('faint text', style.textFaint, 4.5),
            ('ornament', style.sand, 4.5),
            ('heading', style.camel, 4.5),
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
        expect(large.textTheme.bodyLarge!.fontFamily, R99Type.text);
        expect(large.textTheme.displayLarge!.fontFamily, R99Type.family);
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

  test('ink reads on every shade of paper', () {
    const paper = R99Style.paperDay;
    for (final ground in [
      paper.paper,
      R99Style.night.paper,
      // The far corner of a sheet, and the strip of a message.
      Color.lerp(paper.paper, const Color(0xFFC9B48F), 0.32)!,
      const Color(0xFFF2E9E4),
    ]) {
      for (final (role, color, floor) in [
        ('ink', paper.ink, 7.0),
        ('text', paper.text, 7.0),
        ('muted text', paper.textMuted, 4.5),
        ('accent', paper.accentText, 4.5),
        ('rust', R99Style.rustOnPaper, 3.8),
        ('pending', paper.pending, 4.5),
        ('alarm', paper.alarm, 4.5),
        ('positive', paper.positive, 4.5),
      ]) {
        expect(
          _contrast(color, ground),
          greaterThanOrEqualTo(floor),
          reason: '$role on $ground',
        );
      }
    }
  });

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

  test('changing the theme never meets a colour it cannot blend', () {
    final themes = [
      for (final brightness in Brightness.values)
        AppTheme.archive1999Theme(brightness: brightness),
      AppTheme.lightTheme(),
      AppTheme.darkTheme(),
    ];
    for (final from in themes) {
      for (final to in themes) {
        expect(() => ThemeData.lerp(from, to, 0.5), returnsNormally);
      }
    }
  });

  group('the broken hairline', () {
    const rect = Rect.fromLTWH(10, 20, 400, 60);
    const border = R99RuleBorder(color: Color(0xFF112233));

    test('runs along the top and breaks before its end', () {
      expect(
        (Canvas canvas) => border.paint(canvas, rect),
        paints
          ..line(p1: const Offset(10, 20.5), p2: const Offset(364, 20.5))
          ..line()
          ..line(p2: const Offset(410, 20.5)),
      );
    });

    test('starts from the other side in right-to-left layouts', () {
      expect(
        (Canvas canvas) =>
            border.paint(canvas, rect, textDirection: TextDirection.rtl),
        paints
          ..line(p1: const Offset(410, 20.5), p2: const Offset(56, 20.5))
          ..line()
          ..line(p2: const Offset(10, 20.5)),
      );
    });
  });

  test('a frame never closes at its corners', () {
    const border = R99FrameBorder(side: BorderSide(), gap: 9);
    expect(
      (Canvas canvas) =>
          border.paint(canvas, const Rect.fromLTWH(0, 0, 200, 100)),
      paints
        ..line(p1: const Offset(9.5, 0.5), p2: const Offset(190.5, 0.5))
        ..line(p1: const Offset(9.5, 99.5), p2: const Offset(190.5, 99.5))
        ..line(p1: const Offset(0.5, 9.5), p2: const Offset(0.5, 90.5))
        ..line(p1: const Offset(199.5, 9.5), p2: const Offset(199.5, 90.5)),
    );
  });

  test('a printed button carries its marks only where they fit', () {
    const mark = Color(0xFF112233);
    expect(
      (Canvas canvas) =>
          paintPrintMarks(canvas, const Rect.fromLTWH(0, 0, 160, 48), mark),
      paints
        ..path()
        ..path()
        ..rect(),
    );
    expect(
      (Canvas canvas) =>
          paintPrintMarks(canvas, const Rect.fromLTWH(0, 0, 48, 48), mark),
      paintsNothing,
    );
  });

  test('the shape of a button leaves room for its shadow and its ring', () {
    const rect = Rect.fromLTWH(0, 0, 160, 48);
    const border = R99ReachBorder();
    expect(border.getOuterPath(rect).contains(const Offset(-6, 24)), isTrue);
    expect(border.getInnerPath(rect).contains(const Offset(-6, 24)), isFalse);
    // On the way from another interface it still has that one's colour, which
    // would fill the room.
    for (final between in [
      ShapeBorder.lerp(const RoundedRectangleBorder(), border, 0.5)!,
      ShapeBorder.lerp(border, const RoundedRectangleBorder(), 0.5)!,
    ]) {
      expect(
        between.getOuterPath(rect).contains(const Offset(-6, 24)),
        isFalse,
      );
    }
  });

  test('a tab has light on its upper edge, a tray has shade under it', () {
    const rect = Rect.fromLTWH(0, 0, 80, 40);
    const line = BorderSide(color: Color(0xFF445566));
    expect(
      (Canvas canvas) => const R99TabBorder(
        side: line,
        light: Color(0x44FFFFFF),
      ).paint(canvas, rect),
      paints
        ..rect(
          rect: const Rect.fromLTWH(0, 0, 80, 0.75),
          color: const Color(0x44FFFFFF),
        )
        ..rect(rect: const Rect.fromLTWH(0, 39, 80, 1), color: line.color),
    );
    expect(
      (Canvas canvas) => const R99TrayBorder(
        side: line,
        shade: Color(0x44000000),
      ).paint(canvas, rect),
      paints
        ..rect(rect: const Rect.fromLTWH(0, 0, 80, 3))
        ..rect(rect: const Rect.fromLTWH(0, 0, 3, 40))
        ..rect(rect: const Rect.fromLTWH(0.5, 0.5, 79, 39)),
    );
  });
}
