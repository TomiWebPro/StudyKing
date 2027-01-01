import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/theme/n77_style.dart';
import 'package:studyking/core/widgets/n77/n77_carry.dart';
import 'package:studyking/core/widgets/n77/n77_hologram.dart';
import 'package:studyking/core/widgets/n77/n77_picture.dart';
import 'package:studyking/core/widgets/n77/n77_room.dart';
import 'package:studyking/core/widgets/r99/r99_conductor.dart';
import 'package:studyking/core/widgets/n77/n77_sheet.dart';
import 'package:studyking/core/widgets/r99/r99_cover.dart';
import 'package:studyking/core/widgets/r99/r99_page_turn.dart';

/// One figure that points at a part of the thing on the projector.
typedef N77Pointer = ({
  /// The part, in metres from the middle of the foot of the thing.
  (double, double, double) at,

  /// Where the label begins, as a share of the picture of the room.
  Offset label,
  String value,
  String name,

  /// What the figure is called on other tabs, if it is on one of them.
  Object? tag,
});

/// Labels with thin lines to the thing on the projector. The lines hold on to
/// it while it turns and while the room is looked at from the side.
class N77Pointers extends StatefulWidget {
  const N77Pointers({
    super.key,
    required this.style,
    required this.frame,
    required this.pointers,
    this.small = false,
  });

  final N77Style style;

  /// Whether the labels are those of a phone.
  final bool small;

  /// Where the picture of the room lies on the screen.
  final Rect frame;
  final List<N77Pointer> pointers;

  @override
  State<N77Pointers> createState() => _N77PointersState();
}

class _N77PointersState extends State<N77Pointers>
    with SingleTickerProviderStateMixin {
  /// First the lines go out, one after the other, and then the labels open.
  late final AnimationController _open = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
  );
  bool _asked = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_asked) return;
    _asked = true;
    if (MediaQuery.disableAnimationsOf(context)) {
      _open.value = 1;
      return;
    }
    R99Conductor.wait(context, () {
      if (mounted) unawaited(_open.forward());
    });
  }

  @override
  void dispose() {
    _open.dispose();
    super.dispose();
  }

  /// How far pointer [index] is with its line and with its label.
  (double, double) _at(int index) {
    double part(double from, double to) => N77Motion.curve.transform(
      ((_open.value - from) / (to - from)).clamp(0.0, 1.0),
    );
    // The thing has to be there first.
    final from = 0.5 + index * 0.08;
    return (part(from, from + 0.18), part(from + 0.12, from + 0.32));
  }

  @override
  Widget build(BuildContext context) {
    final N77Pointers(:style, :frame, :pointers, :small) = widget;
    final width = MediaQuery.sizeOf(context).width;
    final cover = R99Cover.maybeOf(context);
    final origin = Offset(frame.left, frame.top);
    final sunk = cover?.sunk;
    return AnimatedBuilder(
      animation: Listenable.merge([_open, sunk]),
      builder: (context, _) {
        final clear = 1 - ((sunk?.value ?? 0) / 90).clamp(0.0, 1.0);
        return Opacity(
          opacity: clear,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(
                child: CustomPaint(
                  painter: _LinesPainter(
                    state: this,
                    context: context,
                    pose: cover?.pose,
                    sunk: sunk,
                    stand: cover?.stand,
                    rail: R99Plan.maybeOf(context)?.rail ?? 0,
                  ),
                ),
              ),
              for (final (index, pointer) in pointers.indexed)
                if (_at(index).$2 > 0)
                  Positioned(
                    left: origin.dx + pointer.label.dx * frame.width,
                    top: origin.dy + pointer.label.dy * frame.height,
                    child: ClipRect(
                      clipper: _Opening(_at(index).$2),
                      child: N77Token(
                        tag: clear < 1 || _at(index).$2 < 1
                            ? null
                            : pointer.tag,
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: math.max(
                              96,
                              width -
                                  origin.dx -
                                  pointer.label.dx * frame.width -
                                  12,
                            ),
                          ),
                          child: _Label(
                            style: style,
                            pointer: pointer,
                            small: small,
                          ),
                        ),
                      ),
                    ),
                  ),
            ],
          ),
        );
      },
    );
  }
}

class _Opening extends CustomClipper<Rect> {
  const _Opening(this.t);

  final double t;

  @override
  Rect getClip(Size size) => Rect.fromLTWH(0, 0, size.width * t, size.height);

  @override
  bool shouldReclip(_Opening oldClipper) => oldClipper.t != t;
}

class _Label extends StatelessWidget {
  const _Label({
    required this.style,
    required this.pointer,
    required this.small,
  });

  final N77Style style;
  final N77Pointer pointer;
  final bool small;

  static double heightOf({required bool small}) => small ? 34 : 56;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: SizedBox(
      height: heightOf(small: small),
      child: N77Plate(
        style: style,
        padding: EdgeInsets.symmetric(horizontal: small ? 11 : 16),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: small ? 8 : 12,
          children: [
            Text(
              pointer.value,
              textScaler: TextScaler.noScaling,
              style: N77Type.style(
                size: small ? 17 : 26,
                color: style.text,
                height: 1,
              ),
            ),
            Flexible(
              child: Text(
                pointer.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textScaler: MediaQuery.textScalerOf(
                  context,
                ).clamp(maxScaleFactor: 1.4),
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: style.textSoft),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _LinesPainter extends CustomPainter {
  _LinesPainter({
    required this.state,
    required this.context,
    required this.pose,
    required this.sunk,
    required this.stand,
    required this.rail,
  }) : super(repaint: Listenable.merge([pose, state._open, sunk, stand]));

  final _N77PointersState state;
  final BuildContext context;
  final ValueNotifier<({Offset gaze, double turn})>? pose;
  final ValueNotifier<double>? sunk;
  final ValueNotifier<N77Stand?>? stand;
  final double rail;

  @override
  void paint(Canvas canvas, Size size) {
    final N77Pointers(:style, :frame, :pointers, :small) = state.widget;
    // While the camera moves the lines hold on, and are gone before it is far.
    final stand = this.stand?.value;
    final live = stand == null || stand.camera == 0
        ? frame
        : stand.frame.translate(-rail, 0);
    final clear = 1 - ((stand?.camera ?? 0) / 0.16).clamp(0.0, 1.0);
    final pose = this.pose?.value;
    // The page scrolls and the room does not.
    final down = Offset(0, sunk?.value ?? 0);
    for (final (index, pointer) in pointers.indexed) {
      final t = state._at(index).$1 * clear;
      if (t <= 0) continue;
      final from =
          N77Hologram.project(
            pointer.at,
            live,
            pose?.gaze ?? Offset.zero,
            turn: pose?.turn ?? N77Picture.turnAt(0),
          ) +
          down;
      final to = Offset(
        frame.left + pointer.label.dx * frame.width,
        frame.top +
            pointer.label.dy * frame.height +
            _Label.heightOf(small: small) / 2,
      );
      // Up or down at 45 degrees, and then straight to the label.
      final rise = to.dy - from.dy;
      final bend = Offset(math.min(from.dx + rise.abs(), to.dx - 12), to.dy);
      final first = (bend - from).distance, second = (to - bend).distance;
      var left = (first + second) * t;
      final path = Path()..moveTo(from.dx, from.dy);
      for (final (a, b) in [(from, bend), (bend, to)]) {
        final long = (b - a).distance;
        if (left <= 0 || long == 0) break;
        final end = a + (b - a) * math.min(1, left / long);
        path.lineTo(end.dx, end.dy);
        left -= long;
      }
      canvas
        ..drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3.5
            ..color = style.ground.withValues(alpha: 0.55),
        )
        ..drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5
            ..color = style.signal,
        )
        ..drawPath(
          Path()..addPolygon([
            from.translate(0, -5),
            from.translate(5, 0),
            from.translate(0, 5),
            from.translate(-5, 0),
          ], true),
          Paint()..color = style.signal,
        );
    }
  }

  @override
  bool shouldRepaint(_LinesPainter oldDelegate) => true;
}
