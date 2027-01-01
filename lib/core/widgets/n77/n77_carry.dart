import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter/rendering.dart';
import 'package:studyking/core/theme/n77_style.dart';

/// Marks something that is on more than one tab: a figure, or the one yellow
/// button. When the tabs change it goes to its place on the next one, and
/// becomes what it is there on the way.
class N77Token extends StatefulWidget {
  const N77Token({super.key, required this.tag, required this.child});

  /// The same on both tabs, or null while it is not to go along.
  final Object? tag;
  final Widget child;

  @override
  State<N77Token> createState() => _N77TokenState();
}

class _N77TokenState extends State<N77Token> {
  final ValueNotifier<bool> _gone = ValueNotifier(false);
  N77Carry? _carry;
  int? _page;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final on = context.dependOnInheritedWidgetOfExactType<N77CarryPage>();
    _page = on?.page;
    if (on?.carry == _carry) return;
    _carry?._tokens.remove(this);
    _carry = on?.carry?.._tokens.add(this);
  }

  @override
  void dispose() {
    _carry?._tokens.remove(this);
    _gone.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: _gone,
    builder: (context, gone, child) => Opacity(
      opacity: gone ? 0 : 1,
      alwaysIncludeSemantics: true,
      child: child,
    ),
    child: widget.child,
  );
}

/// Says on which tab the tokens in [child] are.
class N77CarryPage extends InheritedWidget {
  N77CarryPage({
    super.key,
    required this.carry,
    required this.page,
    required Widget child,
  }) : super(child: _Ground(child: child));

  final N77Carry? carry;
  final int? page;

  @override
  bool updateShouldNotify(N77CarryPage oldWidget) =>
      oldWidget.carry != carry || oldWidget.page != page;
}

/// What places are measured from: the page as it lies when it has come.
class _Ground extends SingleChildRenderObjectWidget {
  const _Ground({super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderGround();
}

class _RenderGround extends RenderProxyBox {}

/// Takes the tokens of one tab over to those of another.
class N77Carry extends ChangeNotifier {
  N77Carry(TickerProvider vsync)
    : _run = AnimationController(vsync: vsync, duration: long) {
    _run
      ..addListener(notifyListeners)
      ..addStatusListener((status) {
        if (status.isCompleted) clear();
      });
  }

  /// How long one is under way, and all of them, as they do not start at once.
  static const Duration way = Duration(milliseconds: 460),
      long = Duration(milliseconds: 520);
  static const int _apart = 24;

  final AnimationController _run;
  final Set<_N77TokenState> _tokens = {};
  List<_Flight> _flights = const [];

  bool get isEmpty => _flights.isEmpty;

  RenderBox? _origin;

  /// How far the page of [shot] is from its place now: the sheet may still be
  /// on its way from the side, and what goes to it goes to where it is. One
  /// that comes from below comes up to what waits for it.
  Offset _adrift(_Shot shot) {
    final origin = _origin, ground = shot.ground;
    if (origin == null || !origin.attached || !(ground?.attached ?? false)) {
      return Offset.zero;
    }
    final to = MatrixUtils.transformPoint(
      ground!.getTransformTo(origin),
      Offset.zero,
    );
    return Offset(to.dx, 0);
  }

  double _at(int index) => N77Motion.curve.transform(
    ((_run.value * long.inMilliseconds - index * _apart) / way.inMilliseconds)
        .clamp(0.0, 1.0),
  );

  void start(int from, int to, RenderBox origin) {
    _origin = origin;
    final whole = Offset.zero & origin.size;
    Map<Object, _N77TokenState> on(int page) => {
      for (final token in _tokens)
        if (token._page == page && token.widget.tag != null)
          token.widget.tag!: token,
    };
    // Whatever is still under way turns round where it is.
    final moving = {
      for (final (index, flight) in _flights.indexed)
        flight.tag: _Shot.lerp(flight.from, flight.to, _at(index), flight.over),
    };
    final old = on(from), next = on(to);
    clear();
    final flights = <_Flight>[];
    for (final MapEntry(key: tag, value: token) in next.entries) {
      final other = old[tag];
      if (other == null) continue;
      final a = moving[tag] ?? _Shot.of(other), b = _Shot.of(token);
      if (a == null || b == null) continue;
      if (!whole.overlaps(a.rect) || !whole.overlaps(b.rect)) continue;
      // The projector stands between the two ends of a long way in a wide
      // window: it goes over the thing, not through it.
      final long =
          (a.rect.center.dx - b.rect.center.dx).abs() > whole.width * 0.4;
      flights.add((
        tag: tag,
        from: a,
        to: b,
        over: whole.width >= 820 && long ? whole.height * 0.115 : 0.0,
        ends: (other, token),
      ));
    }
    if (flights.isEmpty) return;
    // The key goes last, before everything else that is under way.
    int last(_Flight flight) => flight.tag == 'act' ? 1 : 0;
    flights.sort((a, b) {
      final order = last(a) - last(b);
      return order != 0 ? order : a.from.rect.top.compareTo(b.from.rect.top);
    });
    for (final flight in flights) {
      flight.ends.$1._gone.value = flight.ends.$2._gone.value = true;
    }
    _flights = flights;
    unawaited(_run.forward(from: 0));
  }

  void clear() {
    if (_flights.isEmpty) return;
    for (final flight in _flights) {
      for (final token in [flight.ends.$1, flight.ends.$2]) {
        if (token.mounted) token._gone.value = false;
      }
    }
    _flights = const [];
    _run.stop();
    notifyListeners();
  }

  @override
  void dispose() {
    _flights = const [];
    _run.dispose();
    super.dispose();
  }
}

typedef _Flight = ({
  Object tag,
  _Shot from,
  _Shot to,
  double over,
  (_N77TokenState, _N77TokenState) ends,
});

/// One piece of text in a token, and where the letters are in it: a label can
/// be much wider than its word.
typedef _Words = ({RenderParagraph text, Rect ink, Offset at, double scale});

/// What a token looks like and where it is.
class _Shot {
  const _Shot(this.rect, this.plate, this.words, [this.ground]);

  /// What [rect] is measured from.
  final RenderBox? ground;
  final Rect rect;
  final ShapeDecoration? plate;
  final List<_Words> words;

  static _Shot? of(_N77TokenState token) {
    if (!token.mounted) return null;
    final box = token.context.findRenderObject();
    final ground = token.context
        .findAncestorRenderObjectOfType<_RenderGround>();
    if (box is! RenderBox ||
        ground == null ||
        !box.hasSize ||
        !(ModalRoute.of(token.context)?.isCurrent ?? true)) {
      return null;
    }
    final rect = MatrixUtils.transformRect(
      box.getTransformTo(ground),
      Offset.zero & box.size,
    );
    ShapeDecoration? plate;
    final words = <_Words>[];
    void look(RenderObject object) {
      if (object case RenderDecoratedBox(decoration: final ShapeDecoration d)) {
        plate ??= d;
      } else if (object case RenderPhysicalShape(
        :final color,
        clipper: ShapeBorderClipper(:final shape),
      ) when color.a > 0) {
        plate ??= ShapeDecoration(color: color, shape: shape);
      } else if (object is RenderParagraph && object.hasSize) {
        final to = object.getTransformTo(box);
        words.add((
          text: object,
          ink: _ink(object),
          at: MatrixUtils.transformPoint(to, Offset.zero),
          scale: to.storage[0],
        ));
      }
      object.visitChildren(look);
    }

    look(box);
    return rect.isEmpty ? null : _Shot(rect, plate, words, ground);
  }

  static Rect _ink(RenderParagraph text) {
    final boxes = text.getBoxesForSelection(
      TextSelection(
        baseOffset: 0,
        extentOffset: text.text.toPlainText().length,
      ),
    );
    return boxes.isEmpty
        ? Offset.zero & text.size
        : boxes
              .map((box) => box.toRect())
              .reduce((all, one) => all.expandToInclude(one));
  }

  /// Where one is on its way, which rises by [over] in the middle.
  static Rect rectAt(_Shot a, _Shot b, double t, double over) =>
      Rect.lerp(a.rect, b.rect, t)!.translate(0, -over * math.sin(math.pi * t));

  static _Shot lerp(_Shot a, _Shot b, double t, double over) => _Shot(
    rectAt(a, b, t, over),
    ShapeDecoration.lerp(a.plate, b.plate, t),
    t < 0.5 ? a.words : b.words,
  );
}

/// Paints whatever is on its way, over both pages.
class N77CarryPainter extends CustomPainter {
  N77CarryPainter(this.carry) : super(repaint: carry);

  final N77Carry carry;

  /// A plate the ground can be seen through cannot go over words.
  static ShapeDecoration? _solid(ShapeDecoration? plate, double t) {
    final color = plate?.color;
    if (color == null || color.a == 1 || color.a == 0) return plate;
    final there = math.min(1.0, math.min(t, 1 - t) * 8);
    return ShapeDecoration(
      color: color.withValues(alpha: color.a + (1 - color.a) * there),
      shape: plate!.shape,
      shadows: plate.shadows,
    );
  }

  /// Where the middle of a word is on a plate that has the size [now].
  static Offset _place(_Words words, Size plate, Size now) {
    final middle = _middle(words);
    // Words at the edge stay so far from it; others keep their share.
    double along(double at, double all, double to) => all <= 0
        ? at
        : at <= all / 2
        ? math.min(at, to / 2)
        : math.max(to - (all - at), to / 2);
    return Offset(
      along(middle.dx, plate.width, now.width),
      middle.dy / math.max(plate.height, 1) * now.height,
    );
  }

  /// Where its middle is on the plate it is on.
  static Offset _middle(_Words words) =>
      words.at + words.ink.center * words.scale;

  static String _plain(_Words words) => words.text.text.toPlainText();

  @override
  void paint(Canvas canvas, Size size) {
    for (final (index, flight) in carry._flights.indexed) {
      final _Flight(:from, :to, :over) = flight;
      final t = carry._at(index);
      final rect = _Shot.rectAt(
        from,
        to,
        t,
        over,
      ).shift(Offset.lerp(carry._adrift(from), carry._adrift(to), t)!);
      final plate = _solid(ShapeDecoration.lerp(from.plate, to.plate, t), t);
      if (plate != null) {
        plate
            .createBoxPainter(() {})
            .paint(canvas, rect.topLeft, ImageConfiguration(size: rect.size));
      }
      canvas
        ..save()
        ..clipRect(rect.inflate(1));
      final left = [...from.words];
      // Only what is largest goes along. A label that has to get past it is
      // written anew.
      final large = to.words.fold(0.0, (all, w) => math.max(all, _size(w)));
      for (final word in to.words) {
        final match = _size(word) < large
            ? -1
            : left.indexWhere((w) => _plain(w) == _plain(word));
        if (match < 0) {
          _write(
            canvas,
            word,
            rect.topLeft + _place(word, to.rect.size, rect.size),
            word.scale,
            (t - 0.32) * 2.6,
          );
          continue;
        }
        final before = left.removeAt(match);
        final a = _size(before), b = _size(word);
        _write(
          canvas,
          word,
          rect.topLeft + Offset.lerp(_middle(before), _middle(word), t)!,
          word.scale * (b == 0 ? 1 : (a + (b - a) * t) / b),
          1,
        );
      }
      for (final word in left) {
        _write(
          canvas,
          word,
          rect.topLeft + _place(word, from.rect.size, rect.size),
          word.scale,
          1 - t * 3.2,
        );
      }
      canvas.restore();
    }
  }

  static double _size(_Words words) =>
      words.text.textScaler.scale(_sizeOf(words.text.text, 14) ?? 14) *
      words.scale;

  /// The size of the first letters in [span], which may be set anywhere in it.
  static double? _sizeOf(InlineSpan span, double outer) {
    if (span is! TextSpan) return null;
    final size = span.style?.fontSize ?? outer;
    if (span.text?.isNotEmpty ?? false) return size;
    for (final child in span.children ?? const <InlineSpan>[]) {
      if (_sizeOf(child, size) case final found?) return found;
    }
    return null;
  }

  /// Writes [words] with their middle [at] a point.
  static void _write(
    Canvas canvas,
    _Words words,
    Offset at,
    double scale,
    double alpha,
  ) {
    if (alpha <= 0) return;
    final text = words.text;
    if (!text.attached) return;
    final painter = TextPainter(
      text: text.text,
      textAlign: text.textAlign,
      textDirection: text.textDirection,
      textScaler: text.textScaler,
      maxLines: text.maxLines,
    )..layout(minWidth: text.size.width, maxWidth: text.size.width + 1);
    canvas
      ..save()
      ..translate(at.dx, at.dy)
      ..scale(scale)
      ..translate(-words.ink.center.dx, -words.ink.center.dy);
    if (alpha < 1) {
      canvas.saveLayer(
        Offset.zero & painter.size,
        Paint()..color = Color.fromRGBO(0, 0, 0, alpha),
      );
    }
    painter.paint(canvas, Offset.zero);
    if (alpha < 1) canvas.restore();
    canvas.restore();
    painter.dispose();
  }

  @override
  bool shouldRepaint(N77CarryPainter oldDelegate) => oldDelegate.carry != carry;
}
