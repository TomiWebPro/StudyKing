import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/utils/responsive.dart';

void main() {
  group('ScreenBreakpoint', () {
    test('has one flag per breakpoint', () {
      for (final bp in ScreenBreakpoint.values) {
        expect(
          [bp.isXs, bp.isSm, bp.isMd, bp.isLg],
          [for (final other in ScreenBreakpoint.values) other == bp],
        );
      }
    });

    test('groups xs and sm as mobile, md and lg as tablet', () {
      expect(ScreenBreakpoint.values.map((bp) => bp.isMobile),
          [true, true, false, false]);
      expect(ScreenBreakpoint.values.map((bp) => bp.isTablet),
          [false, false, true, true]);
    });
  });
}
