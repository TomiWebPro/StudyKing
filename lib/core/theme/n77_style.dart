import 'package:material_ui/material_ui.dart' hide LoadingIndicator;

/// Colours of the experimental 2077 interface: a room on the thirty-first
/// floor, by night and by day.
///
/// Three rules keep the light quiet enough to study in. Cyan is what the
/// machine shows: data, a choice, the place where the reader is. Yellow is the
/// one thing to do next, and there is one on a page. Red means danger and
/// nothing else.
@immutable
class N77Style extends ThemeExtension<N77Style> {
  const N77Style({
    required this.brightness,
    required this.ground,
    required this.panel,
    required this.raised,
    required this.well,
    required this.text,
    required this.textSoft,
    required this.textFaint,
    required this.line,
    required this.lineStrong,
    required this.signal,
    required this.onSignal,
    required this.signalText,
    required this.act,
    required this.onAct,
    required this.actEdge,
    required this.focus,
    required this.good,
    required this.fair,
    required this.low,
    required this.danger,
  });

  final Brightness brightness;

  /// What lies behind everything, a panel on it, a panel on a panel, and a
  /// place to write in.
  final Color ground, panel, raised, well;
  final Color text, textSoft, textFaint;

  /// Edges that only divide, and edges of what can be used.
  final Color line, lineStrong;

  /// Cyan as light, what is printed on it, and as a colour to read.
  final Color signal, onSignal, signalText;

  /// The one thing to do next, and the edge it needs on a bright ground.
  final Color act, onAct, actEdge;

  /// Around what the keyboard is on.
  final Color focus;

  /// How well something is known already, from much to little.
  final Color good, fair, low;
  final Color danger;

  bool get isDark => brightness == Brightness.dark;

  static const N77Style night = N77Style(
    brightness: Brightness.dark,
    ground: Color(0xFF090B10),
    panel: Color(0xFF11151E),
    raised: Color(0xFF181E2B),
    well: Color(0xFF0C0F16),
    text: Color(0xFFDDE3EE),
    textSoft: Color(0xFF9BA7BD),
    textFaint: Color(0xFF8390A8),
    line: Color(0xFF263044),
    lineStrong: Color(0xFF5D759E),
    signal: Color(0xFF00E5F5),
    onSignal: Color(0xFF07090E),
    signalText: Color(0xFF2FE6F5),
    act: Color(0xFFFCEE0A),
    onAct: Color(0xFF090B10),
    actEdge: Color(0xFFFCEE0A),
    focus: Color(0xFF5EF6FF),
    good: Color(0xFF2EE899),
    fair: Color(0xFFF5B82E),
    low: Color(0xFFFF9457),
    danger: Color(0xFFF75049),
  );

  static const N77Style day = N77Style(
    brightness: Brightness.light,
    ground: Color(0xFFE4E7E5),
    panel: Color(0xFFF1F3F1),
    raised: Color(0xFFFAFBF9),
    well: Color(0xFFFAFBF9),
    text: Color(0xFF12161C),
    textSoft: Color(0xFF3F4954),
    textFaint: Color(0xFF55606C),
    line: Color(0xFFBCC5C7),
    lineStrong: Color(0xFF65727E),
    signal: Color(0xFF00707E),
    onSignal: Color(0xFFF4FBFB),
    signalText: Color(0xFF005E6A),
    act: Color(0xFFFCEE0A),
    onAct: Color(0xFF12161C),
    actEdge: Color(0xFF12161C),
    focus: Color(0xFF004F9E),
    good: Color(0xFF0B6B43),
    fair: Color(0xFF7A5000),
    low: Color(0xFF9A3A08),
    danger: Color(0xFFB3231C),
  );

  static N77Style forBrightness(Brightness brightness) =>
      brightness == Brightness.dark ? night : day;

  /// A colour that somebody chose for a subject, light or dark enough to be
  /// seen on a panel. The one that a subject has when nobody chose any is that
  /// of everything else.
  Color inkOf(Color own) {
    if (own.toARGB32() == _nobodys) return signalText;
    final base = panel.computeLuminance();
    var ink = HSLColor.fromColor(own);
    ink = ink.withSaturation(ink.saturation.clamp(0.0, 0.85));
    for (var i = 0; i < 20; i++) {
      final light = ink.toColor().computeLuminance();
      final (a, b) = light > base ? (light, base) : (base, light);
      if ((a + 0.05) / (b + 0.05) >= 4.5) break;
      ink = ink.withLightness(
        (ink.lightness + (isDark ? 0.04 : -0.04)).clamp(0.0, 1.0),
      );
    }
    return ink.toColor();
  }

  static const int _nobodys = 0xFF2196F3;

  static N77Style? maybeOf(BuildContext context) =>
      Theme.of(context).extension<N77Style>();

  /// For what is not known well yet, or hard. The other interfaces have the
  /// colour of an error for it; here that one means danger and nothing else.
  static Color lowOf(BuildContext context) =>
      maybeOf(context)?.low ?? Theme.of(context).colorScheme.error;

  @override
  N77Style copyWith() => this;

  // Halfway between the two, text would fall below its contrast.
  @override
  N77Style lerp(ThemeExtension<N77Style>? other, double t) =>
      other is N77Style && t >= 0.5 ? other : this;

  @override
  bool operator ==(Object other) =>
      other is N77Style && other.brightness == brightness;

  @override
  int get hashCode => brightness.hashCode;
}

/// Two voices. The first is drawn by `tool/n77_type` with the same cut corners
/// the panels have, and says what a thing is: titles, figures, the words on a
/// button. Everything that has to be read is in the face of the device.
abstract final class N77Type {
  static const String family = 'N77Cut';

  /// For writing the first face has no letters for.
  static const List<String> fallback = ['Roboto', 'Noto Sans', 'sans-serif'];

  static TextStyle style({
    required double size,
    required Color color,
    FontWeight weight = FontWeight.w700,
    double spacing = 0,
    double height = 1.2,
  }) => TextStyle(
    fontFamily: family,
    fontFamilyFallback: fallback,
    fontSize: size,
    fontWeight: weight,
    letterSpacing: spacing,
    height: height,
    color: color,
    decoration: TextDecoration.none,
  );
}

/// Off at once and there at once: a relay, not a feather.
abstract final class N77Motion {
  static const Duration fast = Duration(milliseconds: 140);
  static const Duration panel = Duration(milliseconds: 240);
  static const Curve curve = Cubic(0.2, 0, 0, 1);
}
