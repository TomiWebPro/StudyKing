import 'dart:math' as math;

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/theme/n77_style.dart';

/// Shows a page along an edge that goes over it at 45 degrees, with a line of
/// light on the edge. The page itself slides the last bit into its place.
///
/// With [away] the edge takes the page off instead, on the same way.
class N77Wipe extends StatelessWidget {
  const N77Wipe({
    super.key,
    this.style,
    required this.t,
    this.forward = true,
    this.away = false,
    this.from = 0,
    this.end,
    this.slide = shift,
    required this.child,
  });

  /// The colour of the light, or null where there is none.
  final N77Style? style;

  /// From 0, where the edge starts, to 1, where it is gone.
  final double t;

  /// Whether the edge goes to the right.
  final bool forward;
  final bool away;

  /// Where the page begins, beside the room.
  final double from;

  /// Where the sheet ends the page is on, or null if that is where the page
  /// does. There is nothing below it that could change.
  final double? end;

  /// How far the page still has to go when it first shows.
  final double slide;
  final Widget child;

  /// What a page of the interface has for [slide].
  static const double shift = 28;

  /// How much of the sheet is bare on each side of the light, so that the words
  /// of two pages do not run into each other.
  static const double gap = 14;

  @override
  Widget build(BuildContext context) {
    final style = this.style;
    final edge = _Edge(t: t, forward: forward, away: away, from: from);
    // The tree stays the same, or the page would lose its state.
    return CustomPaint(
      foregroundPainter: style == null || t <= 0 || t >= 1
          ? null
          : _LinePainter(edge, style, end),
      child: ClipPath(
        clipper: edge,
        clipBehavior: t >= 1 && !away || t <= 0 && away
            ? Clip.none
            : Clip.antiAlias,
        child: Transform.translate(
          offset: Offset(away ? 0 : slide * (1 - t) * (forward ? -1 : 1), 0),
          child: child,
        ),
      ),
    );
  }
}

class _Edge extends CustomClipper<Path> {
  const _Edge({
    required this.t,
    required this.forward,
    required this.away,
    required this.from,
  });

  final double t, from;
  final bool forward, away;

  /// Where the edge is at the top and at the foot of the page. It leans as much
  /// as a page is high, but no more than half of its width.
  (double, double) at(Size size) {
    final left = from - N77Wipe.shift, wide = size.width - left;
    final lean = math.min(size.height, wide * 0.5);
    final way = left - N77Wipe.gap + (wide + lean + 4 + 2 * N77Wipe.gap) * t;
    return forward
        ? (way, way - lean)
        : (left + size.width - way, left + size.width - way + lean);
  }

  @override
  Path getClip(Size size) {
    final (top, foot) = at(size);
    // The side the page is on, up to the gap at the light.
    final done = forward != away ? -1e4 : size.width + 1e4;
    final gap = forward != away ? -N77Wipe.gap : N77Wipe.gap;
    return Path()..addPolygon([
      Offset(done, 0),
      Offset(top + gap, 0),
      Offset(foot + gap, size.height),
      Offset(done, size.height),
    ], true);
  }

  @override
  bool shouldReclip(_Edge oldClipper) =>
      oldClipper.t != t ||
      oldClipper.forward != forward ||
      oldClipper.away != away ||
      oldClipper.from != from;
}

class _LinePainter extends CustomPainter {
  const _LinePainter(this.edge, this.style, this.end);

  final _Edge edge;
  final N77Style style;
  final double? end;

  @override
  void paint(Canvas canvas, Size size) {
    final (top, foot) = edge.at(size);
    final fade = math.sin(math.pi * edge.t);
    canvas
      ..save()
      ..clipRect(Rect.fromLTRB(edge.from, 0, size.width, end ?? size.height))
      ..drawLine(
        Offset(top, 0),
        Offset(foot, size.height),
        Paint()
          ..strokeWidth = 18
          ..color = style.signal.withValues(alpha: 0.10 * fade),
      )
      ..drawLine(
        Offset(top, 0),
        Offset(foot, size.height),
        Paint()
          ..strokeWidth = 2
          ..color = style.signal.withValues(alpha: 0.95 * fade),
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_LinePainter oldDelegate) =>
      edge.shouldReclip(oldDelegate.edge) ||
      oldDelegate.style != style ||
      oldDelegate.end != end;
}
