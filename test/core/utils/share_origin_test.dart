import 'dart:ui' show PlatformDispatcher, Rect;

import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/utils/share_origin.dart';

void main() {
  test('returns a non-zero rect inside the screen bounds', () {
    final origin = defaultSharePositionOrigin();

    expect(origin.width, greaterThan(0));
    expect(origin.height, greaterThan(0));

    final view = PlatformDispatcher.instance.implicitView;
    if (view != null) {
      final size = view.physicalSize / view.devicePixelRatio;
      final screen = Rect.fromLTWH(0, 0, size.width, size.height);
      expect(screen.contains(origin.center), isTrue);
    }
  });
}
