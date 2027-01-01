import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/utils/color_utils.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/l10n/generated/app_localizations_en.dart';

void main() {
  group('ColorUtils', () {
    test('defaultColor is blue', () {
      expect(ColorUtils.defaultColor.toARGB32(), 0xFF2196F3);
    });

    test('defaultColorHex is correct', () {
      expect(ColorUtils.defaultColorHex, '#2196F3');
    });

    test('availableColors has 9 colors', () {
      expect(ColorUtils.availableColors.length, 9);
    });

    group('contrastingTextColor', () {
      double contrastRatio(Color a, Color b) {
        final la = a.computeLuminance();
        final lb = b.computeLuminance();
        final lighter = la > lb ? la : lb;
        final darker = la > lb ? lb : la;
        return (lighter + 0.05) / (darker + 0.05);
      }

      test('picks higher-contrast ink for mid-tone colours', () {
        expect(
          ColorUtils.contrastingTextColor(ColorUtils.stringToColor('#4CAF50')),
          Colors.black,
        );
        expect(
          ColorUtils.contrastingTextColor(ColorUtils.stringToColor('#FF9800')),
          Colors.black,
        );
      });

      test('every availableColor gets ink with contrast >= 4.5:1', () {
        for (final hex in ColorUtils.availableColors) {
          final background = ColorUtils.stringToColor(hex);
          final ink = ColorUtils.contrastingTextColor(background);
          expect(
            contrastRatio(background, ink),
            greaterThanOrEqualTo(4.5),
            reason: '$hex with ink $ink',
          );
        }
      });
    });

    group('contrastRatio', () {
      test('black on white is the WCAG maximum 21:1', () {
        expect(
          ColorUtils.contrastRatio(Colors.black, Colors.white),
          closeTo(21, 0.01),
        );
      });

      test('a colour against itself is 1:1', () {
        final color = ColorUtils.stringToColor('#FFC107');
        expect(ColorUtils.contrastRatio(color, color), closeTo(1, 0.001));
      });

      test('is symmetric', () {
        final a = ColorUtils.stringToColor('#2196F3');
        final b = ColorUtils.stringToColor('#FFC107');
        expect(
          ColorUtils.contrastRatio(a, b),
          closeTo(ColorUtils.contrastRatio(b, a), 0.0001),
        );
      });
    });

    group('contrastingTextColorFor', () {
      test('single background matches contrastingTextColor', () {
        for (final hex in ColorUtils.availableColors) {
          final background = ColorUtils.stringToColor(hex);
          expect(
            ColorUtils.contrastingTextColorFor([background]),
            ColorUtils.contrastingTextColor(background),
            reason: hex,
          );
        }
      });

      test('keeps >= 4.5:1 on the worse of two gradient stops', () {
        final backgrounds = [
          ColorUtils.stringToColor('#00BCD4').withValues(alpha: 0.8),
          ColorUtils.stringToColor('#00BCD4').withValues(alpha: 0.6),
        ];
        final ink = ColorUtils.contrastingTextColorFor(backgrounds);
        for (final background in backgrounds) {
          expect(
            ColorUtils.contrastRatio(ink, background),
            greaterThanOrEqualTo(4.5),
          );
        }
      });
    });

    group('subjectHeroBackgrounds', () {
      test('mirrors the hero gradient: 0.8/0.6 subject tint over the app-bar tint', () {
        final subjectColor = ColorUtils.stringToColor('#FFC107');
        const surface = Color(0xFFFEF7FF);
        final base = Color.alphaBlend(
          subjectColor.withValues(alpha: 0.1),
          surface,
        );
        expect(
          ColorUtils.subjectHeroBackgrounds(subjectColor, surface),
          [
            Color.alphaBlend(subjectColor.withValues(alpha: 0.8), base),
            Color.alphaBlend(subjectColor.withValues(alpha: 0.6), base),
          ],
        );
      });

      test('high contrast collapses to the solid subject colour', () {
        final subjectColor = ColorUtils.stringToColor('#4CAF50');
        expect(
          ColorUtils.subjectHeroBackgrounds(
            subjectColor,
            Colors.white,
            highContrast: true,
          ),
          [subjectColor],
        );
      });

      for (final brightness in Brightness.values) {
        test('hero ink keeps >= 3:1 for every availableColor ($brightness)', () {
          final theme = brightness == Brightness.light
              ? AppTheme.lightTheme()
              : AppTheme.darkTheme();
          final surface = theme.colorScheme.surface;
          // The avatar initial sits on the surface-backed circle, the
          // overflow icon sits on the hero decoration: both must clear 3:1
          // (WCAG 1.4.3/1.4.11 for large text and icons).
          final avatarInk = ColorUtils.contrastingTextColor(surface);
          expect(
            ColorUtils.contrastRatio(avatarInk, surface),
            greaterThanOrEqualTo(3.0),
            reason: 'avatar initial on $surface ($brightness)',
          );
          for (final hex in ColorUtils.availableColors) {
            final subjectColor = ColorUtils.stringToColor(hex);
            for (final highContrast in [false, true]) {
              final backgrounds = ColorUtils.subjectHeroBackgrounds(
                subjectColor,
                surface,
                highContrast: highContrast,
              );
              final ink = ColorUtils.contrastingTextColorFor(backgrounds);
              for (final background in backgrounds) {
                expect(
                  ColorUtils.contrastRatio(ink, background),
                  greaterThanOrEqualTo(3.0),
                  reason: '$hex $brightness highContrast=$highContrast '
                      'ink=$ink bg=$background',
                );
              }
            }
          }
        });
      }
    });

    group('stringToColor', () {
      test('parses valid hex color', () {
        final color = ColorUtils.stringToColor('#2196F3');
        expect(color.toARGB32(), 0xFF2196F3);
      });

      test('parses hex without hash', () {
        final color = ColorUtils.stringToColor('4CAF50');
        expect(color.toARGB32(), 0xFF4CAF50);
      });

      test('returns default color for invalid input', () {
        final color = ColorUtils.stringToColor('not-a-color');
        expect(color, ColorUtils.defaultColor);
      });

      test('returns default color for empty string', () {
        final color = ColorUtils.stringToColor('');
        expect(color, ColorUtils.defaultColor);
      });

      test('parses 3-char hex shorthand', () {
        final color = ColorUtils.stringToColor('#FFF');
        expect(color.toARGB32(), 0xFFFFFFFF);
      });

      test('expands 3-char hex shorthand per nibble', () {
        final color = ColorUtils.stringToColor('#F08');
        expect(color.toARGB32(), 0xFFFF0088);
      });

      test('parses hex with alpha channel', () {
        final color = ColorUtils.stringToColor('#FF2196F3');
        expect(color.toARGB32(), equals(0xFF2196F3));
      });

      test('parses boundary value black', () {
        final color = ColorUtils.stringToColor('#000000');
        expect(color.toARGB32(), 0xFF000000);
      });

      test('parses boundary value white', () {
        final color = ColorUtils.stringToColor('#FFFFFF');
        expect(color.toARGB32(), 0xFFFFFFFF);
      });

      test('returns default color for overlong hex', () {
        final color = ColorUtils.stringToColor('#1234567890ABCDEF');
        expect(color, ColorUtils.defaultColor);
      });

      test('returns default color for unsupported length', () {
        expect(ColorUtils.stringToColor('#FFFFF'), ColorUtils.defaultColor);
        expect(ColorUtils.stringToColor('#FFFFFFF'), ColorUtils.defaultColor);
      });

      test('returns default for null-like empty after hash', () {
        final color = ColorUtils.stringToColor('#');
        expect(color, ColorUtils.defaultColor);
      });
    });

    group('getColorLabel', () {
      test('returns Blue for #2196F3', () {
        expect(ColorUtils.getColorLabel('#2196F3'), 'Blue');
      });

      test('returns Green for #4CAF50', () {
        expect(ColorUtils.getColorLabel('#4CAF50'), 'Green');
      });

      test('returns Orange for #FF9800', () {
        expect(ColorUtils.getColorLabel('#FF9800'), 'Orange');
      });

      test('returns Purple for #9C27B0', () {
        expect(ColorUtils.getColorLabel('#9C27B0'), 'Purple');
      });

      test('returns Pink for #E91E63', () {
        expect(ColorUtils.getColorLabel('#E91E63'), 'Pink');
      });

      test('returns Cyan for #00BCD4', () {
        expect(ColorUtils.getColorLabel('#00BCD4'), 'Cyan');
      });

      test('returns Amber for #FFC107', () {
        expect(ColorUtils.getColorLabel('#FFC107'), 'Amber');
      });

      test('returns Deep Orange for #FF5722', () {
        expect(ColorUtils.getColorLabel('#FF5722'), 'Deep Orange');
      });

      test('returns Blue Grey for #607D8B', () {
        expect(ColorUtils.getColorLabel('#607D8B'), 'Blue Grey');
      });

      test('returns hex string for unknown color', () {
        expect(ColorUtils.getColorLabel('#FFFFFF'), '#FFFFFF');
      });

      test('returns localized label when l10n provided', () {
        final l10n = AppLocalizationsEn();
        expect(ColorUtils.getColorLabel('#2196F3', l10n: l10n), l10n.colorBlue);
        expect(ColorUtils.getColorLabel('#4CAF50', l10n: l10n), l10n.colorGreen);
        expect(ColorUtils.getColorLabel('#FF9800', l10n: l10n), l10n.colorOrange);
      });

      test('returns hex string for unknown color with l10n', () {
        final l10n = AppLocalizationsEn();
        expect(ColorUtils.getColorLabel('#AABBCC', l10n: l10n), '#AABBCC');
      });

      test('returns default label for null l10n', () {
        expect(ColorUtils.getColorLabel('#2196F3', l10n: null), 'Blue');
      });
    });

    group('contrastRatio', () {
      test('black on white is the maximum 21:1', () {
        expect(ColorUtils.contrastRatio(Colors.black, Colors.white), closeTo(21, 0.01));
      });

      test('identical colours are 1:1', () {
        expect(ColorUtils.contrastRatio(Colors.blue, Colors.blue), closeTo(1, 0.001));
      });

      test('is symmetric', () {
        expect(
          ColorUtils.contrastRatio(Colors.orange, Colors.black),
          closeTo(ColorUtils.contrastRatio(Colors.black, Colors.orange), 1e-9),
        );
      });
    });

    group('contrastingPalette', () {
      test('drops candidates below the minimum contrast', () {
        expect(
          ColorUtils.contrastingPalette([Colors.black, Colors.white], Colors.white),
          [Colors.black],
        );
      });

      test('keeps original order and honours a custom threshold', () {
        expect(
          ColorUtils.contrastingPalette(
            [Colors.red, Colors.green, Colors.blue],
            Colors.white,
            minContrast: 1.0,
          ),
          [Colors.red, Colors.green, Colors.blue],
        );
      });
    });
  });
}
