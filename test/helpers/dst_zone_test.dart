import 'package:flutter_test/flutter_test.dart';

import 'dst_zone.dart';

void main() {
  test('a zone with the change lets the test run', () {
    expect(skipOutsideDstZone(true), isFalse);
  });

  test('a missing change fails where CI requires the zone', () {
    expect(
      () => skipOutsideDstZone(false,
          environment: const {'REQUIRE_DST_ZONE': 'true'}),
      throwsA(isA<TestFailure>()),
    );
  });
}
