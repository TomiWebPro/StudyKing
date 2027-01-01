import 'dart:math' as math;

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/theme/n77_style.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/core/widgets/r99/r99_page_turn.dart';

/// Where the room of 2077 stands while it moves: how far the camera is from
/// the cover to the thing, how far the sheet is in, where that ends, and where
/// the picture lies.
typedef N77Stand = ({double camera, double sheet, double end, Rect frame});

/// The edge of the sheet the pages lie on. It steps aside once, at 45 degrees.
///
/// The room paints the sheet, and whatever is written on it moves with it, so
/// both have to know where it is.
abstract final class N77SheetEdge {
  static const double jog = 26, step = 14;

  /// Where a sheet ends that goes on to the end of the window: so far below it
  /// that nothing of its lower edge can be seen.
  static double whole(Size size) => size.height + 40;

  /// How far a sheet that is [t] in still is from its place, in a window of
  /// [size]. It comes from the end where there is a strip beside it, and from
  /// below where there is a band over it.
  static Offset off(
    Size size, {
    required double rail,
    required double aside,
    required double band,
    required double t,
  }) => aside > 0
      ? Offset((size.width + jog - rail - aside) * (1 - t), 0)
      : Offset(0, (size.height + step - band) * (1 - t));

  /// The edge for a sheet that begins at [aside] or else at [band]. One that
  /// lies beside the room can have an [end] above that of the window.
  static List<Offset> line(
    Size size, {
    required double aside,
    required double band,
    double? end,
  }) {
    if (aside > 0) {
      final low = math.min(end ?? whole(size), whole(size));
      final bend = math.min(118.0, size.height * 0.18);
      final foot = math.min(
        size.height - math.min(150.0, size.height * 0.22),
        low - 110,
      );
      final turn = aside + (size.width - aside) * 0.72;
      return [
        Offset(aside, -2),
        Offset(aside, bend),
        Offset(aside - jog, bend + jog),
        Offset(aside - jog, foot),
        Offset(aside, foot + jog),
        Offset(aside, low - jog),
        Offset(aside + jog, low),
        Offset(turn, low),
        Offset(turn + step, low - step),
        Offset(size.width + 2, low - step),
      ];
    }
    final bend = size.width * 0.66;
    return [
      Offset(-2, band),
      Offset(bend, band),
      Offset(bend + step, band - step),
      Offset(size.width + 2, band - step),
    ];
  }

  /// What the sheet covers.
  static Path cover(
    Size size, {
    required double aside,
    required double band,
    double? end,
  }) {
    const far = 4000.0;
    final edge = line(size, aside: aside, band: band, end: end);
    return Path()..addPolygon([
      ...edge,
      if (aside > 0) ...[
        Offset(size.width + far, edge.last.dy),
        Offset(size.width + far, -2),
      ] else ...[
        Offset(size.width + 2, size.height + far),
        Offset(-2, size.height + far),
      ],
    ], true);
  }
}

/// A page that is written on the sheet, or on the wall the sheet slides over.
///
/// Neither ever leaves an empty screen: what lies on the sheet comes and goes
/// with it, and what is on the wall is covered by it and uncovered again.
class N77Ride extends StatelessWidget {
  const N77Ride({
    super.key,
    required this.stand,
    this.active = true,
    required this.wall,
    required this.child,
  });

  final ValueNotifier<N77Stand?>? stand;

  /// Off where nothing slides. It stays in the tree.
  final bool active;
  final bool wall;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final plan = active ? R99Plan.maybeOf(context) : null;
    final media = MediaQuery.sizeOf(context);
    final still = MediaQuery.disableAnimationsOf(context);
    final stand = this.stand;
    return AnimatedBuilder(
      animation: stand ?? kAlwaysCompleteAnimation,
      builder: (context, child) {
        final t = still ? null : stand?.value?.sheet;
        var off = Offset.zero;
        Path? covered;
        if (plan != null && t != null && t != (wall ? 0 : 1)) {
          final size = Size(media.width + plan.rail, media.height);
          off = N77SheetEdge.off(
            size,
            rail: plan.rail,
            aside: plan.aside,
            band: plan.band,
            t: t,
          );
          if (wall) {
            covered = N77SheetEdge.cover(
              size,
              aside: plan.aside,
              band: plan.band,
              end: stand?.value?.end,
            ).shift(off);
          }
        }
        return ClipPath(
          clipper: _Beside(covered),
          // What is on the sheet does not come up through the navigation.
          clipBehavior: off == Offset.zero ? Clip.none : Clip.antiAlias,
          child: Transform.translate(
            offset: wall ? Offset.zero : off,
            child: child,
          ),
        );
      },
      child: child,
    );
  }
}

/// Lets the bar at the head of a sheet keep to the margin of what is below it.
/// It stays in the tree in every interface, and then does nothing.
class N77Margin extends StatelessWidget {
  const N77Margin({super.key, required this.child});

  final Widget child;

  /// How far a button of a toolbar is from the edge by itself.
  static const double bar = 16;

  // These stay the same from one time to the next. A theme with other ones
  // would be another theme, and every button would go over to it.
  static const ActionIconThemeData _icons = ActionIconThemeData(
    backButtonIconBuilder: _back,
    closeButtonIconBuilder: _close,
  );

  static Widget _back(BuildContext context) =>
      _shifted(context, Icons.arrow_back);

  static Widget _close(BuildContext context) => _shifted(context, Icons.close);

  static Widget _shifted(BuildContext context, IconData icon) {
    final margin = ResponsiveUtils.screenPadding(context).left;
    return Transform.translate(
      offset: Directionality.of(context) == TextDirection.rtl
          ? Offset(bar - margin, 0)
          : Offset(margin - bar, 0),
      child: Transform.translate(
        offset: Offset(0, -(N77Head.of(context)?.up ?? 0)),
        child: Icon(icon),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (N77Style.maybeOf(context) == null) {
      return Theme(data: theme, child: child);
    }
    final margin = ResponsiveUtils.screenPadding(context).left;
    final head = N77Head.of(context);
    return Theme(
      data: theme.copyWith(
        appBarTheme: theme.appBarTheme.copyWith(
          titleSpacing: margin,
          toolbarHeight: head?.height,
          titleTextStyle: head == null
              ? null
              : theme.appBarTheme.titleTextStyle?.copyWith(
                  fontSize: head.size,
                  height: N77Head._line,
                  letterSpacing: 0,
                ),
          // There is air round an icon.
          actionsPadding: EdgeInsetsDirectional.only(
            end: margin - 12,
            bottom: 2 * (head?.up ?? 0),
          ),
        ),
        actionIconTheme: _icons,
      ),
      child: child,
    );
  }
}

/// What a page on the sheet is, in large letters, and a [fact] about what is on
/// it. In any other place it is a title like every other one. A long one gets a
/// little smaller before it is cut off.
class N77Head extends StatelessWidget {
  const N77Head(this.title, {super.key, this.fact});

  final String title;
  final String? fact;

  /// How high a line of the title is, in its letters.
  static const double _line = 1.15;

  /// How high the bar with the head is, how large its letters are, and how far
  /// above the middle of the bar it stands, as the fact hangs below it; null
  /// where there is none, or where letters are large as it is.
  static ({double height, double size, double up})? of(BuildContext context) {
    if (N77Style.maybeOf(context) == null ||
        !R99OnSheet.of(context) ||
        MediaQuery.textScalerOf(context).scale(16) > 20) {
      return null;
    }
    return ResponsiveUtils.breakpointOf(context).isXs
        ? (height: 82, size: 28, up: 13)
        : (height: 112, size: 44, up: 10);
  }

  @override
  Widget build(BuildContext context) {
    final style = N77Style.maybeOf(context);
    final head = of(context);
    if (style == null || head == null) return Text(title);
    final fact = this.fact;
    // The fact hangs below the title, which stands where it does without one.
    return Transform.translate(
      offset: Offset(0, -head.up),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // As wide as there is room, for a fact that is longer than the title.
          SizedBox(
            width: fact == null ? null : double.infinity,
            child: LayoutBuilder(
              builder: (context, room) => FittedBox(
                alignment: AlignmentDirectional.centerStart,
                fit: BoxFit.scaleDown,
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: room.maxWidth / 0.7),
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ),
          ),
          if (fact != null)
            PositionedDirectional(
              start: 0,
              end: 0,
              top: _line * MediaQuery.textScalerOf(context).scale(head.size),
              child: Text(
                fact,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(
                  context,
                ).textTheme.bodyLarge?.copyWith(color: style.textSoft),
              ),
            ),
        ],
      ),
    );
  }
}

/// Everything but what the sheet lies on.
class _Beside extends CustomClipper<Path> {
  const _Beside(this.covered);

  final Path? covered;

  @override
  Path getClip(Size size) {
    final whole = Path()..addRect(Offset.zero & size);
    final covered = this.covered;
    return covered == null
        ? whole
        : Path.combine(PathOperation.difference, whole, covered);
  }

  @override
  bool shouldReclip(_Beside oldClipper) => oldClipper.covered != covered;
}
