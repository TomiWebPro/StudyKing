import 'dart:async';

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/theme/app_icon_size.dart';

/// A [TabBar] that says when tabs lie beyond its edge: the edge fades and a
/// chevron scrolls to them (#4290, #4305, #4306). Both only appear while the
/// strip really overflows, on the side that still has tabs, in either text
/// direction.
class OverflowCueTabBar extends StatefulWidget implements PreferredSizeWidget {
  const OverflowCueTabBar({
    super.key,
    required this.tabBar,
    required this.background,
  });

  static const Key startCueKey = Key('tab-overflow-start');
  static const Key endCueKey = Key('tab-overflow-end');

  final TabBar tabBar;

  /// The colour behind the bar, which the edge fades into.
  final Color background;

  @override
  Size get preferredSize => tabBar.preferredSize;

  @override
  State<OverflowCueTabBar> createState() => _OverflowCueTabBarState();
}

class _OverflowCueTabBarState extends State<OverflowCueTabBar> {
  bool _moreBefore = false;
  bool _moreAfter = false;
  ScrollPosition? _position;

  bool _read(ScrollMetrics metrics, BuildContext? scrollContext) {
    if (metrics.axis != Axis.horizontal) return false;
    if (scrollContext != null) {
      _position = Scrollable.maybeOf(scrollContext)?.position;
    }
    final before = metrics.extentBefore > 0.5;
    final after = metrics.extentAfter > 0.5;
    if (before != _moreBefore || after != _moreAfter) {
      // Metrics can arrive during layout, where setState is not allowed.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        setState(() {
          _moreBefore = before;
          _moreAfter = after;
        });
      });
    }
    return false;
  }

  void _scroll(int direction) {
    final position = _position;
    if (position == null || !position.hasPixels) return;
    final target =
        (position.pixels + direction * position.viewportDimension / 2).clamp(
          position.minScrollExtent,
          position.maxScrollExtent,
        );
    unawaited(
      position.animateTo(
        target,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      ),
    );
  }

  Widget _cue({required bool start}) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final pointsLeft = start != rtl;
    final material = MaterialLocalizations.of(context);
    return PositionedDirectional(
      start: start ? 0 : null,
      end: start ? null : 0,
      top: 0,
      bottom: 0,
      child: DecoratedBox(
        key: start
            ? OverflowCueTabBar.startCueKey
            : OverflowCueTabBar.endCueKey,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: start
                ? AlignmentDirectional.centerStart
                : AlignmentDirectional.centerEnd,
            end: start
                ? AlignmentDirectional.centerEnd
                : AlignmentDirectional.centerStart,
            colors: [
              widget.background,
              widget.background,
              widget.background.withValues(alpha: 0),
            ],
            stops: const [0, 0.6, 1],
          ),
        ),
        child: IconButton(
          // The chevrons are drawn as they point, in either direction.
          icon: Icon(
            pointsLeft ? Icons.chevron_left : Icons.chevron_right,
            size: AppIconSize.action,
            textDirection: TextDirection.ltr,
          ),
          tooltip: start
              ? material.previousPageTooltip
              : material.nextPageTooltip,
          onPressed: () => _scroll(start ? -1 : 1),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        NotificationListener<ScrollMetricsNotification>(
          onNotification: (n) => _read(n.metrics, n.context),
          child: NotificationListener<ScrollUpdateNotification>(
            onNotification: (n) => _read(n.metrics, n.context),
            child: widget.tabBar,
          ),
        ),
        if (_moreBefore) _cue(start: true),
        if (_moreAfter) _cue(start: false),
      ],
    );
  }
}
