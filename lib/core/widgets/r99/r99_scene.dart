import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/widgets/r99/r99_dial.dart';
import 'package:studyking/core/widgets/r99/r99_rain.dart';

/// Where the tower and its dial sit for a given canvas.
@immutable
class R99SceneGeometry {
  const R99SceneGeometry(this.size);

  final Size size;

  bool get wide => size.width > size.height * 1.5;

  /// The tower stands clear of the text: right of centre on wide covers,
  /// a little further right on tall ones, whose text sits underneath.
  double get towerX => size.width * (wide ? 0.72 : 0.68);

  /// Scene unit. Tall covers keep the tower in the upper part.
  double get unit => wide ? size.height : math.min(size.height, 460) * 0.86;

  /// Air between the tip of the spire and the frame.
  double get headroom => unit * 0.035;

  Offset get dialCenter => Offset(towerX, headroom + unit * 0.402);
  double get dialRadius => unit * 0.088;
}

/// A clock tower over a rainy city, painted from scratch in code.
///
/// The dial tells the real time.
class R99Scene extends StatelessWidget {
  const R99Scene({super.key, required this.style, this.clock = DateTime.now});

  final R99Style style;
  final DateTime Function() clock;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Stack(
      fit: StackFit.expand,
      children: [
        RepaintBoundary(
          child: CustomPaint(painter: R99CityPainter(style: style)),
        ),
        _TowerDial(style: style, clock: clock),
        R99Rain(
          color: style.rain.withValues(alpha: style.isDark ? 1 : 0.7),
          seed: 27,
          density: 0.55,
        ),
      ],
    ),
  );
}

class _TowerDial extends StatefulWidget {
  const _TowerDial({required this.style, required this.clock});

  final R99Style style;
  final DateTime Function() clock;

  @override
  State<_TowerDial> createState() => _TowerDialState();
}

class _TowerDialState extends State<_TowerDial> {
  late DateTime _now = widget.clock();
  Timer? _timer;
  bool _still = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = MediaQuery.disableAnimationsOf(context);
    _schedule();
  }

  /// Wakes on the next second, or on the next minute when motion is reduced.
  void _schedule() {
    _timer?.cancel();
    final wait = _still
        ? Duration(
            seconds: 59 - _now.second,
            milliseconds: 1000 - _now.millisecond,
          )
        : Duration(milliseconds: 1000 - _now.millisecond);
    _timer = Timer(wait, () {
      setState(() => _now = widget.clock());
      _schedule();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      painter: _TowerDialPainter(
        style: widget.style,
        time: _now,
        showSecond: !_still,
      ),
    ),
  );
}

class _TowerDialPainter extends CustomPainter {
  const _TowerDialPainter({
    required this.style,
    required this.time,
    required this.showSecond,
  });

  final R99Style style;
  final DateTime time;
  final bool showSecond;

  @override
  void paint(Canvas canvas, Size size) {
    final geometry = R99SceneGeometry(size);
    paintTowerDial(
      canvas,
      geometry.dialCenter,
      geometry.dialRadius,
      time: DialTime.of(time),
      style: style,
      second: showSecond ? time.second / 60 : null,
    );
  }

  @override
  bool shouldRepaint(_TowerDialPainter oldDelegate) =>
      oldDelegate.style != style ||
      oldDelegate.showSecond != showSecond ||
      oldDelegate.time != time;
}

/// Inks of the city, one set per print.
class _CityInk {
  const _CityInk({
    required this.sky,
    required this.halo,
    required this.cloudLight,
    required this.cloudDark,
    required this.far,
    required this.middle,
    required this.near,
    required this.tower,
    required this.mist,
    required this.window,
    required this.rim,
    required this.coolRim,
  });

  static const night = _CityInk(
    sky: [
      Color(0xFF0F181D),
      Color(0xFF1D2C34),
      Color(0xFF3B3A36),
      Color(0xFF6E472A),
    ],
    halo: Color(0xFFEFA65A),
    cloudLight: Color(0xFF6B6259),
    cloudDark: Color(0xFF0B1216),
    far: Color(0xFF2E3233),
    middle: Color(0xFF181C1F),
    near: Color(0xFF090B0C),
    tower: Color(0xFF0C0E10),
    mist: Color(0xFFB9733D),
    window: Color(0xFFF3B56B),
    rim: Color(0xFFE39A56),
    coolRim: Color(0xFF7D98A5),
  );

  static const paper = _CityInk(
    sky: [
      Color(0xFFC9BBA4),
      Color(0xFFDCCDB5),
      Color(0xFFEBDCC2),
      Color(0xFFF1DFC0),
    ],
    halo: Color(0xFFFFF3D6),
    cloudLight: Color(0xFFF3E7D2),
    cloudDark: Color(0xFFA9977D),
    far: Color(0xFFC2AE92),
    middle: Color(0xFF8D775D),
    near: Color(0xFF4B3A2B),
    tower: Color(0xFF3A2B20),
    mist: Color(0xFFF1E2C8),
    window: Color(0xFFFBE7BE),
    rim: Color(0xFFD7B78C),
    coolRim: Color(0xFFB9A68C),
  );

  final List<Color> sky;
  final Color halo;
  final Color cloudLight;
  final Color cloudDark;
  final Color far;
  final Color middle;
  final Color near;
  final Color tower;
  final Color mist;
  final Color window;
  final Color rim;
  final Color coolRim;
}

class R99CityPainter extends CustomPainter {
  const R99CityPainter({required this.style});

  final R99Style style;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final ink = style.isDark ? _CityInk.night : _CityInk.paper;
    final geometry = R99SceneGeometry(size);
    final u = geometry.unit;
    final rect = Offset.zero & size;
    final random = math.Random(1999);

    canvas
      ..save()
      ..clipRect(rect)
      ..drawRect(
        rect,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: ink.sky,
            stops: const [0, 0.38, 0.7, 1],
          ).createShader(Rect.fromLTWH(0, 0, size.width, u * 0.95)),
      );

    _clouds(canvas, size, u, ink, random);
    // Halos are placed on the finished picture, the city is drawn below it.
    _halo(canvas, rect, geometry.dialCenter, u * 1.05, ink.halo, 0.42);
    _halo(canvas, rect, geometry.dialCenter, u * 0.36, ink.halo, 0.5);

    canvas.translate(0, geometry.headroom);
    _skyline(
      canvas,
      size,
      random,
      base: u * 0.78,
      low: u * 0.05,
      high: u * 0.2,
      unit: u * 0.1,
      color: ink.far,
      window: ink.window.withValues(alpha: style.isDark ? 0.3 : 0.5),
      windowChance: 0.05,
    );
    _mist(canvas, size, u * 0.55, u * 0.84, ink.mist, 0.3);
    _tower(canvas, size, geometry, ink);
    _skyline(
      canvas,
      size,
      random,
      base: u * 0.86,
      low: u * 0.03,
      high: u * 0.16,
      unit: u * 0.15,
      color: ink.middle,
      window: ink.window.withValues(alpha: style.isDark ? 0.75 : 0.8),
      windowChance: 0.13,
    );
    _mist(canvas, size, u * 0.7, u * 0.96, ink.mist, 0.16);
    _wires(canvas, size, u, ink);
    _skyline(
      canvas,
      size,
      random,
      base: u * 0.98,
      low: 0,
      high: u * 0.09,
      unit: u * 0.24,
      color: ink.near,
      window: ink.window,
      windowChance: 0.07,
    );
    // Tall covers have no room for it: the text covers the street.
    if (geometry.wide) _lamp(canvas, geometry, ink);
    canvas.translate(0, -geometry.headroom);
    if (!style.isDark) _engraving(canvas, size);
    canvas.restore();
  }

  void _halo(
    Canvas canvas,
    Rect rect,
    Offset center,
    double radius,
    Color color,
    double alpha,
  ) => canvas.drawRect(
    rect,
    Paint()
      ..shader = RadialGradient(
        colors: [
          color.withValues(alpha: alpha),
          color.withValues(alpha: alpha * 0.42),
          color.withValues(alpha: alpha * 0.12),
          color.withValues(alpha: 0),
        ],
        stops: const [0, 0.25, 0.6, 1],
      ).createShader(Rect.fromCircle(center: center, radius: radius)),
  );

  void _clouds(
    Canvas canvas,
    Size size,
    double u,
    _CityInk ink,
    math.Random random,
  ) {
    for (var i = 0; i < 16; i++) {
      final light = i.isEven;
      final width = u * (0.5 + random.nextDouble() * 0.9);
      final height = u * (0.03 + random.nextDouble() * 0.06);
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(
            random.nextDouble() * size.width,
            u * (0.02 + random.nextDouble() * 0.5),
          ),
          width: width,
          height: height,
        ),
        Paint()
          ..color = (light ? ink.cloudLight : ink.cloudDark).withValues(
            alpha: light ? 0.22 : 0.42,
          )
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, u * 0.035),
      );
    }
  }

  void _mist(
    Canvas canvas,
    Size size,
    double top,
    double bottom,
    Color color,
    double alpha,
  ) {
    final band = Rect.fromLTRB(0, top, size.width, bottom);
    canvas.drawRect(
      band,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            color.withValues(alpha: 0),
            color.withValues(alpha: alpha),
          ],
        ).createShader(band),
    );
  }

  void _skyline(
    Canvas canvas,
    Size size,
    math.Random random, {
    required double base,
    required double low,
    required double high,
    required double unit,
    required Color color,
    required Color window,
    required double windowChance,
  }) {
    final wall = Paint()..color = color;
    final lit = Paint()..color = window;
    void shape(List<Offset> points) =>
        canvas.drawPath(Path()..addPolygon(points, true), wall);

    var x = -unit * random.nextDouble();
    while (x < size.width) {
      final w = unit * (0.7 + random.nextDouble() * 1.1);
      final top = base - low - (high - low) * random.nextDouble();
      final mid = x + w / 2;
      canvas.drawRect(Rect.fromLTRB(x, top, x + w + 0.5, size.height), wall);
      switch (random.nextInt(6)) {
        case 0:
          shape([
            Offset(x - unit * 0.03, top + 0.5),
            Offset(mid, top - w * 0.42),
            Offset(x + w + unit * 0.03, top + 0.5),
          ]);
        case 1:
          final rise = unit * 0.28;
          shape([
            Offset(x, top + 0.5),
            Offset(x + w * 0.12, top - rise),
            Offset(x + w * 0.88, top - rise),
            Offset(x + w, top + 0.5),
          ]);
        case 2:
          final dome = math.min(w * 0.36, unit * 0.34);
          canvas
            ..drawCircle(Offset(mid, top), dome, wall)
            ..drawRect(
              Rect.fromCenter(
                center: Offset(mid, top - dome - unit * 0.05),
                width: unit * 0.05,
                height: unit * 0.16,
              ),
              wall,
            );
        case 3:
          shape([
            Offset(mid - unit * 0.12, top + 0.5),
            Offset(mid, top - unit * 0.75),
            Offset(mid + unit * 0.12, top + 0.5),
          ]);
        case 4:
          canvas.drawRect(
            Rect.fromLTRB(
              x + w * 0.2,
              top - unit * 0.13,
              x + w * 0.8,
              top + 0.5,
            ),
            wall,
          );
      }
      for (var i = random.nextInt(3); i > 0; i--) {
        final chimney = x + w * (0.12 + random.nextDouble() * 0.7);
        canvas.drawRect(
          Rect.fromLTWH(
            chimney,
            top - unit * (0.2 + random.nextDouble() * 0.16),
            unit * 0.07,
            unit * 0.45,
          ),
          wall,
        );
      }

      final pane = math.max(1.6, unit * 0.055);
      for (var wy = top + pane * 2; wy < base + unit * 0.4; wy += pane * 3.1) {
        for (var wx = x + pane * 1.4; wx < x + w - pane * 2; wx += pane * 2.5) {
          if (random.nextDouble() > windowChance) continue;
          canvas.drawRect(Rect.fromLTWH(wx, wy, pane, pane * 1.55), lit);
        }
      }
      x += w;
    }
  }

  void _tower(
    Canvas canvas,
    Size size,
    R99SceneGeometry geometry,
    _CityInk ink,
  ) {
    final u = geometry.unit;
    final cx = geometry.towerX;
    final stone = Paint()..color = ink.tower;
    final glass = Paint()..color = ink.window;
    final warm = Paint()
      ..color = ink.rim.withValues(alpha: 0.7)
      ..strokeWidth = 1;
    final cool = Paint()
      ..color = ink.coolRim.withValues(alpha: 0.38)
      ..strokeWidth = 1;
    final groove = Paint()
      ..color = ink.rim.withValues(alpha: 0.16)
      ..strokeWidth = 1;

    Offset at(double x, double y) => Offset(cx + x * u, y * u);
    Rect block(double half, double top, double bottom) =>
        Rect.fromPoints(at(-half, top), at(half, bottom));
    void shape(List<Offset> points) =>
        canvas.drawPath(Path()..addPolygon(points, true), stone);
    void edges(double half, double top, double bottom) {
      canvas
        ..drawLine(at(-half, top), at(-half, bottom), cool)
        ..drawLine(at(half, top), at(half, bottom), warm);
    }

    void cornice(double half, double y) {
      canvas
        ..drawRect(block(half, y, y + 0.014), stone)
        ..drawLine(at(-half, y), at(half, y), groove);
    }

    void pinnacle(double x, double base, double height, double half) {
      canvas.drawRect(
        Rect.fromPoints(at(x - half, base - height * 0.4), at(x + half, base)),
        stone,
      );
      shape([
        at(x - half * 1.5, base - height * 0.4),
        at(x, base - height),
        at(x + half * 1.5, base - height * 0.4),
      ]);
    }

    void lancet(double x, double top, double bottom, double half) {
      final pane = Rect.fromPoints(at(x - half, top), at(x + half, bottom));
      canvas.drawPath(
        Path()
          ..moveTo(pane.left, pane.bottom)
          ..lineTo(pane.left, pane.top + pane.width * 0.7)
          ..quadraticBezierTo(
            pane.left,
            pane.top + pane.width * 0.2,
            pane.center.dx,
            pane.top,
          )
          ..quadraticBezierTo(
            pane.right,
            pane.top + pane.width * 0.2,
            pane.right,
            pane.top + pane.width * 0.7,
          )
          ..lineTo(pane.right, pane.bottom)
          ..close(),
        glass,
      );
    }

    // Shaft.
    canvas.drawRect(
      Rect.fromPoints(at(-0.098, 0.5), Offset(cx + 0.098 * u, size.height)),
      stone,
    );
    for (final x in const [-0.066, -0.033, 0.0, 0.033, 0.066]) {
      canvas.drawLine(at(x, 0.53), at(x, 0.9), groove);
    }
    edges(0.098, 0.51, 0.9);
    glass.color = ink.window.withValues(alpha: style.isDark ? 0.8 : 0.9);
    for (final y in const [0.565, 0.665, 0.765]) {
      lancet(-0.0495, y, y + 0.05, 0.0075);
      lancet(0.0495, y, y + 0.05, 0.0075);
    }

    // Clock stage.
    canvas.drawRect(block(0.118, 0.29, 0.51), stone);
    edges(0.118, 0.3, 0.505);
    cornice(0.132, 0.508);
    cornice(0.132, 0.286);
    for (final x in const [-0.118, 0.118]) {
      pinnacle(x, 0.29, 0.115, 0.012);
    }

    // Belfry with lit louvres.
    canvas.drawRect(block(0.082, 0.2, 0.29), stone);
    edges(0.082, 0.205, 0.285);
    glass.color = ink.window.withValues(alpha: style.isDark ? 0.55 : 0.85);
    for (final x in const [-0.044, 0.0, 0.044]) {
      lancet(x, 0.216, 0.276, 0.0125);
    }
    cornice(0.094, 0.197);
    for (final x in const [-0.084, 0.084]) {
      pinnacle(x, 0.2, 0.075, 0.008);
    }

    // Spire.
    shape([at(-0.078, 0.2), at(0, 0.035), at(0.078, 0.2)]);
    canvas
      ..drawLine(at(0, 0.035), at(0.078, 0.198), warm)
      ..drawLine(at(0, 0.035), at(-0.078, 0.198), cool)
      ..drawLine(at(0, 0.05), at(0.026, 0.198), groove)
      ..drawLine(at(0, 0.05), at(-0.026, 0.198), groove)
      ..drawLine(
        at(0, 0.045),
        at(0, 0.004),
        Paint()
          ..color = ink.tower
          ..strokeWidth = math.max(1.2, u * 0.005),
      )
      ..drawCircle(at(0, 0.02), math.max(1.4, u * 0.006), stone);
  }

  void _wires(Canvas canvas, Size size, double u, _CityInk ink) {
    final wire = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.9
      ..color = ink.near.withValues(alpha: 0.75);
    final poles = [
      for (var x = -size.width * 0.04; x < size.width * 1.2; x += u * 0.92) x,
    ];
    final top = u * 0.6;
    for (var i = 0; i < poles.length; i++) {
      final x = poles[i];
      canvas
        ..drawRect(
          Rect.fromLTWH(x - u * 0.004, top, u * 0.008, u * 0.42),
          wire..style = PaintingStyle.fill,
        )
        ..drawRect(
          Rect.fromLTWH(x - u * 0.036, top + u * 0.02, u * 0.072, u * 0.006),
          wire,
        );
      wire.style = PaintingStyle.stroke;
      if (i == poles.length - 1) break;
      for (final side in const [-0.032, 0.032]) {
        final from = Offset(x + side * u, top + u * 0.02);
        final to = Offset(poles[i + 1] + side * u, top + u * 0.02);
        canvas.drawPath(
          Path()
            ..moveTo(from.dx, from.dy)
            ..quadraticBezierTo(
              (from.dx + to.dx) / 2,
              from.dy + u * 0.1,
              to.dx,
              to.dy,
            ),
          wire,
        );
      }
    }
  }

  void _lamp(Canvas canvas, R99SceneGeometry geometry, _CityInk ink) {
    final u = geometry.unit;
    final x = geometry.towerX + u * 0.44;
    final iron = Paint()..color = ink.near;
    final head = Offset(x, u * 0.7);
    _halo(
      canvas,
      Rect.fromCircle(center: head, radius: u * 0.22),
      head,
      u * 0.22,
      ink.halo,
      style.isDark ? 0.62 : 0.8,
    );
    canvas
      ..drawRect(
        Rect.fromLTRB(
          x - u * 0.006,
          head.dy,
          x + u * 0.006,
          geometry.size.height,
        ),
        iron,
      )
      ..drawRect(
        Rect.fromCenter(
          center: Offset(x, head.dy + u * 0.05),
          width: u * 0.05,
          height: u * 0.007,
        ),
        iron,
      )
      ..drawPath(
        Path()..addPolygon([
          Offset(x - u * 0.017, head.dy + u * 0.028),
          Offset(x - u * 0.024, head.dy - u * 0.028),
          Offset(x + u * 0.024, head.dy - u * 0.028),
          Offset(x + u * 0.017, head.dy + u * 0.028),
        ], true),
        Paint()
          ..color = style.isDark
              ? const Color(0xFFFFE2AE)
              : const Color(0xFFFFF6DF),
      )
      ..drawPath(
        Path()..addPolygon([
          Offset(x - u * 0.031, head.dy - u * 0.027),
          Offset(x, head.dy - u * 0.055),
          Offset(x + u * 0.031, head.dy - u * 0.027),
        ], true),
        iron,
      );
  }

  /// The day print is an engraving: ruled lines, heavier towards the top.
  void _engraving(Canvas canvas, Size size) {
    final rule = Paint()..strokeWidth = 0.8;
    for (double y = 1; y < size.height; y += 3) {
      rule.color = const Color(
        0xFF3A2B20,
      ).withValues(alpha: 0.13 - 0.07 * (y / size.height));
      canvas.drawLine(Offset(0, y), Offset(size.width, y), rule);
    }
  }

  @override
  bool shouldRepaint(R99CityPainter oldDelegate) => oldDelegate.style != style;
}
