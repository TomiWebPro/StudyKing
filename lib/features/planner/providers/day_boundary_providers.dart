import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/core/utils/time_utils.dart';

import 'planner_providers.dart' show clockProvider;

/// The current calendar day, re-emitted when the day rolls over.
///
/// This is the single day-boundary source for planner providers: it arms one
/// timer for the next local midnight (calendar arithmetic, so 23h/25h DST
/// days are handled) and exposes [DayBoundaryNotifier.refresh] for callers
/// that come back from the background, where timers do not run. Providers
/// that freeze "today" must watch this instead of sampling [clockProvider]
/// once, so a process surviving midnight does not keep computing against
/// yesterday (#1945).
class DayBoundaryNotifier extends Notifier<DateTime> {
  Timer? _midnightTimer;

  @override
  DateTime build() {
    final clock = ref.watch(clockProvider);
    ref.onDispose(() {
      _midnightTimer?.cancel();
      _midnightTimer = null;
    });
    _armMidnightTimer(clock);
    return clock.now().dateOnly;
  }

  /// Re-reads the clock and re-arms the midnight timer, e.g. when the app
  /// resumes from the background (suspended timers only fire late).
  void refresh() {
    final clock = ref.read(clockProvider);
    final today = clock.now().dateOnly;
    if (today != state) state = today;
    _armMidnightTimer(clock);
  }

  void _armMidnightTimer(Clock clock) {
    _midnightTimer?.cancel();
    final now = clock.now();
    final nextMidnight = DateTime(now.year, now.month, now.day + 1);
    // Calendar arithmetic: `nextMidnight - now` is 23h/25h on DST days,
    // exactly the span until the next local midnight.
    _midnightTimer = Timer(nextMidnight.difference(now), () {
      final today = clock.now().dateOnly;
      if (today != state) state = today;
      _armMidnightTimer(clock);
    });
  }
}

final dayBoundaryProvider =
    NotifierProvider<DayBoundaryNotifier, DateTime>(DayBoundaryNotifier.new);
