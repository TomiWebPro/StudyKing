import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/hive_box_names.dart';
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
      final fakeIdService = FakeStudentIdService();
      await fakeIdService.setStudentId('student-42');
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
        final fakeIdService = FakeStudentIdService();

        await fakeIdService.setStudentId('async-student');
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

  group('studentIdValueProvider cold-start first read (#410)', () {
    late String hivePath;

    setUp(() async {
      hivePath = (await Directory.systemTemp.createTemp('service_providers_test_')).path;
      Hive.init(hivePath);
    });

    tearDown(() async {
      await Hive.close();
      if (hivePath.isNotEmpty) {
        await Directory(hivePath).delete(recursive: true);
      }
    });

    test('first synchronous read returns the persisted id when the box is already open', () async {
      final box = await Hive.openBox(HiveBoxNames.studentId);
      await box.put('id', 'persisted-student');

      final container = ProviderContainer();
      addTearDown(container.dispose);

      // No await: exactly the cold-start race from #410. Startup has opened
      // the box, so the first synchronous read must not yield ''.
      expect(container.read(studentIdValueProvider), 'persisted-student');
      expect(await container.read(studentIdProvider.future), 'persisted-student',
          reason: 'the async path must agree with the synchronous fallback');
    });

    test('fallback reads through the injected student id service (behavioral wiring)', () async {
      await Hive.openBox(HiveBoxNames.studentId);
      final fakeIdService = FakeStudentIdService();
      await fakeIdService.setStudentId('injected-student');
      final container = ProviderContainer(
        overrides: [
          studentIdServiceProvider.overrideWithValue(fakeIdService),
        ],
      );
      addTearDown(container.dispose);

      expect(container.read(studentIdValueProvider), 'injected-student',
          reason: 'the fallback must use the injected service, not the singleton');
      await container.read(studentIdProvider.future);
    });

    test('first read stays empty when the box is not open (async contract unchanged)', () async {
      final fakeIdService = FakeStudentIdService();
      final container = ProviderContainer(
        overrides: [
          studentIdServiceProvider.overrideWithValue(fakeIdService),
        ],
      );
      addTearDown(container.dispose);

      expect(container.read(studentIdValueProvider), '');
      expect(await container.read(studentIdProvider.future), 'test-student');
      expect(container.read(studentIdValueProvider), 'test-student',
          reason: 'after resolution the synchronous provider is warm');
    });
  });

  group('student identity failure (#2208)', () {
    test('studentIdProvider surfaces an identity failure instead of an empty id (#2208)', () async {
      final fakeIdService = FakeStudentIdService()..setShouldFail(true);
      final container = ProviderContainer(
        overrides: [
          studentIdServiceProvider.overrideWithValue(fakeIdService),
        ],
      );
      addTearDown(() => container.dispose());

      await expectLater(
        container.read(studentIdProvider.future),
        throwsA(isA<StateError>()),
      );
      expect(
        () => container.read(studentIdValueProvider),
        throwsA(isA<StateError>()),
        reason: 'a failed identity load must not masquerade as an empty id',
      );
    });
  });
}
