import 'package:flutter/material.dart';

/// Type, colour and motion tokens of the experimental 1999 interface.
///
/// The token values and the rules they encode (one rust accent used for lines
/// and marks, square corners with a single cut corner, fades instead of
/// bounces) come from the MIT licensed `reverse1999-ui` agent skill; see
/// `docs/core/experimental_1999_ui.md` for attribution. No game artwork,
/// logos or fonts are used.
///
/// The style travels on [ThemeData] as an extension, so a widget can ask
/// `R99Style.maybeOf(context)` and keep its regular look when it is absent.
@immutable
class R99Style extends ThemeExtension<R99Style> {
  const R99Style({
    required this.brightness,
    required this.background,
    required this.backgroundDeep,
    required this.panel,
    required this.panelSolid,
    required this.paper,
    required this.text,
    required this.textMuted,
    required this.accent,
    required this.onAccent,
    required this.accentText,
    required this.line,
    required this.lineStrong,
    required this.positive,
    required this.middling,
    required this.pending,
    required this.alarm,
    required this.glowCool,
    required this.glowWarm,
    required this.rain,
  });

  final Brightness brightness;
  final Color background;
  final Color backgroundDeep;

  /// Translucent panel: the rain stays faintly visible behind it.
  final Color panel;

  /// Opaque counterpart for dialogs, sheets and menus.
  final Color panelSolid;

  /// The one foreign surface: notes and toasts.
  final Color paper;
  final Color text;
  final Color textMuted;

  /// Lines, marks and filled primary buttons. Never body text (4.1:1).
  final Color accent;
  final Color onAccent;

  /// The accent for text and icons, light or dark enough to be read.
  final Color accentText;
  final Color line;
  final Color lineStrong;

  final Color positive;
  final Color middling;
  final Color pending;
  final Color alarm;

  final Color glowCool;
  final Color glowWarm;
  final Color rain;

  bool get isDark => brightness == Brightness.dark;

  /// Night: a dark photographic ground with cream type.
  static const R99Style night = R99Style(
    brightness: Brightness.dark,
    background: Color(0xFF0B0A09),
    backgroundDeep: Color(0xFF070606),
    panel: Color(0xC70A0908),
    panelSolid: Color(0xFF141210),
    paper: Color(0xFFE9DCCD),
    text: Color(0xFFFFFDE9),
    textMuted: Color(0xFFC9C2B4),
    accent: Color(0xFFB55829),
    onAccent: Color(0xFFFFFDF0),
    accentText: Color(0xFFE07B45),
    line: Color(0x29E9DCCD),
    lineStrong: Color(0x66E9DCCD),
    positive: Color(0xFF9CCB6C),
    middling: Color(0xFFD5B475),
    pending: Color(0xFFE9975F),
    alarm: Color(0xFFF7797C),
    glowCool: Color(0xFF2E444F),
    glowWarm: Color(0xFF582C1A),
    rain: Color(0xFFE2ECF0),
  );

  /// Paper: the same archive printed on cream stock.
  static const R99Style paperDay = R99Style(
    brightness: Brightness.light,
    background: Color(0xFFE4D6C3),
    backgroundDeep: Color(0xFFD8C7B0),
    panel: Color(0xE6F7F1E6),
    panelSolid: Color(0xFFF4ECDF),
    paper: Color(0xFFFBF6EC),
    text: Color(0xFF171310),
    textMuted: Color(0xFF514A41),
    accent: Color(0xFF9A4620),
    onAccent: Color(0xFFFFFDF0),
    accentText: Color(0xFF86390F),
    line: Color(0x33171310),
    lineStrong: Color(0x80171310),
    positive: Color(0xFF345D1B),
    middling: Color(0xFF6B4E12),
    pending: Color(0xFF86390F),
    alarm: Color(0xFF98252A),
    glowCool: Color(0xFFBFC4BE),
    glowWarm: Color(0xFFCDA27C),
    rain: Color(0xFF5A4632),
  );

  static R99Style forBrightness(Brightness brightness) =>
      brightness == Brightness.dark ? night : paperDay;

  static R99Style? maybeOf(BuildContext context) =>
      Theme.of(context).extension<R99Style>();

  @override
  R99Style copyWith({Color? accent, Color? accentText}) => R99Style(
    brightness: brightness,
    background: background,
    backgroundDeep: backgroundDeep,
    panel: panel,
    panelSolid: panelSolid,
    paper: paper,
    text: text,
    textMuted: textMuted,
    accent: accent ?? this.accent,
    onAccent: onAccent,
    accentText: accentText ?? this.accentText,
    line: line,
    lineStrong: lineStrong,
    positive: positive,
    middling: middling,
    pending: pending,
    alarm: alarm,
    glowCool: glowCool,
    glowWarm: glowWarm,
    rain: rain,
  );

  // The two palettes are separate prints, not ends of a ramp: halfway colours
  // would drop text below its contrast floor, so the switch is discrete.
  @override
  R99Style lerp(ThemeExtension<R99Style>? other, double t) =>
      other is R99Style && t >= 0.5 ? other : this;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is R99Style &&
          other.brightness == brightness &&
          other.accent == accent &&
          other.accentText == accentText;

  @override
  int get hashCode => Object.hash(brightness, accent, accentText);
}

/// Didone type. Bodoni Moda is bundled under the SIL Open Font License and
/// covers Latin text; other scripts fall through to a platform serif.
abstract final class R99Type {
  static const String family = 'BodoniModa';
  static const List<String> fallback = [
    'Noto Serif SC',
    'Songti SC',
    'STSong',
    'SimSun',
    'Noto Serif',
    'serif',
  ];

  static const List<FontFeature> tabular = [FontFeature.tabularFigures()];

  static TextStyle style({
    required double size,
    required Color color,
    FontWeight weight = FontWeight.w400,
    double spacing = 0,
    double? height,
    List<FontFeature>? features,
    Paint? foreground,
  }) => TextStyle(
    fontFamily: family,
    fontFamilyFallback: fallback,
    fontSize: size,
    fontWeight: weight,
    letterSpacing: spacing,
    height: height,
    fontFeatures: features,
    color: foreground == null ? color : null,
    foreground: foreground,
    decoration: TextDecoration.none,
  );

  /// Wide-set capitals: the label voice of the archive.
  static TextStyle kicker(Color color, {double size = 11}) => style(
    size: size,
    color: color,
    weight: FontWeight.w600,
    spacing: size * 0.22,
    height: 1.4,
  );
}

abstract final class R99Motion {
  static const Duration enter = Duration(milliseconds: 500);
  static const Duration exit = Duration(milliseconds: 350);
  static const Duration hover = Duration(milliseconds: 200);
  static const Curve enterCurve = Cubic(0.22, 0.61, 0.36, 1);
  static const Curve exitCurve = Cubic(0.33, 0, 0.2, 1);
  static const double shift = 32;
}
