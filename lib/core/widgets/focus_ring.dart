import 'package:material_ui/material_ui.dart' hide LoadingIndicator;

/// Paints an explicit, high-contrast focus ring around [child] whenever it
/// or one of its descendants holds keyboard focus (#3948).
///
/// Material's default focus indication is a ~12% tint (about 1.2:1), far
/// below the 3:1 WCAG 2.4.11 focus-appearance guidance. The ring is drawn as
/// a foreground painter, so it changes neither layout nor hit testing, and
/// the wrapping [Focus] node cannot request focus and skips traversal, so it
/// adds no tab stop of its own.
///
/// Use it around focusable surfaces that Material only tints, e.g.:
///
/// ```dart
/// FocusRing(
///   borderRadius: BorderRadius.circular(12),
///   child: InkWell(
///     focusColor: Colors.transparent,
///     onTap: onOpen,
///     child: content,
///   ),
/// )
/// ```
class FocusRing extends StatefulWidget {
  const FocusRing({
    super.key,
    required this.child,
    this.borderRadius = BorderRadius.zero,
    this.color,
    this.width = 2,
  });

  /// The focusable subtree the ring decorates.
  final Widget child;

  /// Shape of the ring; match the decorated surface's radius.
  final BorderRadius borderRadius;

  /// Ring colour. Defaults to [ColorScheme.primary] of the ambient theme.
  final Color? color;

  /// Stroke width in logical pixels.
  final double width;

  @override
  State<FocusRing> createState() => _FocusRingState();
}

class _FocusRingState extends State<FocusRing> {
  bool _hasFocus = false;

  @override
  Widget build(BuildContext context) {
    final Color ringColor =
        widget.color ?? Theme.of(context).colorScheme.primary;
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: (bool hasFocus) {
        if (hasFocus != _hasFocus) {
          setState(() => _hasFocus = hasFocus);
        }
      },
      child: CustomPaint(
        foregroundPainter: _hasFocus
            ? FocusRingPainter(
                color: ringColor,
                width: widget.width,
                borderRadius: widget.borderRadius,
              )
            : null,
        child: widget.child,
      ),
    );
  }
}

/// Paints the [FocusRing] stroke: a [width]-thick outline following
/// [borderRadius], inset so the stroke stays inside the child's bounds.
class FocusRingPainter extends CustomPainter {
  const FocusRingPainter({
    required this.color,
    required this.width,
    required this.borderRadius,
  });

  final Color color;
  final double width;
  final BorderRadius borderRadius;

  @override
  void paint(Canvas canvas, Size size) {
    final RRect ring = borderRadius
        .toRRect(Offset.zero & size)
        .deflate(width / 2);
    canvas.drawRRect(
      ring,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = width
        ..color = color,
    );
  }

  @override
  bool shouldRepaint(FocusRingPainter oldDelegate) =>
      oldDelegate.color != color ||
      oldDelegate.width != width ||
      oldDelegate.borderRadius != borderRadius;
}
