import 'dart:ui' show Offset, PlatformDispatcher, Rect;

import 'package:flutter/foundation.dart' show debugPrint;

/// Default anchor for the share sheet popover.
///
/// share_plus' iPad/Mac implementation requires a non-null
/// `sharePositionOrigin` or it throws and the share never opens
/// (see #2205). Callers that know which button was tapped should pass
/// its global rect instead; this fallback centers a small non-zero rect
/// in the visible screen so sharing still works from services that have
/// no `BuildContext`.
Rect defaultSharePositionOrigin() {
  final view = PlatformDispatcher.instance.implicitView;
  if (view == null) {
    debugPrint(
      'No FlutterView available for share origin; using a 1x1 rect at (0,0)',
    );
    return const Rect.fromLTWH(0, 0, 1, 1);
  }
  final size = view.physicalSize / view.devicePixelRatio;
  final width = size.width.isFinite && size.width > 0 ? size.width : 1.0;
  final height = size.height.isFinite && size.height > 0 ? size.height : 1.0;
  return Rect.fromCenter(
    center: Offset(width / 2, height / 2),
    width: 1,
    height: 1,
  );
}
