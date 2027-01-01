import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/theme/n77_shapes.dart';
import 'package:studyking/core/theme/n77_style.dart';

double _contrast(Color foreground, Color background) {
  final a = Color.alphaBlend(foreground, background).computeLuminance() + 0.05;
  final b = background.computeLuminance() + 0.05;
  return a > b ? a / b : b / a;
}

void main() {
  for (final brightness in Brightness.values) {
    group('2077 ${brightness.name}', () {
      final style = N77Style.forBrightness(brightness);
      final theme = AppTheme.city2077Theme(brightness: brightness);
      final grounds = {
        'ground': style.ground,
        'panel': style.panel,
        'raised panel': style.raised,
        'field': style.well,
      };

      test('text reads on every ground', () {
        for (final MapEntry(key: name, value: ground) in grounds.entries) {
          for (final (role, color, floor) in [
            ('text', style.text, 7.0),
            ('soft text', style.textSoft, 4.5),
            ('faint text', style.textFaint, 4.5),
            ('signal text', style.signalText, 4.5),
            ('good', style.good, 4.5),
            ('fair', style.fair, 4.5),
            ('low', style.low, 4.5),
            ('danger', style.danger, 4.5),
          ]) {
            expect(
              _contrast(color, ground),
              greaterThanOrEqualTo(floor),
              reason: '$role on $name',
            );
          }
        }
      });

      test('a colour somebody chose is made to be seen on a panel', () {
        for (final own in Colors.primaries) {
          expect(
            _contrast(style.inkOf(own), style.panel),
            greaterThanOrEqualTo(4.45),
            reason: '$own',
          );
        }
        expect(style.inkOf(const Color(0xFF2196F3)), style.signalText);
      });

      test('what can be used has an edge that is seen on every ground', () {
        for (final MapEntry(key: name, value: ground) in grounds.entries) {
          for (final (role, color) in [
            ('edge', style.lineStrong),
            ('signal', style.signal),
            ('focus', style.focus),
            ('edge of the main button', style.actEdge),
          ]) {
            expect(
              _contrast(color, ground),
              greaterThanOrEqualTo(3),
              reason: '$role on $name',
            );
          }
        }
      });

      test('ink reads on what is lit', () {
        final scheme = theme.colorScheme;
        for (final (name, foreground, background) in [
          ('main button', style.onAct, style.act),
          ('signal', style.onSignal, style.signal),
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
        ]) {
          expect(
            _contrast(foreground, background),
            greaterThanOrEqualTo(4.5),
            reason: name,
          );
        }
      });

      test('carries the style next to the touch-target setting', () {
        final large = AppTheme.city2077Theme(
          brightness: brightness,
          largeTouchTargets: true,
        );
        expect(large.extension<N77Style>(), style);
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
        final large = AppTheme.city2077Theme(
          brightness: brightness,
          fontSize: 24,
        );
        expect(
          large.textTheme.bodyLarge!.fontSize,
          theme.textTheme.bodyLarge!.fontSize! * 24 / 16,
        );
      });

      test('long text is in the face of the device, titles are not', () {
        final TextTheme(:bodyLarge, :bodyMedium, :displayLarge) =
            theme.textTheme;
        expect(bodyLarge!.fontFamily, isNot(N77Type.family));
        expect(bodyMedium!.fontFamily, isNot(N77Type.family));
        expect(displayLarge!.fontFamily, N77Type.family);
      });

      test('two builds with the same settings are equal', () {
        // Unequal themes would rebuild every dependent on each app rebuild.
        expect(AppTheme.city2077Theme(brightness: brightness), theme);
      });

      test('pages are transparent so the room shows', () {
        expect(theme.scaffoldBackgroundColor, Colors.transparent);
        expect(theme.dialogTheme.backgroundColor!.a, 1);
        expect(theme.dialogTheme.shape, isA<N77FrameBorder>());
      });

      test('can be blended with the standard theme', () {
        final standard = brightness == Brightness.dark
            ? AppTheme.darkTheme()
            : AppTheme.lightTheme();
        for (final (a, b) in [(standard, theme), (theme, standard)]) {
          expect(ThemeData.lerp(a, b, 0.5).colorScheme.brightness, brightness);
        }
      });
    });
  }

  test('night and day change places at once, never in between', () {
    expect(N77Style.night.lerp(N77Style.day, 0.49), N77Style.night);
    expect(N77Style.night.lerp(N77Style.day, 0.5), N77Style.day);
    expect(N77Style.night.lerp(null, 1), N77Style.night);
  });
}
