import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:studyking/core/utils/sun.dart';

/// What the room of the 1999 interface has to know of the world around it.
class R99Surroundings extends InheritedWidget {
  const R99Surroundings({
    super.key,
    this.place,
    required this.hidden,
    required super.child,
  });

  /// Roughly where the reader is, for the sun outside of the window. Null if
  /// nobody knows; then the window has the light of its plate.
  final GeoPlace? place;

  /// True while the way into the interface is shown over the room. It ends in
  /// the picture that an eye in the middle sees, so nobody may look about yet.
  final ValueListenable<bool> hidden;

  static R99Surroundings? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<R99Surroundings>();

  @override
  bool updateShouldNotify(R99Surroundings oldWidget) =>
      oldWidget.place != place || oldWidget.hidden != hidden;
}
