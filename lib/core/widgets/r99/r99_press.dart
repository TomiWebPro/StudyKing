import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/gestures.dart' show kTouchSlop;
import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/theme/r99_shapes.dart';
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/widgets/r99/r99_cloth.dart';

/// What a control of the 1999 interface is made of. There are two materials,
/// and most controls have none: on a page where everything has a texture,
/// nothing has one.
enum _Body {
  /// Book cloth on board. It lies on the page and gives way under a finger.
  board,

  /// The same, standing higher.
  tall,

  /// The mark of a printing plate, pressed into the page.
  plate,

  /// Only ink.
  ink,
}

/// Paints what a button is made of behind its label, and lets it give way.
///
/// The theme puts it into every button through [ButtonStyle.backgroundBuilder].
/// The colour of the material would fill the room that [R99ReachBorder] keeps
/// for shadows, so a button with a colour of its own takes [on].
class R99Press extends StatefulWidget {
  const R99Press._(
    this._body,
    this.states,
    this.child, {
    this.cloth,
    this.line,
    this.marks,
  });

  static Widget board(
    BuildContext context,
    Set<WidgetState> states,
    Widget? child,
  ) => R99Press._(_Body.board, states, child);

  static Widget tall(
    BuildContext context,
    Set<WidgetState> states,
    Widget? child,
  ) => R99Press._(_Body.tall, states, child);

  static Widget plate(
    BuildContext context,
    Set<WidgetState> states,
    Widget? child,
  ) => R99Press._(_Body.plate, states, child);

  static Widget ink(
    BuildContext context,
    Set<WidgetState> states,
    Widget? child,
  ) => R99Press._(_Body.ink, states, child);

  /// [style], with its colours on what the button is made of. In the other
  /// interfaces it stays as it is.
  static ButtonStyle on(
    BuildContext context,
    ButtonStyle style, {
    bool outlined = false,
  }) {
    if (R99Style.maybeOf(context) == null) return style;
    final fill = style.backgroundColor?.resolve({});
    final line = style.side?.resolve({})?.color;
    final ink = style.foregroundColor?.resolve({});
    return style.copyWith(
      backgroundColor: const WidgetStatePropertyAll(Colors.transparent),
      side: const WidgetStatePropertyAll(BorderSide.none),
      shape: const WidgetStatePropertyAll(R99ReachBorder()),
      elevation: const WidgetStatePropertyAll(0),
      overlayColor: const WidgetStatePropertyAll(Colors.transparent),
      backgroundBuilder: (context, states, child) => R99Press._(
        outlined ? _Body.plate : _Body.board,
        states,
        child,
        cloth: fill,
        line: line,
        marks: ink,
      ),
    );
  }

  final _Body _body;
  final Set<WidgetState> states;
  final Widget? child;

  /// Another colour than that of the theme.
  final Color? cloth;
  final Color? line;
  final Color? marks;

  @override
  State<R99Press> createState() => _R99PressState();
}

class _R99PressState extends State<R99Press> with TickerProviderStateMixin {
  static const Duration _down = Duration(milliseconds: 60);

  /// How long it stays down at least, so that a quick tap can be seen.
  static const Duration _hold = Duration(milliseconds: 90);
  static const Duration _up = Duration(milliseconds: 180);

  late final AnimationController _travel = AnimationController(vsync: this)
    ..addListener(_follow)
    ..addStatusListener((status) {
      if (status.isCompleted && _to == 1 && !_pressed) _rise();
    });
  late final AnimationController _near = AnimationController(
    vsync: this,
    duration: R99Motion.hover,
    value: _hovered ? 1 : 0,
  );

  /// How far it is down, from 0 to 1.
  final ValueNotifier<double> _depth = ValueNotifier(0);
  double _from = 0, _to = 0;
  Curve _curve = Curves.linear;

  // The set of the button changes in place, so what it said is kept here.
  bool _pressed = false, _hovered = false;
  bool get _enabled => !widget.states.contains(WidgetState.disabled);

  Offset? _touched;

  @override
  void initState() {
    super.initState();
    _pressed = widget.states.contains(WidgetState.pressed);
    _hovered = widget.states.contains(WidgetState.hovered);
    if (_pressed) _depth.value = _to = 1;
  }

  @override
  void didUpdateWidget(R99Press oldWidget) {
    super.didUpdateWidget(oldWidget);
    final pressed = _enabled && widget.states.contains(WidgetState.pressed);
    if (pressed != _pressed) {
      _pressed = pressed;
      if (pressed) {
        _sink();
      } else if (!_travel.isAnimating || _to == 0) {
        _rise();
      }
    }
    final hovered = _enabled && widget.states.contains(WidgetState.hovered);
    if (hovered != _hovered) {
      _hovered = hovered;
      if (MediaQuery.disableAnimationsOf(context)) {
        _near.value = hovered ? 1 : 0;
      } else {
        _near.animateTo(hovered ? 1 : 0, curve: Curves.easeOutCubic);
      }
    }
  }

  @override
  void dispose() {
    _travel.dispose();
    _near.dispose();
    _depth.dispose();
    super.dispose();
  }

  void _follow() => _depth.value = lerpDouble(
    _from,
    _to,
    _curve.transform(_travel.value),
  )!;

  void _sink() {
    final whole = _down + _hold;
    _go(
      1,
      whole,
      Interval(
        0,
        _down.inMilliseconds / whole.inMilliseconds,
        curve: Curves.easeOut,
      ),
    );
  }

  void _rise() => _go(0, _up, R99Motion.enterCurve);

  void _go(double to, Duration duration, Curve curve) {
    if (MediaQuery.disableAnimationsOf(context)) {
      _travel.stop();
      _depth.value = _to = to;
      return;
    }
    _from = _depth.value;
    _to = to;
    _curve = curve;
    _travel
      ..duration = duration
      ..forward(from: 0);
  }

  /// A quick tap on something that can be scrolled is over before the button
  /// hears of it.
  void _lift(PointerUpEvent event) {
    final touched = _touched;
    _touched = null;
    if (touched == null || _pressed || !_enabled) return;
    if ((event.position - touched).distance > kTouchSlop) return;
    if (MediaQuery.disableAnimationsOf(context)) return;
    _sink();
  }

  @override
  Widget build(BuildContext context) {
    final style = R99Style.maybeOf(context) ?? R99Style.paperDay;
    final still = MediaQuery.disableAnimationsOf(context);
    final travel = switch (widget._body) {
      _Body.board || _Body.tall => const Offset(0.5, 1.25),
      _Body.plate => const Offset(0.5, 1),
      _Body.ink => const Offset(0, 1),
    };
    return Listener(
      onPointerDown: (event) => _touched = event.position,
      onPointerUp: _lift,
      onPointerCancel: (_) => _touched = null,
      child: CustomPaint(
        painter: _BodyPainter(
          body: widget._body,
          style: style,
          lamp: R99Lamp.of(style),
          cloth: widget.cloth,
          line: widget.line,
          marks: widget.marks,
          enabled: _enabled,
          focused: widget.states.contains(WidgetState.focused),
          travel: still ? Offset.zero : travel,
          depth: _depth,
          near: _near,
          pixelRatio: MediaQuery.devicePixelRatioOf(context),
          rtl: Directionality.of(context) == TextDirection.rtl,
        ),
        child: still
            ? widget.child
            : ValueListenableBuilder(
                valueListenable: _depth,
                builder: (context, depth, child) =>
                    Transform.translate(offset: travel * depth, child: child),
                child: widget.child,
              ),
      ),
    );
  }
}

class _BodyPainter extends CustomPainter {
  _BodyPainter({
    required this.body,
    required this.style,
    required this.lamp,
    required this.cloth,
    required this.line,
    required this.marks,
    required this.enabled,
    required this.focused,
    required this.travel,
    required this.depth,
    required this.near,
    required this.pixelRatio,
    required this.rtl,
  }) : super(repaint: Listenable.merge([depth, near, R99Weave.ready]));

  final _Body body;
  final R99Style style;
  final R99Lamp lamp;
  final Color? cloth;
  final Color? line;
  final Color? marks;
  final bool enabled;
  final bool focused;
  final Offset travel;
  final ValueNotifier<double> depth;
  final Animation<double> near;
  final double pixelRatio;
  final bool rtl;

  static const _radius = Radius.circular(2);

  /// The side of the board that can be seen, below and on the right.
  static const double _side = 1.25, _flank = 0.5;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    if (body != _Body.ink) {
      if (!enabled) {
        _paintBlank(canvas, rect);
      } else if (body == _Body.plate) {
        _paintPlate(canvas, rect);
      } else {
        _paintBoard(canvas, rect);
      }
    }
    if (focused) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect.inflate(4), const Radius.circular(4)),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = style.text,
      );
    }
  }

  void _paintBoard(Canvas canvas, Rect rect) {
    final down = depth.value, close = near.value * (1 - down);
    final cloth = this.cloth ?? style.accent;
    final tall = body == _Body.tall;
    final whole = RRect.fromRectAndRadius(rect, _radius);

    // Two shadows: a thin dark one where it touches the page, and the one it
    // throws. Both go when it is pressed flat.
    final throwTo = Offset.lerp(
      tall ? const Offset(3, 5) : const Offset(2, 3),
      tall ? const Offset(4, 7) : const Offset(3, 5),
      close,
    )!;
    // At night the wider one would be a haze on paper on the side of the lamp.
    final wide = style.isDark ? 3.5 : 5.0;
    final blur = lerpDouble(tall ? wide : 3, tall ? wide + 1.5 : 4.5, close)!;
    void shadow(Offset by, double sigma, Color color, double strength) {
      if (strength <= 0) return;
      canvas.drawRRect(
        whole.shift(by),
        Paint()
          ..color = color.withValues(alpha: color.a * strength)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, sigma),
      );
    }

    shadow(throwTo * (1 - down * 0.8), blur, lamp.cast, 1 - down);
    shadow(const Offset(0.75, 1.5), 0.6, lamp.contact, 1 - down * 0.7);

    // The board, and the shaded wall over the face when it has gone down.
    canvas.drawRRect(
      whole,
      Paint()
        ..color = Color.lerp(
          Color.lerp(cloth, Colors.black, 0.32),
          Color.lerp(cloth, Colors.black, lamp.gap),
          down,
        )!,
    );
    final face = Rect.fromLTRB(
      rect.left,
      rect.top,
      rect.right - _flank,
      rect.bottom - _side,
    ).shift(Offset(_flank, _side) * down);
    final faceShape = RRect.fromRectAndRadius(face, _radius);
    final path = Path()..addRRect(faceShape);
    paintCloth(
      canvas,
      path,
      face,
      cloth,
      pixelRatio: pixelRatio,
      dark: style.isDark,
      near: close,
    );
    if (down > 0) {
      canvas.drawPath(
        path,
        Paint()..color = Colors.black.withValues(alpha: 0.07 * down),
      );
      paintHollow(canvas, face, Colors.black.withValues(alpha: 0.34 * down), 2);
    }
    final light = lamp.edge.a + 0.14 * close;
    canvas
      ..save()
      ..clipRRect(faceShape);
    paintLitEdge(
      canvas,
      face,
      lamp.edge.withValues(alpha: light * (1 - down)),
    );
    canvas.restore();
    paintPrintMarks(
      canvas,
      face,
      (marks ?? style.onAccent).withValues(alpha: 0.62),
      rtl: rtl,
    );
  }

  void _paintPlate(Canvas canvas, Rect rect) {
    final down = depth.value, close = near.value;
    final whole = RRect.fromRectAndRadius(rect, _radius);
    final floor = lamp.plate.withValues(
      alpha: lamp.plate.a + lamp.press * down,
    );
    // The lip that the plate has pushed up on the far side.
    canvas
      ..save()
      ..clipPath(
        Path()
          ..fillType = PathFillType.evenOdd
          ..addRect(rect.inflate(4))
          ..addRRect(whole),
      )
      ..drawRRect(
        whole.shift(const Offset(0.75, 0.75)),
        Paint()
          ..color = lamp.lip.withValues(alpha: lamp.lip.a + lamp.catchLip * down),
      )
      ..restore()
      ..drawRRect(whole, Paint()..color = cloth ?? Colors.transparent)
      ..drawRRect(whole, Paint()..color = floor)
      ..save()
      ..clipRRect(whole);
    paintHollow(
      canvas,
      rect.deflate(0.5),
      lamp.hollow.withValues(alpha: lamp.hollow.a + lamp.sink * down),
      3 + 2 * down,
    );
    canvas.restore();
    final ink = line ?? style.text;
    final lift = 0.16 * close;
    canvas.drawRRect(
      whole.deflate(0.5),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: line != null
              ? [ink, ink]
              : [
                  ink.withValues(alpha: lamp.lineFrom + lift),
                  ink.withValues(
                    alpha: math.min(
                      1,
                      lamp.lineTo + lift + lamp.catchLine * down,
                    ),
                  ),
                ],
        ).createShader(rect),
    );
    paintPrintMarks(
      canvas,
      rect.shift(travel * down),
      style.text.withValues(alpha: 0.45),
      triangles: 1,
      rtl: rtl,
    );
  }

  /// Out of use: a place left blank, struck through by the printer.
  void _paintBlank(Canvas canvas, Rect rect) {
    final whole = RRect.fromRectAndRadius(rect, _radius);
    final hatch = Paint()
      ..strokeWidth = 1
      ..color = style.text.withValues(alpha: 0.04);
    canvas
      ..drawRRect(whole, Paint()..color = style.text.withValues(alpha: 0.06))
      ..save()
      ..clipRRect(whole);
    for (var x = rect.left - rect.height; x < rect.right; x += 6) {
      canvas.drawLine(
        Offset(x, rect.bottom),
        Offset(x + rect.height, rect.top),
        hatch,
      );
    }
    canvas
      ..restore()
      ..drawRRect(
        whole.deflate(0.5),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = style.text.withValues(alpha: 0.16),
      );
    paintPrintMarks(
      canvas,
      rect,
      style.text.withValues(alpha: 0.17),
      triangles: body == _Body.plate ? 1 : 2,
      rtl: rtl,
    );
  }

  @override
  bool shouldRepaint(_BodyPainter oldDelegate) =>
      oldDelegate.body != body ||
      oldDelegate.style != style ||
      oldDelegate.cloth != cloth ||
      oldDelegate.line != line ||
      oldDelegate.marks != marks ||
      oldDelegate.enabled != enabled ||
      oldDelegate.focused != focused ||
      oldDelegate.travel != travel ||
      oldDelegate.pixelRatio != pixelRatio ||
      oldDelegate.rtl != rtl ||
      oldDelegate.depth != depth ||
      oldDelegate.near != near;
}

/// A button that floats over the page. In the other interfaces it is
/// [FloatingActionButton] as it always was.
class R99Floating extends StatelessWidget {
  const R99Floating({
    super.key,
    required this.icon,
    required this.onPressed,
    this.label,
    this.tooltip,
    this.small = false,
  });

  final Widget icon;
  final VoidCallback? onPressed;
  final Widget? label;
  final String? tooltip;
  final bool small;

  @override
  Widget build(BuildContext context) {
    final label = this.label;
    final size = small ? 40.0 : 56.0;
    final style = FilledButton.styleFrom(
      iconSize: 24,
      minimumSize: Size.square(size),
      padding: label == null
          ? EdgeInsets.zero
          : const EdgeInsetsDirectional.only(start: 16, end: 20),
    ).copyWith(backgroundBuilder: R99Press.tall);
    final button = label == null
        ? FilledButton(onPressed: onPressed, style: style, child: icon)
        : FilledButton.icon(
            onPressed: onPressed,
            style: style,
            icon: icon,
            label: label,
          );
    final tooltip = this.tooltip;
    if (tooltip == null) return button;
    // One node, so that the button itself has the name.
    return MergeSemantics(child: Tooltip(message: tooltip, child: button));
  }
}
