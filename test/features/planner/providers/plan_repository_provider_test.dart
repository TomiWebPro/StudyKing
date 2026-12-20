import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/planner/data/repositories/plan_repository.dart';
import 'package:studyking/features/planner/providers/plan_repository_provider.dart';

class _FakePlanRepository extends PlanRepository {}

void main() {
  group('planRepositoryProvider', () {
    test('returns one shared PlanRepository per container', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final first = container.read(planRepositoryProvider);
      final second = container.read(planRepositoryProvider);

      expect(first, isA<PlanRepository>());
      // Singleton behavior: every reader in a container gets the same
      // instance instead of a fresh Hive-backed repository per read.
      expect(identical(first, second), isTrue);
    });

    test('override injects the in-memory fake used by widget tests', () {
      final fake = _FakePlanRepository();
      final container = ProviderContainer(
        overrides: [planRepositoryProvider.overrideWithValue(fake)],
      );
      addTearDown(container.dispose);

      expect(identical(container.read(planRepositoryProvider), fake), isTrue);
    });
  });
}
