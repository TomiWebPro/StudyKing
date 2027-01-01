import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/utils/countdown.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/widgets/r99/r99_film.dart';

/// The sand in the hourglass on the plinth, as long as a session runs.
///
/// As much of it lies above as there is time left, and the house stands higher
/// the more has fallen. The levels are pictures traced by `bin/glass.dart` in
/// `tool/r99_plates`, whose numbers these are; the grains are drawn here. When
/// a session starts the sand rises first, and when it is over it goes back to
/// where it is on the plate.
///
/// It has to lie exactly over the plate of the hourglass.
class R99Sand extends StatefulWidget {
  const R99Sand({
    super.key,
    required this.time,
    required this.stands,
    required this.brightness,
  });

  final Countdown time;

  /// Whether the hourglass stands there, and does not just become one.
  final bool stands;
  final Brightness brightness;

  /// The part of the plate with the glass in it.
  static const Rect glass = Rect.fromLTWH(0.434, 0.275, 0.156, 0.31);

  static String assetFor(Brightness brightness) =>
      'assets/r99/morph/glass_'
      '${brightness == Brightness.dark ? 'night' : 'day'}.r99';

  @override
  State<R99Sand> createState() => _R99SandState();
}

class _R99SandState extends State<R99Sand> with TickerProviderStateMixin {
  static final Logger _logger = const Logger('R99Sand');

  /// How much of the sand is above on the plate.
  static const double _still = 0.29;

  late final AnimationController _level = AnimationController(
    vsync: this,
    value: _still,
  );
  late final AnimationController _seen = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 140),
    reverseDuration: const Duration(milliseconds: 120),
  );
  late final AnimationController _fall = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1150),
  );

  /// How well the falling grains are seen.
  late final AnimationController _grains =
      AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 320),
        reverseDuration: const Duration(milliseconds: 160),
      )..addStatusListener((status) {
        if (status.isDismissed) _fall.stop();
      });

  final Map<int, ui.Image> _pictures = {};
  final Set<int> _busy = {};
  R99Film? _film;
  Brightness? _filmed;

  bool get _runs => widget.time.value != null;

  @override
  void initState() {
    super.initState();
    widget.time.addListener(_follow);
    _level.addListener(_fetch);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _follow();
  }

  @override
  void didUpdateWidget(R99Sand oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.time != widget.time) {
      oldWidget.time.removeListener(_follow);
      widget.time.addListener(_follow);
    }
    if (oldWidget.brightness != widget.brightness) _forget();
    _follow();
  }

  void _forget() {
    _film = null;
    _filmed = null;
    for (final picture in _pictures.values) {
      picture.dispose();
    }
    _pictures.clear();
  }

  /// Brings the glass to where the time is.
  void _follow() {
    if (!widget.stands) {
      // The film that comes begins with the glass as it is on the plate.
      _seen.reverse();
      _grains.reverse();
      return;
    }
    if (_runs) {
      if (_film == null) {
        unawaited(_open());
        return;
      }
      if (_seen.isDismissed) _level.value = _still;
      _seen.forward();
      _go(widget.time.share);
      if (widget.time.resting || widget.time.share <= 0) {
        _grains.reverse();
      } else {
        if (!_fall.isAnimating) _fall.repeat();
        _grains.forward();
      }
    } else if (!_seen.isDismissed) {
      _grains.reverse();
      _go(_still);
    }
  }

  void _go(double share) {
    final way = (share - _level.value).abs();
    // Nobody sees less than this, and it comes together with the next ticks.
    if (way < 0.002) {
      if (!_runs) _seen.reverse();
      return;
    }
    unawaited(
      _level
          .animateTo(
            share,
            // A second of sand hardly moves; a new session fills the glass.
            duration: Duration(milliseconds: 420 + (900 * way).round()),
            curve: way > 0.05 ? Curves.easeInOutCubic : Curves.linear,
          )
          .then((_) {
            if (mounted && !_runs) _seen.reverse();
          }),
    );
  }

  Future<void> _open() async {
    final brightness = widget.brightness;
    if (_filmed == brightness) return;
    _filmed = brightness;
    try {
      final data = await DefaultAssetBundle.of(
        context,
      ).load(R99Sand.assetFor(brightness));
      if (!mounted || widget.brightness != brightness) return;
      _film = R99Film.parse(data);
      await R99Grain.prepare(brightness);
      await _decode(_place(_still).floor());
      if (mounted) _follow();
    } catch (error, stack) {
      _logger.w('Could not open the hourglass', error, stack);
    }
  }

  /// The first picture shows a full glass, and the last one an empty one.
  double _place(double share) => (1 - share) * (_film!.length - 1);

  /// Gets the two pictures around the level, and the ones it is going to.
  void _fetch() {
    if (_film == null) return;
    final at = _place(_level.value);
    final ahead = at + (_level.velocity < 0 ? 3 : -3);
    final low = math.min(at, _level.isAnimating ? ahead : at).floor(),
        high = math.max(at, _level.isAnimating ? ahead : at).ceil();
    for (var i = low; i <= high; i++) {
      if (i >= 0 && i < _film!.length) unawaited(_decode(i));
    }
    _pictures.removeWhere((i, picture) {
      if (i >= low - 1 && i <= high + 1) return false;
      picture.dispose();
      return true;
    });
  }

  Future<void> _decode(int i) async {
    final film = _film;
    if (film == null || _pictures.containsKey(i) || !_busy.add(i)) return;
    try {
      final picture = await film.decode(i);
      if (!mounted || film != _film || _pictures.containsKey(i)) {
        picture.dispose();
      } else {
        setState(() => _pictures[i] = picture);
      }
    } catch (error, stack) {
      _logger.w('Could not decode level $i', error, stack);
    } finally {
      _busy.remove(i);
    }
  }

  @override
  void dispose() {
    widget.time.removeListener(_follow);
    _forget();
    _level.dispose();
    _seen.dispose();
    _fall.dispose();
    _grains.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      RepaintBoundary(
        child: CustomPaint(
          painter: _LevelPainter(
            _pictures,
            _film?.length ?? 0,
            _level,
            _seen,
            R99Grain.of(widget.brightness),
          ),
        ),
      ),
      RepaintBoundary(
        child: CustomPaint(painter: _GrainPainter(_fall, _grains, _level)),
      ),
    ],
  );
}

/// The glass between two of its pictures.
class _LevelPainter extends CustomPainter {
  _LevelPainter(this.pictures, this.length, this.level, this.seen, this.grain)
    : super(repaint: Listenable.merge([level, seen]));

  final ui.Image? grain;

  /// The very map of the state, which closes pictures nobody needs any more.
  final Map<int, ui.Image> pictures;
  final int length;
  final Animation<double> level, seen;

  /// The picture for [i], or the one next to it that has come.
  ui.Image? _near(int i) {
    for (final k in [i, i - 1, i + 1, i - 2, i + 2]) {
      if (pictures[k] case final picture?) return picture;
    }
    return null;
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (seen.value <= 0 || length == 0) return;
    const glass = R99Sand.glass;
    final place = Rect.fromLTWH(
      glass.left * size.width,
      glass.top * size.height,
      glass.width * size.width,
      glass.height * size.height,
    );
    final at = (1 - level.value) * (length - 1);
    final low = _near(at.floor()), high = _near(at.ceil());
    if (low != null) paintSoftly(canvas, low, place, opacity: seen.value);
    if (high != null && high != low) {
      paintSoftly(
        canvas,
        high,
        place,
        opacity: seen.value * (low == null ? 1 : at - at.floor()),
      );
    }
    if (grain case final grain?) {
      const plate = R99Reel.plate;
      paintSoftly(
        canvas,
        grain,
        place,
        from:
            Offset.zero &
            Size(glass.width * plate.width, glass.height * plate.height),
        opacity: seen.value,
      );
    }
  }

  @override
  bool shouldRepaint(_LevelPainter oldDelegate) => true;
}

/// Grains on their way down along the thread of the picture.
class _GrainPainter extends CustomPainter {
  _GrainPainter(this.fall, this.light, this.level)
    : super(repaint: Listenable.merge([fall, light, level]));

  final Animation<double> fall, light, level;

  /// The thread of sand on the plate, as fractions of its size.
  static const double _x = 0.4912, _neck = 0.4316;

  /// How far below the neck the hill begins, from a full glass to an empty
  /// one. `bin/glass.dart` prints it.
  static const List<double> _hills = [
    0.440, 0.338, 0.314, 0.296, 0.280, 0.265, 0.250, 0.236, 0.222, 0.207, //
    0.192, 0.176, 0.159,
  ];

  /// From the measure of the renderer to a fraction of the plate.
  static const double _scale = 0.2856;
  static const int _grains = 9, _sprays = 6;

  @override
  void paint(Canvas canvas, Size size) {
    final here = light.value;
    if (here <= 0) return;
    final at = (1 - level.value).clamp(0.0, 1.0) * (_hills.length - 1);
    final hill = ui.lerpDouble(
      _hills[at.floor()],
      _hills[at.ceil()],
      at - at.floor(),
    )!;
    final x = _x * size.width;
    final top = _neck * size.height,
        foot = (_neck + hill * _scale) * size.height;
    final grain = math.max(0.75, size.width * 0.00068);
    void dot(Offset at, double alpha, [double scale = 1]) => canvas.drawCircle(
      at,
      grain * scale,
      Paint()..color = const Color(0xFFFFD9A8).withValues(alpha: alpha * here),
    );

    for (var i = 0; i < _grains; i++) {
      final t = (fall.value + i / _grains) % 1;
      // They gather speed, so they are closer together at the neck.
      final y = top + (foot - top) * (0.3 * t + 0.7 * t * t);
      dot(Offset(x + math.sin(i * 2.4) * grain * 0.45, y), 0.95);
    }
    // Some jump off the hill where the thread ends.
    for (var i = 0; i < _sprays; i++) {
      final t = (fall.value * 2 + i / _sprays) % 1;
      final side = i.isEven ? 1.0 : -1.0;
      final reach = grain * (5 + 2.6 * (i % 3));
      dot(
        Offset(
          x + side * reach * t,
          foot + grain * (-7 * t * (1 - t) * 2 + 3.2 * t * t),
        ),
        0.8 * (1 - t),
        0.8,
      );
    }
  }

  @override
  bool shouldRepaint(_GrainPainter oldDelegate) => false;
}
