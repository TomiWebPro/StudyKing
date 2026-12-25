import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/utils/countdown.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/core/utils/sun.dart';
import 'package:studyking/core/widgets/r99/r99_anchor.dart';
import 'package:studyking/core/widgets/r99/r99_conductor.dart';
import 'package:studyking/core/widgets/r99/r99_depth.dart';
import 'package:studyking/core/widgets/r99/r99_dial.dart';
import 'package:studyking/core/widgets/r99/r99_film.dart';
import 'package:studyking/core/widgets/r99/r99_gaze.dart';
import 'package:studyking/core/widgets/r99/r99_lamplight.dart';
import 'package:studyking/core/widgets/r99/r99_light.dart';
import 'package:studyking/core/widgets/r99/r99_morph.dart';
import 'package:studyking/core/widgets/r99/r99_minutes.dart';
import 'package:studyking/core/widgets/r99/r99_outside.dart';
import 'package:studyking/core/widgets/r99/r99_print.dart';
import 'package:studyking/core/widgets/r99/r99_rain.dart';
import 'package:studyking/core/widgets/r99/r99_sand.dart';
import 'package:studyking/core/widgets/r99/r99_surroundings.dart';

/// What stands on the plinth. The room, the window and the camera never
/// change, so moving between tabs only changes the thing that is lit.
enum R99Plate {
  /// Books stacked into a house, one window still lit.
  home('the last lit window'),

  /// A card catalogue whose drawers are stairs to a small lit door.
  subjects('the card catalogue'),

  /// A pencil that is a lighthouse, with its shavings for a sea.
  practice('the lighthouse'),

  /// A desk lamp bent over an open book.
  mentor('the reading lamp'),

  /// An hourglass with a house on the fallen sand.
  focus('the hourglass');

  const R99Plate(this.caption);

  /// Printed under the figure in the second voice. An ornament, like the
  /// caption of an engraving; the page itself is named by its own title.
  final String caption;

  String asset(Brightness brightness) =>
      'assets/r99/${name}_${brightness == Brightness.dark ? 'night' : 'day'}.jpg';
}

/// How a page uses the room.
enum R99Page {
  /// The room is the page; words stand on its walls.
  cover,

  /// The page is read: a sheet covers the room except for a strip with the
  /// figure at its side, or on top of it where the screen is narrow.
  sheet,
}

/// The study room behind the main tabs.
///
/// The plates are path-traced by the program in `tool/r99_plates`. Two things
/// in them are alive: the tower outside tells the real time, and the rain in
/// the window rises instead of falling.
///
/// The screen is a window into it. When the phone turns in the hand, or a mouse
/// moves, the room is seen from the side: the plinth stands before the wall,
/// the town lies far behind the window, and at night the lamp stays where it is
/// in the world.
class R99Room extends StatefulWidget {
  const R99Room({
    super.key,
    required this.style,
    required this.plate,
    this.page = R99Page.cover,
    this.railWidth = 0,
    this.remaining,
    this.sunk,
    this.clock = DateTime.now,
  });

  final R99Style style;
  final R99Plate plate;
  final R99Page page;

  /// Width of the navigation beside the page.
  final double railWidth;

  /// What is left of the session that runs, if one does. The sand in the
  /// hourglass falls as long as it does.
  final Countdown? remaining;

  /// How far the cover is scrolled over the room. The room goes dark behind
  /// it, so that no line has to be read across the window.
  final ValueListenable<double>? sunk;
  final DateTime Function() clock;

  static const double _ratio = 16 / 9;

  /// Parts of the plate: the right side of the widest object, the edge the
  /// objects stand on, and the height an object needs with some air above it.
  static const double _side = 0.585, _foot = 0.625, _reach = 0.47;

  /// Where the window begins. No sheet ends beyond it, or a pale line of the
  /// window would stand beside the page.
  static const double _window = 0.596;

  /// The widest page whose text starts at its edge: the measure of a form and
  /// the margins around it. The strip gets what a page of this width leaves.
  static const double _page = ResponsiveUtils.formMaxWidth + 48;

  /// Whether the room fills the screen. Otherwise it is a band at the top and
  /// the text stands below it.
  static bool fills(Size size) =>
      size.width >= 960 && size.width >= size.height * 1.12;

  /// Width of the strip that shows the figure beside a page of [size], the
  /// navigation left out. Zero when there is no room for one.
  static double asideIn(Size size, double railWidth) =>
      size.width < 1240 || size.height < 560
      ? 0
      : (size.width - railWidth - _page).clamp(320.0, 460.0);

  /// Height of the band that shows the figure above a page of [size] where
  /// there is no strip. Zero when the page needs that space itself, as it does
  /// while somebody is [typing].
  static double bandIn(Size size, double railWidth, {bool typing = false}) =>
      typing || size.height < 640 || asideIn(size, railWidth) > 0
      ? 0
      : (size.height * 0.19).clamp(128.0, 176.0);

  /// Where the whole plate lies for a canvas of [size]; parts of it may be
  /// outside. The top [inset] of the screen belongs to the system.
  static Rect frameIn(
    Size size, {
    R99Page page = R99Page.cover,
    double railWidth = 0,
    double inset = 0,
    bool typing = false,
  }) {
    final band = bandIn(size, railWidth, typing: typing);
    if (page == R99Page.sheet && band > 0) {
      // The camera steps back until the object fits into the band.
      final height = band / _reach;
      final width = height * _ratio;
      var left = railWidth + (size.width - railWidth) / 2 - width * 0.53;
      if (width >= size.width) left = left.clamp(size.width - width, 0.0);
      return Rect.fromLTWH(
        left,
        inset + band - height * (_foot + 0.03),
        width,
        height,
      );
    }
    final aside = asideIn(size, railWidth);
    if (page == R99Page.sheet && aside > 0) {
      // The camera turns until the plinth stands in the strip.
      final height = math.max(size.height, 720.0);
      final width = height * _ratio;
      return Rect.fromLTWH(
        railWidth + aside * 0.5 - width * 0.492,
        size.height - height,
        width,
        height,
      );
    }
    if (fills(size)) {
      final width = math.max(size.width, size.height * _ratio);
      final height = width / _ratio;
      return Rect.fromLTWH(
        // Crop more from the right: the text needs the wall on the left.
        (size.width - width) * 0.62,
        (size.height - height) * 0.5,
        width,
        height,
      );
    }
    final height = math.max(
      math.min(size.height * 0.56, size.width * 1.28),
      size.width / _ratio,
    );
    final width = height * _ratio;
    // The object and the window share the middle of the band.
    final left = (size.width / 2 - width * 0.585).clamp(
      size.width - width,
      0.0,
    );
    return Rect.fromLTWH(left, 0, width, height);
  }

  @override
  State<R99Room> createState() => _R99RoomState();
}

class _R99RoomState extends State<R99Room> with TickerProviderStateMixin {
  /// The camera is pulled by a spring as the object is, but a heavy camera
  /// does not swing over. It is nearly at rest when the object lands.
  static final SpringDescription _pan = SpringDescription.withDurationAndBounce(
    duration: const Duration(milliseconds: 760),
  );

  /// The ground is there when the page turns in, and gone before the window
  /// comes back.
  static final SpringDescription _slide =
      SpringDescription.withDurationAndBounce(
        duration: const Duration(milliseconds: 460),
      );

  /// Nobody sees the last tenth of a pixel.
  static const Tolerance _near = Tolerance(distance: 5e-4, velocity: 0.01);

  /// Both stand at 0 for a cover and at 1 for a sheet. The sheet is drawn over
  /// the room behind the object and never overtakes it; on the way back it is
  /// out of the way early.
  late final AnimationController _camera = _controller(),
      _sheet = _controller();

  /// How deep the room lies in the dark behind a scrolled cover. A wheel goes
  /// in steps, but the light does not.
  late final AnimationController _depth = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 180),
  );

  /// The first plate is on screen, so there is a window for the rain.
  bool _hung = false;

  /// It has come out of the dark, and may move.
  bool _open = false;

  /// Set while the way into the interface lies over the room. It ends in the
  /// room as it is with the eye in the middle and the lamp at its full.
  ValueListenable<bool>? _hidden;
  bool get _seen => !(_hidden?.value ?? false);

  void _show() => setState(() {});

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final hidden = R99Surroundings.maybeOf(context)?.hidden;
    if (hidden == _hidden) return;
    _hidden?.removeListener(_show);
    _hidden = hidden?..addListener(_show);
  }

  late final R99Gaze _gaze = R99Gaze(this);
  late final R99Light _light = R99Light(widget.plate);

  /// The object that stands on the plinth, or null while it is changing.
  R99Plate? _standing;

  AnimationController _controller() => AnimationController(
    vsync: this,
    value: widget.page == R99Page.sheet ? 1 : 0,
  );

  void _sink() {
    final deep = ((widget.sunk?.value ?? 0) / 220).clamp(0.0, 1.0);
    if (deep == _depth.value) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _depth.value = deep;
    } else {
      _depth.animateTo(deep, curve: Curves.easeOut);
    }
  }

  @override
  void initState() {
    super.initState();
    widget.sunk?.addListener(_sink);
    _camera.addStatusListener((status) {
      // The rain begins and ends with the window in the picture.
      if (!status.isAnimating) setState(() {});
    });
  }

  @override
  void didUpdateWidget(R99Room oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.sunk != widget.sunk) {
      oldWidget.sunk?.removeListener(_sink);
      widget.sunk?.addListener(_sink);
      _sink();
    }
    if (oldWidget.page == widget.page) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _camera.value = _sheet.value = _goal;
    } else {
      R99Conductor.wait(context, _go);
    }
  }

  /// After this frame: without animations it is there while it is built.
  void _openUp() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted && !_open) setState(() => _open = true);
  });

  double get _goal => widget.page == R99Page.sheet ? 1 : 0;

  /// Lays a picture of the size of [wide] at [t] of the way to [close].
  static Matrix4 _between(Rect wide, Rect close, double t) {
    final place = Rect.lerp(wide, close, t)!;
    return Matrix4.translationValues(place.left, place.top, 0)..scaleByDouble(
      place.width / wide.width,
      place.height / wide.height,
      1,
      1,
    );
  }

  /// The picture is a little larger than its place, and sways in it with the
  /// eye.
  static Matrix4 _sway(Matrix4 place, Size size, Offset eye) {
    final by = R99Depth.swayOf(eye);
    return place
      ..translateByDouble(
        size.width * (0.5 + by.dx),
        size.height * (0.5 + by.dy),
        0,
        1,
      )
      ..scaleByDouble(R99Depth.overscan, R99Depth.overscan, 1, 1)
      ..translateByDouble(-size.width / 2, -size.height / 2, 0, 1);
  }

  void _go() {
    if (!mounted) return;
    final goal = _goal;
    if (_camera.value == goal && _sheet.value == goal) return;
    _pull(_camera, _pan, goal);
    _pull(_sheet, _slide, goal);
  }

  /// Lets [spring] pull [controller] to [goal], from where it is and with the
  /// speed it has.
  static void _pull(
    AnimationController controller,
    SpringDescription spring,
    double goal,
  ) => controller.animateWith(
    SpringSimulation(
      spring,
      controller.value,
      goal,
      controller.velocity,
      tolerance: _near,
      snapToEnd: true,
    ),
  );

  @override
  void dispose() {
    widget.sunk?.removeListener(_sink);
    _hidden?.removeListener(_show);
    _depth.dispose();
    _camera.dispose();
    _sheet.dispose();
    _gaze.dispose();
    _light.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final R99Room(:style, :plate, :page, :railWidth, :clock) = widget;
    final still = MediaQuery.disableAnimationsOf(context);
    final typing = MediaQuery.viewInsetsOf(context).bottom > 0;
    final inset = MediaQuery.paddingOf(context).top;
    final cover = page == R99Page.cover;
    return R99Eyes(
      gaze: _gaze,
      lit: _open && _seen,
      child: IgnorePointer(
        child: ExcludeSemantics(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final size = constraints.biggest;
              final aside = R99Room.asideIn(size, railWidth);
              final band = R99Room.bandIn(size, railWidth, typing: typing);
              final seen = cover || aside == 0 || _camera.value < 1;
              final wide = R99Room.frameIn(size);
              final close = R99Room.frameIn(
                size,
                page: R99Page.sheet,
                railWidth: railWidth,
                inset: inset,
                typing: typing,
              );
              return ClipRect(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ColoredBox(color: style.background),
                    AnimatedBuilder(
                      animation: Listenable.merge([_camera, _gaze]),
                      // The picture is laid out and painted once, and then only
                      // moved: a layout for every step costs more than a frame
                      // may take.
                      builder: (context, child) => Transform(
                        transform: _sway(
                          _between(wide, close, _camera.value),
                          wide.size,
                          _gaze.eye,
                        ),
                        child: child,
                      ),
                      child: _Fixed(
                        size: wide.size,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            AnimatedSwitcher(
                              duration: still
                                  ? Duration.zero
                                  : const Duration(milliseconds: 560),
                              switchInCurve: Curves.easeOut,
                              // Day stays whole underneath until night covers it;
                              // fading both would dip to black.
                              switchOutCurve: const Threshold(0),
                              layoutBuilder: (current, previous) => Stack(
                                fit: StackFit.expand,
                                children: [...previous, ?current],
                              ),
                              child: R99Morph(
                                key: ValueKey(style.brightness),
                                plate: plate,
                                brightness: style.brightness,
                                gaze: _gaze,
                                light: _light,
                                // The sand in the glass is drawn over it.
                                isFirm: () =>
                                    _standing == R99Plate.focus &&
                                    widget.remaining?.value != null,
                                onHung: () {
                                  if (!_hung) setState(() => _hung = true);
                                },
                                onStand: (plate) {
                                  if (mounted && plate != _standing) {
                                    setState(() => _standing = plate);
                                  }
                                },
                              ),
                            ),
                            if (widget.remaining case final remaining?
                                when !still)
                              _WithObject(
                                gaze: _gaze,
                                child: R99Sand(
                                  time: remaining,
                                  stands:
                                      plate == R99Plate.focus &&
                                      _standing == plate,
                                  brightness: style.brightness,
                                ),
                              ),
                            // Above the sand, which lies in the same light.
                            R99Lamplight(
                              lit:
                                  style.isDark &&
                                  _hung &&
                                  _seen &&
                                  (cover || aside > 0 || band > 0),
                              lamp: _light.lamp,
                            ),
                            AnimatedOpacity(
                              opacity: _hung ? 1 : 0,
                              duration: still ? Duration.zero : R99Motion.enter,
                              curve: Curves.easeOut,
                              onEnd: _openUp,
                              // Beside a sheet the window is out of the picture.
                              child: TickerMode(
                                enabled: seen,
                                child: R99Window(
                                  style: style,
                                  clock: clock,
                                  gaze: _gaze,
                                  passage: _light.passage,
                                ),
                              ),
                            ),
                            // Up close, or from afar, the wall ends before the
                            // screen does.
                            if (aside > 0 || band > 0)
                              CustomPaint(
                                painter: _WallEndPainter(
                                  style.background,
                                  _camera,
                                  left: band > 0 && close.left > railWidth,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    RepaintBoundary(
                      child: CustomPaint(
                        painter: _ScrimPainter(
                          style: style,
                          frame: wide,
                          fills: R99Room.fills(size),
                          turn: _camera,
                        ),
                      ),
                    ),
                    RepaintBoundary(
                      child: CustomPaint(
                        painter: aside == 0 && band == 0
                            ? _VeilPainter(
                                ground: style.background,
                                dark: style.isDark,
                                turn: _sheet,
                              )
                            : _SheetPainter(
                                ground: style.background,
                                rest: aside > 0
                                    ? math.min(
                                        railWidth + aside,
                                        close.left +
                                            close.width * R99Room._window,
                                      )
                                    : inset + band,
                                object: aside > 0
                                    ? wide.left + wide.width * R99Room._side
                                    : wide.top + wide.height * R99Room._foot,
                                across: aside > 0,
                                rail: railWidth,
                                dark: style.isDark,
                                sheet: _sheet,
                                camera: _camera,
                              ),
                      ),
                    ),
                    if (widget.sunk != null)
                      RepaintBoundary(
                        child: CustomPaint(
                          painter: _SinkingPainter(
                            style.background,
                            _depth,
                            _camera,
                          ),
                        ),
                      ),
                    if (aside > 0)
                      Positioned(
                        left: railWidth,
                        top: 24,
                        width: aside,
                        child: _Caption(
                          style: style,
                          plate: cover ? null : plate,
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Keeps what is drawn over the object where the object is seen.
class _WithObject extends StatelessWidget {
  const _WithObject({required this.gaze, required this.child});

  final R99Gaze gaze;
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => AnimatedBuilder(
      animation: gaze,
      builder: (context, child) => Transform.translate(
        offset:
            R99Depth.object(gaze.eye) *
            (constraints.maxWidth / R99Reel.plate.width),
        child: child,
      ),
      child: child,
    ),
  );
}

/// Gives [child] a size of its own, whatever room there is, and a layer, so
/// that moving it does not paint it again.
class _Fixed extends StatelessWidget {
  const _Fixed({required this.size, required this.child});

  final Size size;
  final Widget child;

  @override
  Widget build(BuildContext context) => OverflowBox(
    alignment: Alignment.topLeft,
    minWidth: size.width,
    maxWidth: size.width,
    minHeight: size.height,
    maxHeight: size.height,
    child: RepaintBoundary(child: child),
  );
}

/// The dark behind a cover that is scrolled. A page beside the figure has the
/// room lit again.
class _SinkingPainter extends CustomPainter {
  _SinkingPainter(this.ground, this.sunk, this.turn)
    : super(repaint: Listenable.merge([sunk, turn]));

  final Color ground;
  final Animation<double> sunk;
  final Animation<double> turn;

  @override
  void paint(Canvas canvas, Size size) {
    final deep = Curves.easeOut.transform(sunk.value);
    final alpha = 0.9 * deep * (1 - turn.value.clamp(0.0, 1.0));
    if (alpha > 0) {
      canvas.drawRect(
        Offset.zero & size,
        Paint()..color = ground.withValues(alpha: alpha),
      );
    }
  }

  @override
  bool shouldRepaint(_SinkingPainter oldDelegate) =>
      oldDelegate.ground != ground ||
      oldDelegate.sunk != sunk ||
      oldDelegate.turn != turn;
}

/// The number of the figure and its caption, over the strip. They name what
/// stands there: they go when it begins to change, and come back when there is
/// something new to name.
class _Caption extends StatefulWidget {
  const _Caption({required this.style, required this.plate});

  final R99Style style;

  /// Null where the figure has no caption.
  final R99Plate? plate;

  @override
  State<_Caption> createState() => _CaptionState();
}

class _CaptionState extends State<_Caption>
    with SingleTickerProviderStateMixin {
  static const _wait = Duration(milliseconds: 720),
      _out = Duration(milliseconds: 110),
      _in = Duration(milliseconds: 240);

  late R99Plate? _shown = widget.plate;
  late final AnimationController _ink =
      AnimationController(vsync: this, value: 1)..addStatusListener((status) {
        // The old ink has gone: set the new line.
        if (!status.isDismissed || _shown == widget.plate) return;
        setState(() => _shown = widget.plate);
        if (widget.plate != null) _ink.animateTo(1, duration: _in);
      });

  @override
  void didUpdateWidget(_Caption oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.plate == widget.plate) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _shown = widget.plate;
      _ink.value = 1;
    } else {
      R99Conductor.wait(context, _go);
    }
  }

  void _go() {
    if (!mounted) return;
    if (_shown == widget.plate) {
      _ink.animateTo(1, duration: _in);
      return;
    }
    // Without an old line there is still the time in which it would go.
    _ink.value = _shown == null ? 0.001 : math.max(_ink.value, 0.001);
    final total = widget.plate == null ? _out : _wait;
    _ink.animateBack(
      0,
      duration: total,
      curve: Interval(0, _out.inMicroseconds / total.inMicroseconds),
    );
  }

  @override
  void dispose() {
    _ink.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final style = widget.style, plate = _shown;
    if (plate == null) return const SizedBox.shrink();
    return FadeTransition(
      opacity: _ink,
      child: Padding(
        padding: const EdgeInsetsDirectional.only(start: 26),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 10,
              children: [
                Text(
                  '0${plate.index + 1}',
                  textScaler: TextScaler.noScaling,
                  style: R99Type.style(
                    size: 76,
                    color: style.titleTop,
                    height: 0.95,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: R99StarMark(color: style.star, size: 17),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              plate.caption,
              textScaler: TextScaler.noScaling,
              style: R99Type.voice(style.camel, size: 21),
            ),
          ],
        ),
      ),
    );
  }
}

/// The sheet a page is read on. It has no edge: the light of the strip, or of
/// the band, runs out into it. It is drawn over the room from the far side,
/// or from below, and stays behind the object all the way.
class _SheetPainter extends CustomPainter {
  _SheetPainter({
    required this.ground,
    required this.rest,
    required this.object,
    required this.across,
    required this.rail,
    required this.dark,
    required this.sheet,
    required this.camera,
  }) : super(repaint: Listenable.merge([sheet, camera]));

  final Color ground;

  /// Where the sheet ends at last, and where the object ends at first.
  final double rest, object;

  /// Whether it comes from the side.
  final bool across;
  final double rail;
  final bool dark;
  final Animation<double> sheet, camera;

  /// How far the light reaches into the sheet.
  static const double _soft = 130;

  @override
  void paint(Canvas canvas, Size size) {
    if (sheet.value <= 0) return;
    final rect = Offset.zero & size;
    final far = across ? size.width : size.height;
    final soft = across ? _soft : _soft * 0.4;
    double mix(double a, double b, double t) => a + (b - a) * t;
    final edge = math.max(
      mix(far + soft, rest, sheet.value),
      mix(math.min(object + soft + 30, far + soft), rest, camera.value),
    );
    double at(double x) => (x / far).clamp(0.0, 1.0);
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: across ? Alignment.centerLeft : Alignment.topCenter,
          end: across ? Alignment.centerRight : Alignment.bottomCenter,
          colors: [
            ground.withValues(alpha: 0),
            ground.withValues(alpha: 0.2),
            ground.withValues(alpha: 0.74),
            ground,
            ground,
          ],
          stops: [
            at(edge - soft),
            at(edge - soft * 0.52),
            at(edge - soft * 0.2),
            at(edge),
            1,
          ],
        ).createShader(rect),
    );
    if (!across) return;
    // The rail and the caption stand on the wall.
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          colors: [
            ground.withValues(alpha: (dark ? 0.6 : 0.66) * camera.value),
            ground.withValues(alpha: 0),
          ],
          stops: [at(rail * 0.55), at(rail + 150)],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(_SheetPainter oldDelegate) =>
      oldDelegate.ground != ground ||
      oldDelegate.rest != rest ||
      oldDelegate.object != object ||
      oldDelegate.across != across ||
      oldDelegate.rail != rail ||
      oldDelegate.dark != dark;
}

/// The sheet of a screen with no room beside or above it. It lies over the
/// whole picture, thinner at the top, where the figure still shows through.
class _VeilPainter extends CustomPainter {
  _VeilPainter({required this.ground, required this.dark, required this.turn})
    : super(repaint: turn);

  final Color ground;
  final bool dark;
  final Animation<double> turn;

  @override
  void paint(Canvas canvas, Size size) {
    final t = turn.value;
    if (t <= 0) return;
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            ground.withValues(alpha: (dark ? 0.62 : 0.7) * t),
            ground.withValues(alpha: (dark ? 0.86 : 0.88) * t),
            // Whole before the band of a phone ends, or its edge shows.
            ground.withValues(alpha: t),
          ],
          stops: const [0, 0.22, 0.5],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(_VeilPainter oldDelegate) =>
      oldDelegate.ground != ground || oldDelegate.dark != dark;
}

/// The living part of the plate: the town outside with its clock, and rain
/// between the glazing bars.
class R99Window extends StatelessWidget {
  const R99Window({
    super.key,
    required this.style,
    required this.clock,
    required this.gaze,
    required this.passage,
  });

  final R99Style style;
  final DateTime Function() clock;
  final R99Gaze gaze;
  final ValueListenable<R99Passage> passage;

  @override
  Widget build(BuildContext context) => R99Minutes(clock: clock, builder: _at);

  Widget _at(BuildContext context, DateTime now) {
    final place = R99Surroundings.maybeOf(context)?.place;
    return Stack(
      fit: StackFit.expand,
      children: [
        R99Outside(
          sun: place == null ? null : Sun.over(place, now),
          gaze: gaze,
          passage: passage,
          brightness: style.brightness,
          time: DialTime.of(now),
          // The plate has a clock without hands.
          fallback: CustomPaint(
            painter: _HandsPainter(
              time: DialTime.of(now),
              ink: style.isDark
                  ? const Color(0xFF1B1713)
                  : const Color(0xFF4A463F),
            ),
          ),
        ),
        LayoutBuilder(
          builder: (context, constraints) => Padding(
            padding: EdgeInsets.only(
              left: constraints.maxWidth * R99Anchor.window.left,
              top: constraints.maxHeight * R99Anchor.window.top,
              right: constraints.maxWidth * (1 - R99Anchor.window.right),
              bottom: constraints.maxHeight * (1 - R99Anchor.window.bottom),
            ),
            child: R99Rain(
              color: style.rain.withValues(alpha: style.isDark ? 1 : 0.85),
              density: 0.5,
              scale: 0.45,
              rising: true,
              pane: R99Anchor.pane,
            ),
          ),
        ),
      ],
    );
  }
}

class _HandsPainter extends CustomPainter {
  const _HandsPainter({required this.time, required this.ink});

  final DialTime time;
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(
      R99Anchor.clock.dx * size.width,
      R99Anchor.clock.dy * size.height,
    );
    final radius = R99Anchor.clockRadius * size.width;
    final paint = Paint()..color = ink;
    paintDialHand(
      canvas,
      center,
      time.hour,
      length: radius * 0.52,
      width: math.max(1.6, radius * 0.2),
      paint: paint,
    );
    paintDialHand(
      canvas,
      center,
      time.minute,
      length: radius * 0.84,
      width: math.max(1.2, radius * 0.13),
      paint: paint,
    );
  }

  @override
  bool shouldRepaint(_HandsPainter oldDelegate) =>
      oldDelegate.time != time || oldDelegate.ink != ink;
}

/// Lets the ground come up where text stands: the wall on the left and the
/// floor at the bottom, or everything below the band. A sheet has no use for
/// it. It fades in its own colours: a layer over the whole screen would cost
/// more than everything else that moves.
class _ScrimPainter extends CustomPainter {
  _ScrimPainter({
    required this.style,
    required this.frame,
    required this.fills,
    required this.turn,
  }) : super(repaint: turn);

  final R99Style style;
  final Rect frame;
  final bool fills;
  final Animation<double> turn;

  @override
  void paint(Canvas canvas, Size size) => paintRoomScrim(
    canvas,
    size,
    style: style,
    frame: frame,
    fills: fills,
    strength: 1 - turn.value,
  );

  @override
  bool shouldRepaint(_ScrimPainter oldDelegate) =>
      oldDelegate.style != style ||
      oldDelegate.frame != frame ||
      oldDelegate.fills != fills ||
      oldDelegate.turn != turn;
}

/// The ground under the words of a cover whose plate lies at [frame]. What
/// covers the end of the picture, at the [foot] of it, can be there before the
/// rest.
void paintRoomScrim(
  Canvas canvas,
  Size size, {
  required R99Style style,
  required Rect frame,
  required bool fills,
  required double strength,
  double? foot,
}) {
  if (strength <= 0 && (foot ?? 0) <= 0) return;
  var here = strength;
  final ground = style.background;
  void wash(Rect rect, Alignment from, Alignment to, List<double> alphas) {
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: from,
          end: to,
          colors: [
            for (final alpha in alphas) ground.withValues(alpha: alpha * here),
          ],
        ).createShader(rect),
    );
  }

  final dark = style.isDark;
  if (fills) {
    wash(
      Rect.fromLTWH(0, 0, size.width * 0.5, size.height),
      Alignment.centerLeft,
      Alignment.centerRight,
      dark ? const [0.62, 0.42, 0] : const [0.74, 0.5, 0],
    );
    final low = size.height * 0.3;
    wash(
      Rect.fromLTWH(0, size.height - low, size.width, low),
      Alignment.bottomCenter,
      Alignment.topCenter,
      dark ? const [0.8, 0.4, 0] : const [0.82, 0.45, 0],
    );
    return;
  }
  here = foot ?? strength;
  final low = frame.height * 0.46;
  wash(
    Rect.fromLTWH(0, frame.bottom - low, size.width, low + 1),
    Alignment.bottomCenter,
    Alignment.topCenter,
    const [1, 0.72, 0],
  );
  // The picture is larger than its place and moves in it.
  canvas.drawRect(
    Rect.fromLTWH(
      0,
      frame.bottom,
      size.width,
      frame.height * R99Depth.beyond + 1,
    ),
    Paint()..color = ground.withValues(alpha: here),
  );
  here = strength;
  wash(
    Rect.fromLTWH(0, 0, size.width, frame.height * 0.34),
    Alignment.topCenter,
    Alignment.bottomCenter,
    dark ? const [0.6, 0.35, 0] : const [0.7, 0.45, 0],
  );
}

/// Runs the wall out into the ground at its far end, which comes into view
/// when the camera has moved, and at the near one if [left] is set.
class _WallEndPainter extends CustomPainter {
  _WallEndPainter(this.ground, this.turn, {this.left = false})
    : super(repaint: turn);

  final Color ground;
  final Animation<double> turn;
  final bool left;

  @override
  void paint(Canvas canvas, Size size) {
    final here = (turn.value * 20).clamp(0.0, 1.0);
    if (here <= 0) return;
    void end(double from, double to, Alignment begin, Alignment end) {
      final rect = Rect.fromLTRB(from, 0, to, size.height);
      canvas.drawRect(
        rect,
        Paint()
          ..shader = LinearGradient(
            begin: begin,
            end: end,
            colors: [
              ground.withValues(alpha: 0),
              ground.withValues(alpha: here),
            ],
          ).createShader(rect),
      );
    }

    // A little over the edge, which may lie between two pixels.
    end(
      size.width * 0.8,
      size.width + 1,
      Alignment.centerLeft,
      Alignment.centerRight,
    );
    if (!left) return;
    end(-1, size.width * 0.26, Alignment.centerRight, Alignment.centerLeft);
  }

  @override
  bool shouldRepaint(_WallEndPainter oldDelegate) =>
      oldDelegate.ground != ground || oldDelegate.left != left;
}
