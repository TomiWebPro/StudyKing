import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/theme/n77_shapes.dart';
import 'package:studyking/core/theme/n77_style.dart';
import 'package:studyking/core/utils/time_utils.dart';
import 'package:studyking/core/widgets/r99/r99_conductor.dart';
import 'package:studyking/core/widgets/r99/r99_minutes.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

/// A destination of [N77Rail].
typedef N77Item = ({IconData icon, IconData selectedIcon, String label});

/// Side navigation of the 2077 interface: a column of keys, and one block of
/// light that goes to the key of the current page. Its front edge arrives
/// before its back edge does.
class N77Rail extends StatelessWidget {
  const N77Rail({
    super.key,
    required this.style,
    required this.selectedIndex,
    required this.onSelected,
    required this.items,
    this.running,
    this.clock = DateTime.now,
  });

  final N77Style style;
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final List<N77Item> items;

  /// The destination where a clock runs, and what is left on it.
  final (int, ValueListenable<Duration?>)? running;
  final DateTime Function() clock;

  static double widthIn(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(148).clamp(148.0, 220.0) +
      MediaQuery.paddingOf(context).left;

  @override
  Widget build(BuildContext context) {
    final l10n = MaterialLocalizations.of(context);
    // The width holds the inset, so the page beside it starts where the room
    // reckons (#4160).
    return SizedBox(
      width: widthIn(context),
      child: SafeArea(
        right: false,
        child: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(
                      20,
                      20,
                      8,
                      24,
                    ),
                    child: N77Wordmark(style: style),
                  ),
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 10),
                    child: IntrinsicHeight(
                      child: Stack(
                        children: [
                          Positioned.fill(
                            child: _Light(
                              style: style,
                              index: selectedIndex,
                              count: items.length,
                              axis: Axis.vertical,
                            ),
                          ),
                          R99Touch(
                            child: Column(
                              children: [
                                for (final (index, item) in items.indexed)
                                  // All of one height, for the light.
                                  Expanded(
                                    child: _RailKey(
                                      style: style,
                                      item: item,
                                      tabLabel: l10n.tabLabel(
                                        tabIndex: index + 1,
                                        tabCount: items.length,
                                      ),
                                      selected: index == selectedIndex,
                                      remaining: running?.$1 == index
                                          ? running?.$2
                                          : null,
                                      onTap: () => onSelected(index),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(
                      20,
                      24,
                      0,
                      20,
                    ),
                    child: R99Minutes(
                      clock: clock,
                      builder: (context, now) => Text(
                        l10n.formatTimeOfDay(
                          TimeOfDay.fromDateTime(now),
                          alwaysUse24HourFormat:
                              MediaQuery.alwaysUse24HourFormatOf(context),
                        ),
                        textScaler: MediaQuery.textScalerOf(
                          context,
                        ).clamp(maxScaleFactor: 1.4),
                        style: N77Type.style(size: 17, color: style.textSoft),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RailKey extends StatefulWidget {
  const _RailKey({
    required this.style,
    required this.item,
    required this.tabLabel,
    required this.selected,
    required this.remaining,
    required this.onTap,
  });

  final N77Style style;
  final N77Item item;
  final String tabLabel;
  final bool selected;
  final ValueListenable<Duration?>? remaining;
  final VoidCallback onTap;

  @override
  State<_RailKey> createState() => _RailKeyState();
}

class _RailKeyState extends State<_RailKey> {
  bool _hovered = false, _focused = false;

  @override
  Widget build(BuildContext context) {
    final _RailKey(:style, :item, :selected) = widget;
    final color = selected
        ? style.signalText
        : _hovered || _focused
        ? style.text
        : style.textSoft;
    return MergeSemantics(
      child: Semantics(
        selected: selected,
        button: true,
        child: InkWell(
          onTap: widget.onTap,
          onHover: (value) => setState(() => _hovered = value),
          onFocusChange: (value) => setState(() => _focused = value),
          customBorder: const N77CutBorder(cuts: N77Cuts.end(12)),
          focusColor: Colors.transparent,
          child: DecoratedBox(
            decoration: ShapeDecoration(
              shape: N77CutBorder(
                cuts: const N77Cuts.end(12),
                side: _focused
                    ? BorderSide(color: style.focus, width: 2)
                    : BorderSide.none,
              ),
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 54),
              child: Row(
                children: [
                  const SizedBox(width: 20),
                  Icon(
                    selected ? item.selectedIcon : item.icon,
                    size: 20,
                    color: color,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.label,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          semanticsLabel: '${item.label}\n${widget.tabLabel}',
                          style: N77Type.style(
                            size: 15,
                            color: color,
                            weight: selected
                                ? FontWeight.w700
                                : FontWeight.w500,
                          ),
                        ),
                        if (widget.remaining case final remaining?)
                          ValueListenableBuilder(
                            valueListenable: remaining,
                            builder: (context, left, _) => left == null
                                ? const SizedBox.shrink()
                                : Text(
                                    formatTimer(
                                      left,
                                      l10n: AppLocalizations.of(context),
                                    ),
                                    style: N77Type.style(
                                      size: 13,
                                      color: style.signalText,
                                    ),
                                  ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The light over the bottom bar: a short bar on its upper edge.
class N77BarLight extends StatelessWidget {
  const N77BarLight({
    super.key,
    required this.style,
    required this.index,
    required this.count,
    required this.child,
  });

  final N77Style style;
  final int index, count;
  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      child,
      Positioned.fill(
        child: _Light(
          style: style,
          index: index,
          count: count,
          axis: Axis.horizontal,
        ),
      ),
    ],
  );
}

class _Light extends StatelessWidget {
  const _Light({
    required this.style,
    required this.index,
    required this.count,
    required this.axis,
  });

  final N77Style style;
  final int index, count;
  final Axis axis;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: _Edges(
      index: index.toDouble(),
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 260),
      builder: (from, to) => CustomPaint(
        painter: _LightPainter(
          style: style,
          from: from,
          to: to,
          count: count,
          axis: axis,
          rtl: Directionality.of(context) == TextDirection.rtl,
        ),
      ),
    ),
  );
}

/// Moves two edges to [index]: the one in front is there first.
class _Edges extends ImplicitlyAnimatedWidget {
  const _Edges({
    required this.index,
    required super.duration,
    required this.builder,
  });

  final double index;
  final Widget Function(double from, double to) builder;

  @override
  AnimatedWidgetBaseState<_Edges> createState() => _EdgesState();
}

class _EdgesState extends AnimatedWidgetBaseState<_Edges> {
  Tween<double>? _way;

  @override
  void forEachTween(TweenVisitor<dynamic> visitor) => _way =
      visitor(
            _way,
            widget.index,
            (dynamic value) => Tween<double>(begin: value as double),
          )
          as Tween<double>?;

  @override
  Widget build(BuildContext context) {
    final way = _way!, t = animation.value;
    final front = way.transform(
      const Interval(0, 0.6, curve: N77Motion.curve).transform(t),
    );
    final back = way.transform(
      const Interval(0.25, 1, curve: N77Motion.curve).transform(t),
    );
    return widget.builder(math.min(front, back), math.max(front, back));
  }
}

class _LightPainter extends CustomPainter {
  const _LightPainter({
    required this.style,
    required this.from,
    required this.to,
    required this.count,
    required this.axis,
    required this.rtl,
  });

  final N77Style style;
  final double from, to;
  final int count;
  final Axis axis;
  final bool rtl;

  @override
  void paint(Canvas canvas, Size size) {
    final light = Paint()..color = style.signal;
    if (axis == Axis.vertical) {
      final step = size.height / count;
      final block = Rect.fromLTRB(
        0,
        from * step + 2,
        size.width,
        (to + 1) * step - 2,
      );
      canvas
        ..drawPath(
          const N77Cuts.end(12).path(block, rtl: rtl),
          Paint()..color = style.signal.withValues(alpha: 0.13),
        )
        ..drawRect(
          Rect.fromLTWH(rtl ? size.width - 4 : 0, block.top, 4, block.height),
          light,
        );
      return;
    }
    final step = size.width / count;
    const half = 22.0;
    var left = (from + 0.5) * step - half, right = (to + 0.5) * step + half;
    if (rtl) (left, right) = (size.width - right, size.width - left);
    canvas.drawPath(
      const N77Cuts(
        bottomLeft: 4,
        bottomRight: 4,
      ).path(Rect.fromLTRB(left, 0, right, 4)),
      light,
    );
  }

  @override
  bool shouldRepaint(_LightPainter oldDelegate) =>
      oldDelegate.style != style ||
      oldDelegate.from != from ||
      oldDelegate.to != to ||
      oldDelegate.count != count ||
      oldDelegate.rtl != rtl;
}

/// The name of the app, cut from one bar.
class N77Wordmark extends StatelessWidget {
  const N77Wordmark({super.key, required this.style, this.size = 21});

  final N77Style style;
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final line in ['Study', 'King'])
          Text(
            line,
            textScaler: TextScaler.noScaling,
            style: N77Type.style(size: size, color: style.text, height: 1.02),
          ),
        SizedBox(height: size * 0.38),
        CustomPaint(
          size: Size(size * 2.2, 5),
          painter: _MarkPainter(style.signal),
        ),
      ],
    ),
  );
}

class _MarkPainter extends CustomPainter {
  const _MarkPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) => canvas.drawPath(
    N77Cuts.end(size.height).path(Offset.zero & size),
    Paint()..color = color,
  );

  @override
  bool shouldRepaint(_MarkPainter oldDelegate) => oldDelegate.color != color;
}
