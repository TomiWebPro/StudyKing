import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:studyking/core/theme/n77_style.dart';
import 'package:studyking/core/widgets/r99/r99_page_turn.dart';

/// Finds out how far down the page goes that lies on the sheet of the 2077
/// room, so that the sheet can end below it and leave the room to be seen.
///
/// It only ever says something about the page that [active] says is the one in
/// front, and nothing at all about a page whose content it cannot tell the end
/// of. It stays in the tree while there is no [foot] to tell it to.
class N77Extent extends SingleChildRenderObjectWidget {
  const N77Extent({
    super.key,
    required this.foot,
    required this.active,
    super.child,
  });

  /// Is told where the sheet can end, or null if it has to go on to the end of
  /// the window.
  final ValueNotifier<double?>? foot;
  final ValueGetter<bool> active;

  /// Whether the page of [context] is on such a sheet: one beside the room.
  static bool of(BuildContext context) =>
      N77Style.maybeOf(context) != null &&
      (R99Plan.maybeOf(context)?.aside ?? 0) > 0;

  /// How much of the sheet is left below the last thing on it.
  static const double margin = 48;

  /// A sheet is only worth ending above this share of the window, and it is
  /// never shorter than the other one.
  static const double most = 0.74, least = 0.42;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderExtent(foot, active);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderExtent)
        ..foot = foot
        ..active = active;
}

class _RenderExtent extends RenderProxyBox {
  _RenderExtent(this.foot, this.active);

  ValueNotifier<double?>? foot;
  ValueGetter<bool> active;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _watch();
  }

  /// A page can get longer without anybody being told, so it is measured after
  /// every frame there is. That takes less than drawing one of its letters.
  void _watch() => SchedulerBinding.instance.addPostFrameCallback((_) {
    if (!attached) return;
    final foot = this.foot;
    if (foot != null && hasSize && active()) foot.value = _end();
    _watch();
  }, debugLabel: 'N77Extent');

  double? _end() {
    var low = 0.0;
    var listed = false;

    void note(RenderBox box, double height) => low = math.max(
      low,
      MatrixUtils.transformPoint(
        box.getTransformTo(this),
        Offset(0, height),
      ).dy,
    );

    void look(RenderObject object) {
      if (object is RenderBox) {
        if (!object.hasSize) return;
        if (_length(object) case final length?) {
          listed = true;
          note(object, math.min(length, object.size.height));
          return;
        }
        if (_seen(object)) note(object, object.size.height);
      }
      switch (object) {
        // These hide their children from a reader of the screen only.
        case RenderSemanticsAnnotations() ||
            RenderExcludeSemantics() ||
            RenderIgnorePointer() ||
            RenderAbsorbPointer():
          object.visitChildren(look);
        default:
          object.visitChildrenForSemantics(look);
      }
    }

    visitChildren(look);
    // What stands in the middle of a page, as a sign that it is on its way,
    // stands in the middle of a whole sheet.
    if (!listed) return null;
    final end = low + N77Extent.margin;
    return end > size.height * N77Extent.most
        ? null
        : math.max(end, size.height * N77Extent.least).roundToDouble();
  }

  /// How long the content is of something that can be scrolled up and down.
  static double? _length(RenderBox box) {
    switch (box) {
      case RenderViewport(axis: Axis.vertical):
        var all = 0.0;
        for (
          var sliver = box.firstChild;
          sliver != null;
          sliver = box.childAfter(sliver)
        ) {
          all += sliver.geometry?.scrollExtent ?? 0;
        }
        return all;
      case RenderShrinkWrappingViewport(axis: Axis.vertical):
        return box.size.height;
      case RenderObjectWithChildMixin<RenderBox>(:final child?)
          when box is RenderAbstractViewport:
        return child.size.height;
      default:
        return null;
    }
  }

  /// Whether there is something to see of [box] itself. What is as large as the
  /// page is its ground.
  bool _seen(RenderBox box) =>
      box.size.height < size.height * N77Extent.most &&
      switch (box) {
        RenderParagraph() ||
        RenderEditable() ||
        RenderImage() ||
        RenderDecoratedBox() => true,
        RenderPhysicalShape(:final color) => color.a > 0,
        RenderPhysicalModel(:final color) => color.a > 0,
        _ => false,
      };
}
