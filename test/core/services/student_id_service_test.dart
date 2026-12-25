import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/providers/service_providers.dart';
import 'package:studyking/core/services/student_id_service.dart';
import 'package:studyking/core/utils/clock.dart';

void main() {
  group('StudentIdService singleton', () {
    test('provider exposes the shared singleton', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      expect(
        identical(
          container.read(studentIdServiceProvider),
          StudentIdService.shared,
        ),
        isTrue,
      );
    });
  });

  group('StudentIdService with Hive', () {
    late String hivePath;

    setUp(() async {
      hivePath = (await Directory.systemTemp.createTemp('student_id_test_')).path;
      Hive.init(hivePath);
    });

    tearDown(() async {
      await Hive.close();
      if (hivePath.isNotEmpty) {
        await Directory(hivePath).delete(recursive: true);
      }
    });

    test('getStudentId generates a UUID on first call', () async {
      final service = StudentIdService();
      await service.init();
      final id = service.getStudentId().data ?? '';
      expect(id, isA<String>());
      expect(id.length, greaterThan(0));
    });

    test('getStudentId returns cached value on subsequent calls', () async {
      final service = StudentIdService();
      await service.init();
      final first = service.getStudentId().data ?? '';
      final second = service.getStudentId().data ?? '';
      expect(first, second);
    });

    test('closing the box invalidates an existing identity (#588)', () async {
      final service = StudentIdService();
      expect((await service.init()).isSuccess, isTrue);
      await Hive.box(HiveBoxNames.studentId).close();
      expect(service.getStudentId().isFailure, isTrue);
      expect((await service.setStudentId('lost')).isFailure, isTrue);
    });

    test('setStudentId persists the value', () async {
      final service = StudentIdService();
      await service.init();
      await service.setStudentId('custom-id-123');
      expect(service.getStudentId().data ?? '', 'custom-id-123');
    });

    test('setStudentId is reflected in getStudentId', () async {
      final service = StudentIdService();
      await service.init();
      final generated = service.getStudentId().data ?? '';
      await service.setStudentId('overridden-id');
      expect(service.getStudentId().data ?? '', 'overridden-id');
      expect(service.getStudentId().data ?? '', isNot(generated));
    });

    test('value persists across instances via Hive', () async {
      final service1 = StudentIdService();
      await service1.init();
      await service1.setStudentId('persistent-id');

      final service2 = StudentIdService();
      await service2.init();
      expect(service2.getStudentId().data ?? '', 'persistent-id');
    });

    test('reads the persisted identity from a service that did not open the box', () async {
      final first = StudentIdService();
      await first.init();
      await first.setStudentId('persisted-student');
      final second = StudentIdService();
      expect(second.getStudentId().data, 'persisted-student');
      await first.setStudentId('updated-student');
      expect(second.getStudentId().data, 'updated-student');
    });

    test('Hive-stored value is loaded on init', () async {
      final box = await Hive.openBox('student_id');
      await box.put('id', 'hive-stored-id');
      await box.close();

      final service = StudentIdService();
      await service.init();
      expect(service.getStudentId().data ?? '', 'hive-stored-id');
    });

    test('empty Hive value is ignored and new UUID is generated', () async {
      final box = await Hive.openBox('student_id');
      await box.put('id', '');
      await box.close();

      final service = StudentIdService();
      await service.init();
      final id = service.getStudentId().data ?? '';
      expect(id, isNotEmpty);
    });
  });

  group('StudentIdService.getDaysSinceLastActivity', () {
    late String hivePath;

    setUp(() async {
      hivePath = (await Directory.systemTemp.createTemp('student_id_days_')).path;
      Hive.init(hivePath);
    });

    tearDown(() async {
      await Hive.close();
      if (hivePath.isNotEmpty) {
        await Directory(hivePath).delete(recursive: true);
      }
    });

    Future<void> storeLastActivity(DateTime when) async {
      final box = await Hive.openBox(HiveBoxNames.studentId);
      await box.put('lastActivityAt', when.toIso8601String());
      await box.close();
    }

    test('counts calendar days, not elapsed 24h periods, across a '
        'spring-forward-like 23h span', () async {
      // Fri 2026-03-27 23:00 -> Mon 2026-03-30 01:00 spans 49h
      // when a DST spring-forward (a 23h calendar day) falls
      // inside the window: 3 calendar days, but only 2 elapsed
      // days. The count must be the calendar-day one so the
      // absence gates (>= 1 banner, >= 3 deviation, < 7 dialog)
      // do not fire a day late.
      await storeLastActivity(DateTime(2026, 3, 27, 23));

      final service =
          StudentIdService(clock: _FixedClock(DateTime(2026, 3, 30, 1)));
      await service.init();

      expect(service.getDaysSinceLastActivity(), 3);
    });

    test('counts calendar days across a fall-back-like 25h span', () async {
      // Sat 2026-10-24 23:00 -> Mon 2026-10-27 01:00 spans 51h
      // with a fall-back (25h calendar day) inside the window:
      // still 3 calendar days, 2 elapsed days.
      await storeLastActivity(DateTime(2026, 10, 24, 23));

      final service =
          StudentIdService(clock: _FixedClock(DateTime(2026, 10, 27, 1)));
      await service.init();

      expect(service.getDaysSinceLastActivity(), 3);
    });

    test('returns 0 for activity earlier on the same calendar day', () async {
      await storeLastActivity(DateTime(2026, 3, 30, 8));

      final service =
          StudentIdService(clock: _FixedClock(DateTime(2026, 3, 30, 23)));
      await service.init();

      expect(service.getDaysSinceLastActivity(), 0);
    });

    test('returns -1 when no activity was ever recorded', () async {
      final service =
          StudentIdService(clock: _FixedClock(DateTime(2026, 3, 30, 1)));
      await service.init();

      expect(service.getDaysSinceLastActivity(), -1);
    });

    test('updateLastActivity persists the clock time and clears the '
        'absence', () async {
      await storeLastActivity(DateTime(2026, 3, 27, 23));

      final service =
          StudentIdService(clock: _FixedClock(DateTime(2026, 3, 30, 1)));
      await service.init();

      // Before any activity is recorded, the absence is measured
      // against the previous session's timestamp...
      expect(service.getDaysSinceLastActivity(), 3);

      await service.updateLastActivity();

      // ...and recording activity (session completion / resume)
      // moves lastActivityAt to now, clearing the absence instead
      // of freezing the launch-time value for the whole process.
      expect(service.getDaysSinceLastActivity(), 0);
      expect(service.getLastActivityAt(), DateTime(2026, 3, 30, 1));
    });

    test('multi-day uptime: the count follows the clock until activity '
        'is recorded again', () async {
      await storeLastActivity(DateTime(2026, 3, 27, 10));

      final clock = _MutableClock(DateTime(2026, 3, 27, 10));
      final service = StudentIdService(clock: clock);
      await service.init();
      expect(service.getDaysSinceLastActivity(), 0);

      // The app stays open for five days without recording activity:
      // the count must track the clock, not stay frozen at launch.
      clock.current = DateTime(2026, 4, 1, 10);
      expect(service.getDaysSinceLastActivity(), 5);

      // Studying (session completion / resume) in the long-running
      // session updates lastActivityAt and clears the absence...
      await service.updateLastActivity();
      expect(service.getDaysSinceLastActivity(), 0);
      expect(service.getLastActivityAt(), DateTime(2026, 4, 1, 10));

      // ...and the count starts again from the new activity.
      clock.current = DateTime(2026, 4, 3, 10);
      expect(service.getDaysSinceLastActivity(), 2);
    });
  });

  group('StudentIdService.reset (#1481)', () {
    late String hivePath;

    setUp(() async {
      hivePath = (await Directory.systemTemp.createTemp('student_id_reset_')).path;
      Hive.init(hivePath);
    });

    tearDown(() async {
      await Hive.close();
      if (hivePath.isNotEmpty) {
        await Directory(hivePath).delete(recursive: true);
      }
    });

    test('clears the id and last-activity timestamp and mints a new UUID',
        () async {
      final service = StudentIdService(
          clock: _FixedClock(DateTime(2026, 3, 30, 1)));
      await service.init();
      final first = service.getStudentId().data ?? '';
      await service.updateLastActivity();
      expect(service.getLastActivityAt(), isNotNull);

      final result = await service.reset();

      expect(result.isSuccess, isTrue);
      expect(service.getLastActivityAt(), isNull);
      expect(service.getDaysSinceLastActivity(), -1,
          reason: 'captured days are dropped with the timestamp');
      // #588: ids are only minted during awaited init, never synchronously.
      expect(service.getStudentId().isFailure, isTrue);
      expect((await service.init()).isSuccess, isTrue);
      final second = service.getStudentId().data ?? '';
      expect(second, isNotEmpty);
      expect(second, isNot(first), reason: 'a fresh UUID is minted');
    });

    test('persists the reset: a fresh instance mints a new UUID', () async {
      final service = StudentIdService();
      await service.init();
      final first = service.getStudentId().data ?? '';

      await service.reset();

      final fresh = StudentIdService();
      await fresh.init();
      final second = fresh.getStudentId().data ?? '';
      expect(second, isNot(first));
      expect(fresh.getLastActivityAt(), isNull);
    });

    test('works without prior init by opening the box itself', () async {
      final box = await Hive.openBox(HiveBoxNames.studentId);
      await box.put('id', 'persisted-id');
      await box.put('lastActivityAt', DateTime(2026, 1, 1).toIso8601String());
      await box.close();

      final service = StudentIdService();
      final result = await service.reset();

      expect(result.isSuccess, isTrue);
      final reopened = await Hive.openBox(HiveBoxNames.studentId);
      expect(reopened.get('id'), isNull);
      expect(reopened.get('lastActivityAt'), isNull);
    });
  });

  group('StudentIdService without init (no Hive)', () {
    test('unavailable storage cannot issue a volatile id (#588)', () async {
      final service = StudentIdService();
      expect(service.getStudentId().isFailure, isTrue);
      expect((await service.setStudentId('lost')).isFailure, isTrue);
    });

    test('a pending or failed write never publishes the new ID (#588)', () async {
      final box = _DelayedBox();
      final service = StudentIdService.withBox(box);
      final observer = StudentIdService.withBox(box);
      final init = service.init();
      await box.started.future;
      expect(observer.getStudentId().isFailure, isTrue);
      box.write.completeError(StateError('disk full'));
      expect((await init).isFailure, isTrue);
      expect(service.getStudentId().isFailure, isTrue);
      expect((await service.setStudentId('retry')).isFailure, isTrue);
      expect(observer.getStudentId().isFailure, isTrue);
    });
  });

  group('Providers', () {
    test('studentIdServiceProvider keeps returning the shared instance', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final first = container.read(studentIdServiceProvider);
      final second = container.read(studentIdServiceProvider);

      expect(identical(first, second), isTrue);
      expect(identical(first, StudentIdService.shared), isTrue);
    });

    test('studentIdProvider inits the service and resolves its id', () async {
      final service = _FakeStudentIdService('student-42');
      final container = ProviderContainer(
        overrides: [studentIdServiceProvider.overrideWithValue(service)],
      );
      addTearDown(container.dispose);

      expect(await container.read(studentIdProvider.future), 'student-42');
      expect(service.initCalls, 1,
          reason: 'the provider must init the service before reading the id');
    });

    test('studentIdValueProvider is empty until the id future resolves',
        () async {
      final service = _FakeStudentIdService('student-7');
      final container = ProviderContainer(
        overrides: [studentIdServiceProvider.overrideWithValue(service)],
      );
      addTearDown(container.dispose);

      expect(container.read(studentIdValueProvider), '');
      await container.read(studentIdProvider.future);
      expect(container.read(studentIdValueProvider), 'student-7');
    });
  });
}

class _DelayedBox extends Fake implements Box<dynamic> {
  final started = Completer<void>();
  final write = Completer<void>();
  String? value;

  @override
  bool get isOpen => true;

  @override
  dynamic get(dynamic key, {dynamic defaultValue}) => value;

  @override
  Future<void> put(dynamic key, dynamic next) async {
    value = next as String;
    if (!started.isCompleted) started.complete();
    try {
      await write.future;
    } finally {
      value = null;
    }
  }
}

class _FakeStudentIdService extends StudentIdService {
  _FakeStudentIdService(this._id);

  final String _id;
  int initCalls = 0;

  @override
  Future<Result<void>> init() async {
    initCalls++;
    return Result.success(null);
  }

  @override
  Result<String> getStudentId() => Result.success(_id);
}

class _FixedClock implements Clock {
  final DateTime fixed;

  _FixedClock(this.fixed);

  @override
  DateTime now() => fixed;
}

class _MutableClock implements Clock {
  DateTime current;

  _MutableClock(this.current);

  @override
  DateTime now() => current;
}
