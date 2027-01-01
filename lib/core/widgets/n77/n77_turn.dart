import 'dart:async';

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/theme/n77_style.dart';
import 'package:studyking/core/widgets/n77/n77_carry.dart';
import 'package:studyking/core/widgets/n77/n77_extent.dart';
import 'package:studyking/core/widgets/n77/n77_sheet.dart';
import 'package:studyking/core/widgets/n77/n77_wipe.dart';

/// How one tab of the 2077 interface becomes the next.
///
/// One page, the cover, is written on the wall of the room. The others lie on
/// the sheet: they come in and go out with it, and between two of them one edge
/// of light takes the old one off and puts the new one on. At no time is there
/// an empty screen, and what is on both pages goes from one to the other.
class N77Turn extends ChangeNotifier {
  N77Turn(TickerProvider vsync, {required int page, required int? cover})
    : _page = page,
      _cover = cover,
      _sheet = page == cover ? null : page {
    _wipe = AnimationController(vsync: vsync, duration: wipe, value: 1)
      ..addListener(notifyListeners)
      ..addStatusListener((status) {
        if (!status.isCompleted) return;
        _old = null;
        notifyListeners();
      });
    _words = AnimationController(vsync: vsync, value: page == cover ? 1 : 0)
      ..addListener(notifyListeners);
    carry = N77Carry(vsync);
  }

  /// How long the edge takes over the sheet.
  static const Duration wipe = Duration(milliseconds: 380);

  /// The same from both ends, so that the edge can turn round anywhere.
  static const Curve _way = Cubic(0.645, 0.045, 0.355, 0.955);

  /// How long the words on the wall take to go and to come back.
  static const Duration leaving = Duration(milliseconds: 200),
      returning = Duration(milliseconds: 420);

  late final AnimationController _wipe, _words;
  late final N77Carry carry;

  /// The page on the wall, or null while something lies over that page as well.
  int? get cover => _cover;
  int? _cover;
  set cover(int? to) {
    if (to == _cover) return;
    _cover = to;
    // What lies over it brings its own way in and out.
    _sheet = _page == to ? null : _sheet ?? _page;
    _old = null;
    _words.value = _page == to ? 1 : 0;
  }

  int _page;

  /// What lies on the sheet, and what the edge has not yet taken off it.
  int? _sheet, _old;
  bool _forward = true;

  /// Where the room stands.
  ValueNotifier<N77Stand?>? get stand => _stand;
  ValueNotifier<N77Stand?>? _stand;
  set stand(ValueNotifier<N77Stand?>? to) {
    if (to == _stand) return;
    _stand?.removeListener(_moved);
    _stand = to?..addListener(_moved);
  }

  /// Is told how long the page in front is.
  ValueNotifier<double?>? foot;

  int get page => _page;

  /// The sheet has left, and what was on it with it.
  void _moved() {
    if (_page != cover || _sheet == null || _stand?.value?.sheet != 0) return;
    _sheet = _old = null;
    notifyListeners();
  }

  /// The pages somebody can see something of.
  Set<int> get shown => {_page, ?_sheet, ?_old, if (_words.value > 0) ?cover};

  /// Shows [page] at once.
  void jump(int page) {
    _page = page;
    _old = null;
    _sheet = page == cover ? null : page;
    _wipe.value = 1;
    _words.value = page == cover ? 1 : 0;
    carry.clear();
    notifyListeners();
  }

  /// Goes over to [page]. [origin] is where the pages lie.
  void go(int page, RenderBox? origin) {
    if (page == _page) return;
    final from = _page;
    _page = page;
    if (origin != null) carry.start(from, page, origin);
    if (page == cover) {
      _words
        ..duration = returning
        ..forward();
      // Nothing moves the sheet where there is no room.
      if (_stand?.value == null) _sheet = _old = null;
    } else {
      if (_words.value > 0) {
        unawaited(_words.animateBack(0, duration: leaving * _words.value));
      }
      final lies = _stand?.value?.sheet == 0 ? null : _sheet;
      if (lies == null || lies == page) {
        // The edge turns round if the old page is wanted again.
        _sheet = page;
      } else if (_old == page && _wipe.isAnimating) {
        _old = lies;
        _sheet = page;
        _forward = !_forward;
        final at = 1 - _wipe.value;
        unawaited(_wipe.forward(from: at));
      } else if (_wipe.isAnimating && _wipe.value < 0.3) {
        // A third page takes the place of the second, which has hardly come.
        _sheet = page;
      } else {
        _old = lies;
        _sheet = page;
        _forward = page > lies;
        unawaited(_wipe.forward(from: 0));
      }
    }
    notifyListeners();
  }

  /// How the edge stands to [page], or null if it is all there.
  N77Edge? edgeOf(int page) {
    if (page == cover) {
      final t = _words.value;
      if (t == 1) return null;
      return _page == cover
          ? (
              t: N77Motion.curve.transform(t),
              forward: true,
              away: false,
              lit: true,
            )
          : (
              t: Curves.easeIn.transform(1 - t),
              forward: false,
              away: true,
              lit: true,
            );
    }
    if (_old == null) return null;
    final t = _wipe.value;
    // Both have the same edge, so that one ends where the other begins.
    final at = _way.transform(t);
    if (page == _sheet) {
      return (t: at, forward: _forward, away: false, lit: true);
    }
    if (page == _old) return (t: at, forward: _forward, away: true, lit: false);
    return null;
  }

  @override
  void dispose() {
    stand = null;
    carry.dispose();
    _wipe.dispose();
    _words.dispose();
    super.dispose();
  }
}

/// An edge of light on a page; see [N77Wipe].
typedef N77Edge = ({double t, bool forward, bool away, bool lit});

/// One of the pages in the change of tabs. Where nothing is wiped it stays in
/// the tree and does nothing.
class N77Leaf extends StatelessWidget {
  const N77Leaf({
    super.key,
    required this.turn,
    required this.page,
    required this.from,
    required this.wall,
    required this.child,
  });

  final N77Turn? turn;
  final int? page;

  /// Where the page begins, beside the room.
  final double from;

  /// Whether the page is the one that can lie on the wall.
  final bool wall;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final turn = this.turn, page = this.page;
    final style = turn == null ? null : N77Style.maybeOf(context);
    return N77Ride(
      stand: turn?.stand,
      active: turn != null && (!wall || turn.cover == page),
      wall: wall,
      child: AnimatedBuilder(
        animation: turn ?? kAlwaysCompleteAnimation,
        builder: (context, child) {
          final edge = page == null ? null : turn?.edgeOf(page);
          return N77Wipe(
            style: edge != null && edge.lit ? style : null,
            t: edge?.t ?? 1,
            forward: edge?.forward ?? true,
            away: edge?.away ?? false,
            from: wall && turn?.cover == page ? 0 : from,
            end: wall && turn?.cover == page ? null : turn?.stand?.value?.end,
            slide: wall ? 0 : N77Wipe.shift,
            child: child!,
          );
        },
        child: N77CarryPage(
          carry: turn?.carry,
          page: page,
          child: N77Extent(
            foot: turn?.foot,
            // On the wall there is no sheet.
            active: () =>
                turn != null && turn.page == page && turn.cover != page,
            child: child,
          ),
        ),
      ),
    );
  }
}
