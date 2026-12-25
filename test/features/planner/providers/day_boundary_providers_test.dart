import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/features/planner/providers/day_boundary_providers.dart';
import 'package:studyking/features/planner/providers/planner_providers.dart'
    show clockProvider;

/// Clock whose value the test can move, standing in for wall time passing.
class _MutableClock implements Clock {
  DateTime current;

  _MutableClock(this.current);

  @override
  DateTime now() => current;
}

void main() {
  test('exposes today as a calendar date from the clock', () {
    final clock = _MutableClock(DateTime(2026, 12, 16, 10, 30));
    final container = ProviderContainer(
      overrides: [clockProvider.overrideWithValue(clock)],
    );
    addTearDown(container.dispose);

    expect(container.read(dayBoundaryProvider), DateTime(2026, 12, 16));
  });

  test('refresh after crossing midnight emits the new day', () {
    final clock = _MutableClock(DateTime(2026, 12, 16, 23, 59));
    final container = ProviderContainer(
      overrides: [clockProvider.overrideWithValue(clock)],
    );
    addTearDown(container.dispose);
    expect(container.read(dayBoundaryProvider), DateTime(2026, 12, 16));

    clock.current = DateTime(2026, 12, 17, 0, 1);
    container.read(dayBoundaryProvider.notifier).refresh();

    expect(container.read(dayBoundaryProvider), DateTime(2026, 12, 17));
  });

  test('the midnight timer rolls the day over without a restart', () {
    fakeAsync((async) {
      final clock = _MutableClock(DateTime(2026, 12, 16, 23, 58));
      final container = ProviderContainer(
        overrides: [clockProvider.overrideWithValue(clock)],
      );
      final sub = container.listen(dayBoundaryProvider, (_, __) {});
      expect(container.read(dayBoundaryProvider), DateTime(2026, 12, 16));

      // Wall time passes: the armed timer fires at local midnight.
      clock.current = DateTime(2026, 12, 17, 0, 0);
      async.elapse(const Duration(minutes: 3));

      expect(container.read(dayBoundaryProvider), DateTime(2026, 12, 17));
      sub.close();
      container.dispose();
    });
  });
}
