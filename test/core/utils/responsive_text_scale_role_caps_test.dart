import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/utils/responsive.dart';

void main() {
  group('TextScaleRole policy', () {
    test('caps are the documented role maxima', () {
      expect(TextScaleRole.icon.maxScaleFactor, 1.5);
      expect(TextScaleRole.label.maxScaleFactor, 1.35);
      expect(TextScaleRole.body.maxScaleFactor, 2.0);
    });
  });
}
