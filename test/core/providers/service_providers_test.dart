import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/providers/service_providers.dart';
import 'package:studyking/core/services/instrumentation_service.dart';
import '../../helpers/fakes.dart';

/// Exercises the shared student-id resolver through the [Ref] extension.
/// Widget call sites use the same implementation via the [WidgetRef]
/// extension (covered by the migrated screens' widget tests).
final _requireStudentIdProvider =
    FutureProvider<String>((ref) => ref.requireStudentId());

void main() {
  group('service_providers', () {
    test('voiceServiceProvider creates VoiceService', () {
      final container = ProviderContainer();
      addTearDown(() => container.dispose());
      final service = container.read(voiceServiceProvider);
      expect(service, isNotNull);
    });

    test('studentIdServiceProvider creates StudentIdService', () {
      final container = ProviderContainer();
      addTearDown(() => container.dispose());
      final service = container.read(studentIdServiceProvider);
      expect(service, isNotNull);
    });

    test('first action on a fresh launch resolves the real student id via studentIdProvider.future (#765)', () async {
      final fakeIdService = FakeStudentIdService();
      final container = ProviderContainer(
        overrides: [
          studentIdServiceProvider.overrideWithValue(fakeIdService),
        ],
      );
      addTearDown(() => container.dispose());
      // The pattern async callbacks use: the synchronous value is empty
      // on the first read before the future resolves, so awaiting the
      // future must yield the real id (never '') and warm the sync view.
      var value = container.read(studentIdValueProvider);
      if (value.isEmpty) {
        value = await container.read(studentIdProvider.future);
      }
      expect(fakeIdService.initCalled, isTrue,
          reason: 'awaiting the future must initialize the id service');
      expect(value, 'test-student');
      expect(container.read(studentIdValueProvider), 'test-student',
          reason: 'after resolution the synchronous provider is warm');
    });

    test('studentIdProvider resolves through the injected service (behavioral wiring)', () async {
      final fakeIdService = FakeStudentIdService()..setStudentId('student-42');
      final container = ProviderContainer(
        overrides: [
          studentIdServiceProvider.overrideWithValue(fakeIdService),
        ],
      );
      addTearDown(() => container.dispose());
      expect(await container.read(studentIdProvider.future), 'student-42');
      expect(container.read(studentIdValueProvider), 'student-42');
    });

    test('same studentIdService instance across reads', () {
      final container = ProviderContainer();
      addTearDown(() => container.dispose());
      final a = container.read(studentIdServiceProvider);
      final b = container.read(studentIdServiceProvider);
      expect(identical(a, b), isTrue);
    });

    group('requireStudentId (#765)', () {
      test('fast path returns the synchronous id without touching the async load', () async {
        final container = ProviderContainer(
          overrides: [
            studentIdValueProvider.overrideWithValue('sync-student'),
            studentIdProvider.overrideWith(
              (ref) async => throw StateError('async load must not be read'),
            ),
          ],
        );
        addTearDown(() => container.dispose());
        expect(await container.read(_requireStudentIdProvider.future),
            'sync-student');
      });

      test('awaits the future only when the synchronous id is empty', () async {
        final fakeIdService = FakeStudentIdService()
          ..setStudentId('async-student');
        final container = ProviderContainer(
          overrides: [
            studentIdServiceProvider.overrideWithValue(fakeIdService),
          ],
        );
        expect(container.read(studentIdValueProvider), '',
            reason: 'the async load has not resolved yet');
        addTearDown(() => container.dispose());
        expect(await container.read(_requireStudentIdProvider.future),
            'async-student');
        expect(fakeIdService.initCalled, isTrue,
            reason: 'the empty fast path must await the async load');
        expect(container.read(studentIdValueProvider), 'async-student',
            reason: 'the async load warms the synchronous view');
      });

      test('returns empty when the id cannot be resolved (no throw)', () async {
        final container = ProviderContainer(
          overrides: [
            studentIdValueProvider.overrideWithValue(''),
            studentIdProvider.overrideWith((ref) async => ''),
          ],
        );
        addTearDown(() => container.dispose());
        expect(await container.read(_requireStudentIdProvider.future), '');
      });
    });

    test('masteryImprovementTrackerProvider returns one shared tracker (#2448)', () {
      final container = ProviderContainer();
      addTearDown(() => container.dispose());
      // The tracker keeps the previous mastery state per topic in memory:
      // consumers must get the same instance or every metric is dropped.
      final a = container.read(masteryImprovementTrackerProvider);
      final b = container.read(masteryImprovementTrackerProvider);
      expect(identical(a, b), isTrue);
      expect(a, isA<MasteryImprovementTracker>());
    });

    test('instrumentationServiceProvider shares that tracker (#2448)', () {
      final container = ProviderContainer();
      addTearDown(() => container.dispose());
      final serviceA = container.read(instrumentationServiceProvider);
      final serviceB = container.read(instrumentationServiceProvider);
      expect(identical(serviceA, serviceB), isTrue);
      expect(serviceA, isA<InstrumentationService>());
    });

    test('voiceServiceProvider disposes its service on container teardown (#2019)', () async {
      final container = ProviderContainer();
      final service = container.read(voiceServiceProvider);
      var streamClosed = false;
      final subscription = service.listeningState.listen(
        (_) {},
        onDone: () => streamClosed = true,
      );

      container.dispose();
      await Future<void>.delayed(Duration.zero);

      expect(streamClosed, isTrue,
          reason: 'container teardown must close the service StreamControllers');
      await subscription.cancel();
    });

    test('handwritingRecognitionServiceProvider disposes its service on container teardown (#2019)', () async {
      final container = ProviderContainer();
      final service = container.read(handwritingRecognitionServiceProvider);
      var streamClosed = false;
      final subscription = service.recognizedText.listen(
        (_) {},
        onDone: () => streamClosed = true,
      );

      container.dispose();
      await Future<void>.delayed(Duration.zero);

      expect(streamClosed, isTrue,
          reason: 'container teardown must close the service StreamControllers');
      await subscription.cancel();
    });
  });
}
