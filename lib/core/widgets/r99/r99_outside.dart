import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/widgets/r99/r99_depth.dart';
import 'package:studyking/core/widgets/r99/r99_dial.dart';
import 'package:studyking/core/widgets/r99/r99_film.dart';
import 'package:studyking/core/widgets/r99/r99_gaze.dart';
import 'package:studyking/core/widgets/r99/r99_light.dart';

/// The town in its five depths, and what puts them together.
class R99Town {
  R99Town._(this.shader, this.depths, this.glow);

  static final Logger _logger = const Logger('R99Town');

  final ui.FragmentShader shader;
  final ui.Image depths, glow;

  /// Null where it cannot be had. The plates have a town of their own, which
  /// then has to do.
  static Future<R99Town?> open(AssetBundle bundle) async {
    try {
      final (program, depths, glow) = await (
        ui.FragmentProgram.fromAsset('shaders/r99_outside.frag'),
        _picture(bundle, 'assets/r99/town.png'),
        _picture(bundle, 'assets/r99/town_glow.png'),
      ).wait;
      return R99Town._(program.fragmentShader(), depths, glow);
    } catch (error, stack) {
      _logger.w('The town outside stays a picture', error, stack);
      return null;
    }
  }

  static Future<ui.Image> _picture(AssetBundle bundle, String asset) async {
    final codec = await ui.instantiateImageCodec(
      (await bundle.load(asset)).buffer.asUint8List(),
    );
    try {
      return (await codec.getNextFrame()).image;
    } finally {
      codec.dispose();
    }
  }

  void dispose() {
    shader.dispose();
    depths.dispose();
    glow.dispose();
  }
}

/// What the window shows, for whoever looks from [gaze]: roofs that move over
/// each other, a sky that goes along, and a tower that tells the time.
///
/// With the eye in the middle it is what the plate shows, so nobody sees it
/// come.
class R99Outside extends StatefulWidget {
  const R99Outside({
    super.key,
    required this.gaze,
    required this.passage,
    required this.brightness,
    required this.time,
    required this.fallback,
  });

  final R99Gaze gaze;
  final ValueListenable<R99Passage> passage;
  final Brightness brightness;
  final DialTime time;

  /// Shown on the plate until the town has come.
  final Widget fallback;

  /// The part of the plate with the window in it.
  static const Rect window = Rect.fromLTRB(0.596, 0.066, 0.78, 0.478);

  /// That part in a plate of [size].
  static Rect windowIn(Size size) => Rect.fromLTRB(
    window.left * size.width,
    window.top * size.height,
    window.right * size.width,
    window.bottom * size.height,
  );

  @override
  State<R99Outside> createState() => _R99OutsideState();
}

class _R99OutsideState extends State<R99Outside>
    with SingleTickerProviderStateMixin {
  R99Town? _town;
  bool _asked = false;

  /// Night and day, which pass into each other as the plates do.
  late final AnimationController _day = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 560),
    value: widget.brightness == Brightness.light ? 1 : 0,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_asked) return;
    _asked = true;
    unawaited(
      R99Town.open(DefaultAssetBundle.of(context)).then((town) {
        if (mounted) {
          setState(() => _town = town);
        } else {
          town?.dispose();
        }
      }),
    );
  }

  @override
  void didUpdateWidget(R99Outside oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.brightness == widget.brightness) return;
    final goal = widget.brightness == Brightness.light ? 1.0 : 0.0;
    if (MediaQuery.disableAnimationsOf(context)) {
      _day.value = goal;
    } else {
      // The new plate comes with this curve, whichever of them it is.
      unawaited(
        goal == 1
            ? _day.animateTo(1, curve: Curves.easeOut)
            : _day.animateBack(0, curve: Curves.easeOut),
      );
    }
  }

  @override
  void dispose() {
    _day.dispose();
    _town?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final town = _town;
    if (town == null) return widget.fallback;
    return RepaintBoundary(
      child: CustomPaint(
        painter: R99OutsidePainter(
          town: town,
          gaze: widget.gaze,
          passage: widget.passage,
          day: _day,
          time: widget.time,
        ),
      ),
    );
  }
}

class R99OutsidePainter extends CustomPainter {
  R99OutsidePainter({
    required this.town,
    required this.gaze,
    required this.passage,
    required this.day,
    required this.time,
  }) : super(repaint: Listenable.merge([gaze, passage, day]));

  final R99Town town;
  final R99Gaze gaze;
  final ValueListenable<R99Passage> passage;
  final Animation<double> day;
  final DialTime time;

  @override
  void paint(Canvas canvas, Size size) {
    const window = R99Outside.window, plate = R99Reel.plate;
    Offset wall(Offset corner) => R99Depth.wallAt(
      Offset(corner.dx * plate.width, corner.dy * plate.height),
    );
    final from = wall(window.topLeft), to = wall(window.bottomRight);
    final eye = R99Depth.eyeOf(gaze.eye);
    final hour = R99Hour.lerp(
      passage.value.hour(Brightness.dark),
      passage.value.hour(Brightness.light),
      day.value,
    );
    final place = R99Outside.windowIn(size);
    final shader = town.shader;
    var i = 0;
    void put(double value) => shader.setFloat(i++, value);
    void tone(R99Tone tone) {
      put(tone.$1);
      put(tone.$2);
      put(tone.$3);
    }

    put(place.width);
    put(place.height);
    put(from.dx);
    put(from.dy);
    put(to.dx - from.dx);
    put(from.dy - to.dy);
    put(eye.dx);
    put(eye.dy);
    put(hour.day);
    tone(hour.low);
    tone(hour.mid);
    tone(hour.top);
    tone(hour.shade);
    tone(hour.beam);
    tone(hour.warm);
    put(hour.stars);
    put(hour.clouds);
    put(time.hour * 2 * math.pi);
    put(time.minute * 2 * math.pi);
    shader
      ..setImageSampler(0, town.depths, filterQuality: FilterQuality.low)
      ..setImageSampler(1, town.glow, filterQuality: FilterQuality.low);
    canvas
      ..save()
      ..translate(place.left, place.top)
      ..drawRect(Offset.zero & place.size, Paint()..shader = shader)
      ..restore();
  }

  @override
  bool shouldRepaint(R99OutsidePainter oldDelegate) =>
      oldDelegate.town != town ||
      oldDelegate.gaze != gaze ||
      oldDelegate.passage != passage ||
      oldDelegate.time != time;
}
