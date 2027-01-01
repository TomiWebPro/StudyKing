import 'package:material_ui/material_ui.dart' hide LoadingIndicator;

/// Semantic meaning of a status icon.
///
/// The tone, not the caller, decides the colour: every instance resolves to a
/// theme role so light, dark and high-contrast themes all stay readable
/// (WCAG 1.4.11 non-text contrast >= 3:1 against the surface).
enum StatusTone { positive, warning, negative, neutral }

/// An [Icon] whose colour comes from the active [ColorScheme] instead of a
/// hardcoded Material colour.
///
/// Shape remains the primary cue (e.g. filled vs outline star); the colour is
/// the second cue and must never be the only one.
class StatusIcon extends StatelessWidget {
  final IconData icon;
  final StatusTone tone;
  final double? size;
  final String? semanticLabel;

  const StatusIcon(
    this.icon, {
    super.key,
    this.tone = StatusTone.neutral,
    this.size,
    this.semanticLabel,
  });

  /// Resolves a tone to a theme role.
  ///
  /// - [StatusTone.positive] -> `primary` (success/confirmed)
  /// - [StatusTone.warning] -> `tertiary` (attention, not failure)
  /// - [StatusTone.negative] -> `error` (failure/incorrect)
  /// - [StatusTone.neutral] -> `onSurfaceVariant` (informational)
  static Color colorFor(StatusTone tone, ColorScheme colors) {
    return switch (tone) {
      StatusTone.positive => colors.primary,
      StatusTone.warning => colors.tertiary,
      StatusTone.negative => colors.error,
      StatusTone.neutral => colors.onSurfaceVariant,
    };
  }

  @override
  Widget build(BuildContext context) {
    return Icon(
      icon,
      color: colorFor(tone, Theme.of(context).colorScheme),
      size: size,
      semanticLabel: semanticLabel,
    );
  }
}
