import 'package:flutter/widgets.dart';
import 'package:studyking/core/theme/n77_style.dart';
import 'package:studyking/core/theme/r99_style.dart';

/// Whether the interface has a room behind its pages, as the two experimental
/// ones do. The first tab lies open on that room, and the others are read on a
/// sheet beside the thing that stands in it.
bool hasRoomBehind(BuildContext context) =>
    R99Style.maybeOf(context) != null || N77Style.maybeOf(context) != null;
