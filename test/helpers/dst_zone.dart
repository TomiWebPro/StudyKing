import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Daylight-saving regressions only show in a zone that changes its clocks on
/// the tested date. These getters say whether the machine is in such a zone.
///
/// America/New_York and the like: 2026-03-08 has 23 hours.
bool get observesUsSpringForward =>
    _dayLength(2026, 3, 8) == const Duration(hours: 23);

/// Europe/Berlin and the like: 2026-03-29 has 23 hours.
bool get observesBerlinSpringForward =>
    _dayLength(2026, 3, 29) == const Duration(hours: 23);

/// Europe/Berlin and the like: 2026-10-25 has 25 hours.
bool get observesBerlinFallBack =>
    _dayLength(2026, 10, 25) == const Duration(hours: 25);

Duration _dayLength(int year, int month, int day) =>
    DateTime(year, month, day + 1).difference(DateTime(year, month, day));

/// True when the calling test must return because the zone cannot show the bug.
/// The test is then reported as skipped, never as passed. CI runs these files
/// again with TZ and REQUIRE_DST_ZONE set, where a skip is a failure (#2661).
bool skipOutsideDstZone(bool observed, {Map<String, String>? environment}) {
  if (observed) return false;
  final required =
      (environment ?? Platform.environment)['REQUIRE_DST_ZONE'] == 'true';
  if (required) fail('TZ does not observe the daylight-saving change');
  markTestSkipped('Needs a time zone with this daylight-saving change');
  return true;
}
