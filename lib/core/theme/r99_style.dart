import 'package:material_ui/material_ui.dart' hide LoadingIndicator;

import 'r99_han.dart';

/// Type, colour and motion tokens of the experimental 1999 interface.
///
/// The palette, the type roles and the rules behind them (a dark ground that
/// keeps its hue, warm paper whites, one bite of rust per screen, serif type
/// throughout, fast starts and long stops) follow Wendystar's
/// `re1999-design` skill; `docs/core/experimental_1999_ui.md` records the
/// source and the pinned commit. No game artwork, logos or fonts are used.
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
    required this.ink,
    required this.text,
    required this.textMuted,
    required this.textFaint,
    required this.sand,
    required this.camel,
    required this.star,
    required this.titleTop,
    required this.titleFoot,
    required this.accent,
    required this.onAccent,
    required this.accentText,
    required this.line,
    required this.lineStrong,
    required this.positive,
    required this.middling,
    required this.pending,
    required this.alarm,
    required this.rain,
  });

  final Brightness brightness;

  /// Ground where the room is out of sight. Never pure black or white.
  final Color background;
  final Color backgroundDeep;

  /// Translucent veil for a surface that must separate from the room.
  final Color panel;

  /// Opaque counterpart for dialogs, sheets and menus.
  final Color panelSolid;

  /// Paper objects (tickets, slips) and the ink printed on them. They are
  /// the same object by day and by night.
  final Color paper;
  final Color ink;

  final Color text;
  final Color textMuted;

  /// Notes and unselected entries at 14 px or more.
  final Color textFaint;

  /// Small foreign capitals under a label.
  final Color sand;

  /// Section titles.
  final Color camel;
  final Color star;

  /// Upright gradient of a poster title.
  final Color titleTop;
  final Color titleFoot;

  /// The one filled block on a screen. Never body text.
  final Color accent;
  final Color onAccent;

  /// The accent for text, icons and the current item.
  final Color accentText;
  final Color line;
  final Color lineStrong;

  final Color positive;
  final Color middling;
  final Color pending;
  final Color alarm;

  final Color rain;

  bool get isDark => brightness == Brightness.dark;

  /// Quiet print too thin for [textMuted]. By day a hairline loses more of its
  /// colour to the plaster than it does to the dark at night.
  Color get finePrint => isDark ? textMuted : text;

  /// Lamps low: charcoal with a trace of umber, ivory type.
  static const R99Style night = R99Style(
    brightness: Brightness.dark,
    background: Color(0xFF1A1815),
    backgroundDeep: Color(0xFF12110F),
    panel: Color(0xB3141210),
    panelSolid: Color(0xFF1E1B18),
    paper: Color(0xFFEFE5D2),
    ink: Color(0xFF2B2723),
    text: Color(0xFFE6E2DD),
    textMuted: Color(0xFFBDB3AA),
    textFaint: Color(0xFF9A948E),
    sand: Color(0xFFBBA893),
    camel: Color(0xFFC9A07B),
    star: Color(0xFFF0EADF),
    titleTop: Color(0xFFF2ECE2),
    titleFoot: Color(0xFFE2D3B8),
    accent: Color(0xFFAE5228),
    onAccent: Color(0xFFFFFBF4),
    accentText: Color(0xFFE67A45),
    line: Color(0x29E9DCCD),
    lineStrong: Color(0x52E9DCCD),
    positive: Color(0xFF96D084),
    middling: Color(0xFFD9BB7A),
    pending: Color(0xFFE9975F),
    alarm: Color(0xFFF08A80),
    rain: Color(0xFFC9D8E2),
  );

  /// Morning in the same room: plaster, paper and ink.
  static const R99Style paperDay = R99Style(
    brightness: Brightness.light,
    background: Color(0xFFE8E2D8),
    backgroundDeep: Color(0xFFD7CDB9),
    panel: Color(0xCCF2EDE3),
    panelSolid: Color(0xFFF2EDE3),
    paper: Color(0xFFF6EFE0),
    ink: Color(0xFF2B2723),
    text: Color(0xFF2B2723),
    textMuted: Color(0xFF463F39),
    // The room is darker than the page, and this stands on its wall.
    textFaint: Color(0xFF4C453E),
    sand: Color(0xFF52463A),
    camel: Color(0xFF7A4B25),
    star: Color(0xFF9A4A24),
    titleTop: Color(0xFF3A332C),
    titleFoot: Color(0xFF1F1A16),
    accent: Color(0xFFAE5228),
    onAccent: Color(0xFFFFFBF4),
    accentText: Color(0xFF843817),
    line: Color(0x332B2723),
    lineStrong: Color(0x662B2723),
    positive: Color(0xFF345D1B),
    middling: Color(0xFF65490F),
    pending: Color(0xFF86390F),
    alarm: Color(0xFF98252A),
    rain: Color(0xFF6B7F86),
  );

  static R99Style forBrightness(Brightness brightness) =>
      brightness == Brightness.dark ? night : paperDay;

  static R99Style? maybeOf(BuildContext context) =>
      Theme.of(context).extension<R99Style>();

  /// Paper stays printed in the ink of daylight, whatever the room does.
  static const Color rustOnPaper = Color(0xFFA64A26);

  @override
  R99Style copyWith({Color? accent, Color? accentText}) => R99Style(
    brightness: brightness,
    background: background,
    backgroundDeep: backgroundDeep,
    panel: panel,
    panelSolid: panelSolid,
    paper: paper,
    ink: ink,
    text: text,
    textMuted: textMuted,
    textFaint: textFaint,
    sand: sand,
    camel: camel,
    star: star,
    titleTop: titleTop,
    titleFoot: titleFoot,
    accent: accent ?? this.accent,
    onAccent: onAccent,
    accentText: accentText ?? this.accentText,
    line: line,
    lineStrong: lineStrong,
    positive: positive,
    middling: middling,
    pending: pending,
    alarm: alarm,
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

/// Four voices, all of them printed ones.
///
/// * [family] — Bodoni Moda, the Didone of titles and figures.
/// * [text] — a Latin cut of Noto Serif SC: everything that has to be read.
/// * [voice] and [micro] — Computer Modern, the face of the mathematics
///   textbook. It already ships with the formula renderer. It has no accented
///   letters, so it only sets fixed ornamental English, never app content.
abstract final class R99Type {
  static const String family = 'BodoniModa';
  static const String text = 'NotoSerifText';
  static const String _press = 'packages/flutter_math_fork';

  /// For what the first face has no letters for: above all Chinese, first in
  /// the print that comes along, then in one the device may have.
  static const List<String> fallback = [
    R99Han.family,
    'Noto Serif SC',
    'Noto Serif CJK SC',
    'Source Han Serif SC',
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

  /// Running text and labels.
  static TextStyle body({
    required double size,
    required Color color,
    FontWeight weight = FontWeight.w400,
    double spacing = 0,
    double? height,
  }) => TextStyle(
    fontFamily: text,
    fontFamilyFallback: fallback,
    fontSize: size,
    fontWeight: weight,
    letterSpacing: spacing,
    height: height,
    color: color,
    decoration: TextDecoration.none,
  );

  /// The second voice: a true italic, for ornamental English only.
  static TextStyle voice(Color color, {required double size}) => TextStyle(
    fontFamily: '$_press/KaTeX_Main',
    fontFamilyFallback: const [text],
    fontStyle: FontStyle.italic,
    fontWeight: FontWeight.w400,
    letterSpacing: 0,
    fontSize: size,
    height: 1.1,
    color: color,
    decoration: TextDecoration.none,
  );

  /// Thin wide-set capitals, for ornamental English only.
  static TextStyle micro(
    Color color, {
    double size = 10,
    double track = 0.28,
  }) => TextStyle(
    fontFamily: '$_press/KaTeX_SansSerif',
    // The middle dot is not in the first face.
    fontFamilyFallback: const [text],
    fontWeight: FontWeight.w400,
    fontSize: size,
    letterSpacing: size * track,
    height: 1.3,
    color: color,
    decoration: TextDecoration.none,
  );

  /// Wide-set capitals for app content, accents included.
  static TextStyle kicker(Color color, {double size = 11}) => body(
    size: size,
    color: color,
    weight: FontWeight.w600,
    spacing: size * 0.18,
    height: 1.4,
  );
}

/// Quiet, then all at once, then still: every move starts fast and spends
/// its time stopping. Leaving takes about a quarter of arriving.
abstract final class R99Motion {
  static const Duration enter = Duration(milliseconds: 600);
  static const Duration exit = Duration(milliseconds: 150);
  static const Duration hover = Duration(milliseconds: 220);
  static const Duration press = Duration(milliseconds: 110);

  /// Between two neighbours that arrive one after the other.
  static const int stagger = 80;

  static const Curve enterCurve = Cubic(0.16, 1, 0.3, 1);
  static const Curve exitCurve = Curves.easeOut;
  static const double shift = 40;
}
