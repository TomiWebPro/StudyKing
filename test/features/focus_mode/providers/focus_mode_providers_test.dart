import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/providers/app_providers.dart' show notificationServiceProvider;
import 'package:studyking/core/providers/shared_providers.dart' show l10nProvider;
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/core/services/notification_service.dart';
import 'package:studyking/features/focus_mode/data/repositories/focus_session_repository.dart';
import 'package:studyking/features/focus_mode/providers/focus_mode_providers.dart';
import 'package:studyking/features/focus_mode/services/focus_practice_service.dart';
import 'package:studyking/features/sessions/services/study_timer_service.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/features/sessions/providers/session_providers.dart';

class FakeSessionRepository extends SessionRepository {
  final List<Session> sessions;
  bool throwOnGetAll = false;
  bool throwOnGetByDate = false;
  bool throwOnSave = false;

  FakeSessionRepository({List<Session>? seed}) : sessions = List.from(seed ?? []);

  @override
  Future<Result<List<Session>>> getAll() async {
    if (throwOnGetAll) return Result.failure('getAll failed');
    final sorted = List<Session>.from(sessions)
      ..sort((a, b) => b.startTime.compareTo(a.startTime));
    return Result.success(sorted);
  }

  @override
  Future<Result<List<Session>>> getByDate(String studentId, DateTime date) async {
    if (throwOnGetByDate) return Result.failure('getByDate failed');
    final start = DateTime(date.year, date.month, date.day);
    final end = start.add(const Duration(days: 1));
    final filtered = sessions.where((s) =>
        s.startTime.isAfter(start.subtract(const Duration(seconds: 1))) &&
        s.startTime.isBefore(end)).toList();
    return Result.success(filtered);
  }

  @override
  Future<Result<List<Session>>> getByStudent(String studentId) async {
    return Result.success(sessions.where((s) => s.studentId == studentId).toList());
  }

  @override
  Future<Result<int>> getTodayDurationMs(String studentId) async {
    // Canned-data fake: the provider-wiring tests below don't run a Hive
    // student_id box, so the real student filter is exercised by
    // session_repository_test.dart instead (#2876).
    if (throwOnGetAll) return Result.failure('getAll failed');
    final todayResult = await getByDate(studentId, DateTime.now());
    if (todayResult.isFailure) return Result.failure(todayResult.error);
    return Result.success(
      todayResult.data!.fold<int>(0, (sum, s) => sum + s.actualDurationMs),
    );
  }

  @override
  Future<Result<Session?>> get(String id) async {
    return Result.success(sessions.where((s) => s.id == id).firstOrNull);
  }

  @override
  Future<Result<void>> save(String key, Session session) async {
    if (throwOnSave) return Result.failure('save failed');
    sessions.removeWhere((s) => s.id == session.id);
    sessions.add(session);
    return Result.success(null);
  }

  @override
  Future<Result<void>> delete(String id) async {
    sessions.removeWhere((s) => s.id == id);
    return Result.success(null);
  }
}

class _DisposableTimer extends StudyTimerService {
  _DisposableTimer() : super(repository: FakeSessionRepository());
  bool disposed = false;

  @override
  Future<Result<void>> dispose() {
    disposed = true;
    return super.dispose();
  }
}

class _FakeFocusSessionRepository extends FocusSessionRepository {
  final bool failInit;
  bool initCalled = false;

  _FakeFocusSessionRepository({this.failInit = false});

  @override
  Future<Result<void>> init() async {
    initCalled = true;
    return failInit
        ? Result.failure('disk full')
        : Result.success(null);
  }
}

class _FailingSessionRepository extends SessionRepository {
  @override
  Future<Result<List<Session>>> getAll() async {
    return Result.failure('Database error');
  }

  @override
  Future<Result<List<Session>>> getByDate(String studentId, DateTime date) async {
    return Result.failure('Database error');
  }

  @override
  Future<Result<List<Session>>> getByStudent(String studentId) async {
    return Result.failure('Database error');
  }

  @override
  Future<Result<void>> save(String key, Session session) async {
    return Result.failure('Database error');
  }

  @override
  Future<Result<void>> delete(String id) async {
    return Result.failure('Database error');
  }

  @override
  Future<Result<Session?>> get(String id) async {
    return Result.failure('Database error');
  }
}

/// Fails the first [init] (box unavailable) and succeeds afterwards, so a
/// retry after the box becomes available can be exercised.
class _FlakyInitFocusSessionRepository extends FocusSessionRepository {
  int initCalls = 0;

  @override
  Future<Result<void>> init() async {
    initCalls++;
    return initCalls == 1
        ? Result.failure('box open failed')
        : Result.success(null);
  }
}

void main() {
  group('focusCountdownProvider', () {
    test('counts down while a session runs and forgets it afterwards', () {
      fakeAsync((async) {
        final container = ProviderContainer(
          overrides: [
            sessionRepositoryProvider.overrideWithValue(
              FakeSessionRepository(),
            ),
          ],
        );
        final left = container.read(focusCountdownProvider);
        final service = container.read(studyTimerServiceProvider);
        expect(left.value, isNull);

        unawaited(service.startSession(plannedDurationMinutes: 10));
        async.elapse(const Duration(milliseconds: 1100));
        expect(left.value, isNotNull);
        expect(
          left.value!.inSeconds,
          10 * 60 - service.elapsedSeconds,
        );

        expect(left.share, inInclusiveRange(0.99, 1));

        service.pauseSession();
        expect(left.resting, isTrue, reason: 'nobody waits for a tick');
        async.elapse(const Duration(seconds: 5));
        expect(left.value, isNotNull, reason: 'a pause is not the end');
        service.resumeSession();
        expect(left.resting, isFalse);

        unawaited(service.cancelSession());
        async.flushMicrotasks();
        expect(left.value, isNull);

        container.dispose();
        async.elapse(const Duration(seconds: 3));
        expect(async.pendingTimers, isEmpty);
      });
    });
  });

  group('FocusModeProviders', () {
    test('a change of language does not replace the running timer', () {
      final container = ProviderContainer(
        overrides: [
          sessionRepositoryProvider.overrideWithValue(FakeSessionRepository()),
        ],
      );
      addTearDown(container.dispose);

      final service = container.read(studyTimerServiceProvider);
      final notifications = container.read(notificationServiceProvider);
      container.read(l10nProvider.notifier).state = lookupAppLocalizations(
        const Locale('es'),
      );
      expect(container.read(studyTimerServiceProvider), same(service));
      expect(
        container.read(notificationServiceProvider),
        same(notifications),
      );
    });

    test('sessionRepositoryProvider creates SessionRepository and is singleton', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final repo1 = container.read(sessionRepositoryProvider);
      final repo2 = container.read(sessionRepositoryProvider);
      expect(repo1, isA<SessionRepository>());
      expect(repo1, same(repo2));
    });

    test('studyTimerServiceProvider is wired to sessionRepositoryProvider', () {
      final overrideRepo = SessionRepository();
      final container = ProviderContainer(
        overrides: [
          sessionRepositoryProvider.overrideWithValue(overrideRepo),
        ],
      );
      addTearDown(container.dispose);

      final service = container.read(studyTimerServiceProvider);
      expect(service.repository, same(overrideRepo));
    });

    test('studyTimerServiceProvider returns a StudyTimerService and is singleton', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final svc1 = container.read(studyTimerServiceProvider);
      final svc2 = container.read(studyTimerServiceProvider);
      expect(svc1, isA<StudyTimerService>());
      expect(svc1, same(svc2));
    });

    test('sessionRepositoryProvider can be overridden', () {
      final fakeRepo = SessionRepository();
      final container = ProviderContainer(
        overrides: [
          sessionRepositoryProvider.overrideWithValue(fakeRepo),
        ],
      );
      addTearDown(container.dispose);

      expect(container.read(sessionRepositoryProvider), same(fakeRepo));
    });

    test('all providers resolve without throwing', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      expect(
        () {
          container.read(sessionRepositoryProvider);
          container.read(studyTimerServiceProvider);
        },
        returnsNormally,
      );
    });

    test('studyTimerServiceProvider is a singleton across reads', () {
      final overrideNotification = NotificationService();
      final container = ProviderContainer(
        overrides: [
          notificationServiceProvider.overrideWithValue(overrideNotification),
        ],
      );
      addTearDown(container.dispose);

      final service = container.read(studyTimerServiceProvider);
      // A Provider must not rebuild the timer service per read: sessions in
      // flight would be lost if a second instance were created.
      expect(identical(service, container.read(studyTimerServiceProvider)), isTrue);
    });

    test('studyTimerServiceProvider resolves with null notification service', () {
      final container = ProviderContainer(
        overrides: [
          sessionRepositoryProvider.overrideWithValue(FakeSessionRepository()),
          notificationServiceProvider.overrideWithValue(NotificationService()),
        ],
      );
      addTearDown(container.dispose);

      expect(
        () => container.read(studyTimerServiceProvider),
        returnsNormally,
      );
    });

    test('handles error from session repository gracefully', () async {
      final now = DateTime.now();
      final failingRepo = _FailingSessionRepository();
      final container = ProviderContainer(
        overrides: [
          sessionRepositoryProvider.overrideWithValue(failingRepo),
        ],
      );
      addTearDown(container.dispose);

      final service = container.read(studyTimerServiceProvider);
      final sessions = await service.repository.getByDate('student-1', now);
      expect(sessions.isFailure, true);
    });

    test('fake repository data flows through provider', () async {
      final now = DateTime.now();
      final session = Session(
        id: 'test-session-1',
        studentId: 'stu1',
        type: SessionType.focus,
        startTime: now,
        actualDurationMs: 60000,
        completed: true,
        plannedDurationMinutes: 60,
      );
      final fakeRepo = FakeSessionRepository(seed: [session]);
      final container = ProviderContainer(
        overrides: [
          sessionRepositoryProvider.overrideWithValue(fakeRepo),
        ],
      );
      addTearDown(container.dispose);

      final service = container.read(studyTimerServiceProvider);
      final todayMs = await service.getTodayDurationMs();
      expect(todayMs.data!, 60000);
    });

    test('propagates getAll failure through getTodayDurationMs', () async {
      // SessionRepository.getTodayDurationMs now computes the
      // interval-clipped today total from getAll() (so running and
      // cross-midnight sessions count), so its failure surface is getAll.
      final fakeRepo = FakeSessionRepository();
      fakeRepo.throwOnGetAll = true;
      final container = ProviderContainer(
        overrides: [
          sessionRepositoryProvider.overrideWithValue(fakeRepo),
        ],
      );
      addTearDown(container.dispose);

      final service = container.read(studyTimerServiceProvider);
      final todayMs = await service.getTodayDurationMs();
      expect(todayMs.isFailure, isTrue);
    });

    test('propagates getByDate failure through getTodayStats', () async {
      final fakeRepo = FakeSessionRepository();
      fakeRepo.throwOnGetByDate = true;
      final container = ProviderContainer(
        overrides: [
          sessionRepositoryProvider.overrideWithValue(fakeRepo),
        ],
      );
      addTearDown(container.dispose);

      final service = container.read(studyTimerServiceProvider);
      final stats = await service.getTodayStats(type: null);
      // Failure must be distinguishable from a legitimately empty success.
      expect(stats.isFailure, isTrue);
      expect(stats.error, contains('getByDate failed'));
    });

    test('propagates getByDate failure through getTodaySessionCount', () async {
      final fakeRepo = FakeSessionRepository();
      fakeRepo.throwOnGetByDate = true;
      final container = ProviderContainer(
        overrides: [
          sessionRepositoryProvider.overrideWithValue(fakeRepo),
        ],
      );
      addTearDown(container.dispose);

      final service = container.read(studyTimerServiceProvider);
      final count = await service.getTodaySessionCount();
      expect(count.isFailure, isTrue);
    });

    test('propagates getByDate failure through getTodayCompletedSessionCount', () async {
      final fakeRepo = FakeSessionRepository();
      fakeRepo.throwOnGetByDate = true;
      final container = ProviderContainer(
        overrides: [
          sessionRepositoryProvider.overrideWithValue(fakeRepo),
        ],
      );
      addTearDown(container.dispose);

      final service = container.read(studyTimerServiceProvider);
      final count = await service.getTodayCompletedSessionCount();
      expect(count.isFailure, isTrue);
    });

    test('returns today stats through provider with fake repo', () async {
      final now = DateTime.now();
      final session = Session(
        id: 'stats-test',
        studentId: 'stu1',
        type: SessionType.focus,
        startTime: now,
        actualDurationMs: 1800000,
        completed: true,
        plannedDurationMinutes: 30,
      );
      final fakeRepo = FakeSessionRepository(seed: [session]);
      final container = ProviderContainer(
        overrides: [
          sessionRepositoryProvider.overrideWithValue(fakeRepo),
        ],
      );
      addTearDown(container.dispose);

      final service = container.read(studyTimerServiceProvider);
      final stats = await service.getTodayStats(type: null);
      expect(stats.data!['totalMs'], 1800000);
      expect(stats.data!['completedSessions'], 1);
      expect(stats.data!['totalSessions'], 1);
    });

    test('save propagates failure error through provider', () async {
      final fakeRepo = FakeSessionRepository();
      fakeRepo.throwOnSave = true;
      final container = ProviderContainer(
        overrides: [
          sessionRepositoryProvider.overrideWithValue(fakeRepo),
        ],
      );
      addTearDown(container.dispose);

      final service = container.read(studyTimerServiceProvider);
      final result = await service.startSession(plannedDurationMinutes: 25);
      expect(result.isFailure, isTrue);
      expect(result.error, 'save failed');
      expect(fakeRepo.sessions, isEmpty);
    });

    test('dependency wiring: fake repo injected through override is used by service methods', () async {
      final fakeRepo = FakeSessionRepository();
      final container = ProviderContainer(
        overrides: [
          sessionRepositoryProvider.overrideWithValue(fakeRepo),
        ],
      );
      addTearDown(container.dispose);

      final service = container.read(studyTimerServiceProvider);
      final session = Session(
        id: 'wired-test',
        studentId: service.studentId,
        type: SessionType.focus,
        startTime: DateTime.now(),
        actualDurationMs: 1200000,
        completed: true,
      );
      fakeRepo.sessions.add(session);
      final sessions = await service.getRecentSessions(limit: 10);
      expect(sessions.data!.length, 1);
      expect(sessions.data![0].id, 'wired-test');
      expect(sessions.data![0].studentId, service.studentId);
    });

    test('focusPracticeServiceProvider creates FocusPracticeService and is singleton', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final svc1 = container.read(focusPracticeServiceProvider);
      final svc2 = container.read(focusPracticeServiceProvider);
      expect(svc1, isA<FocusPracticeService>());
      expect(svc1, same(svc2));
    });

    test('focusPracticeServiceProvider resolves without throwing', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      expect(
        () => container.read(focusPracticeServiceProvider),
        returnsNormally,
      );
    });

    test(
        'focusSessionRepositoryProvider surfaces init failure as an error instead of a usable repository',
        () async {
      final fakeRepo = _FakeFocusSessionRepository(failInit: true);
      final container = ProviderContainer(
        overrides: [
          focusSessionRepositoryFactoryProvider
              .overrideWithValue(() => fakeRepo),
        ],
      );
      addTearDown(container.dispose);

      await expectLater(
        container.read(focusSessionRepositoryProvider.future),
        throwsA(
          isA<FocusSessionRepositoryInitException>().having(
            (e) => e.error,
            'error',
            contains('disk full'),
          ),
        ),
      );
      expect(fakeRepo.initCalled, isTrue);
      expect(
        container.read(focusSessionRepositoryProvider),
        isA<AsyncError<FocusSessionRepository>>(),
      );
    });

    test(
        'focusSessionRepositoryProvider returns the factory repository when init succeeds',
        () async {
      final fakeRepo = _FakeFocusSessionRepository();
      final container = ProviderContainer(
        overrides: [
          focusSessionRepositoryFactoryProvider
              .overrideWithValue(() => fakeRepo),
        ],
      );
      addTearDown(container.dispose);

      final repo =
          await container.read(focusSessionRepositoryProvider.future);
      expect(repo, same(fakeRepo));
      expect(fakeRepo.initCalled, isTrue);
    });

    test('disposing container calls the timer service dispose', () {
      final service = _DisposableTimer();
      final container = ProviderContainer(overrides: [
        studyTimerServiceFactoryProvider.overrideWithValue(() => service),
      ]);
      expect(container.read(studyTimerServiceProvider), same(service));
      container.dispose();
      expect(service.disposed, isTrue);
    });

    test('disposing the provider container cancels an active session timer', () {
      fakeAsync((async) {
        final container = ProviderContainer(overrides: [
          sessionRepositoryProvider.overrideWithValue(FakeSessionRepository()),
          notificationServiceProvider.overrideWithValue(NotificationService()),
        ]);
        final service = container.read(studyTimerServiceProvider);
        unawaited(service.startSession(plannedDurationMinutes: 25));
        async.flushMicrotasks();
        expect(service.hasActiveSession, isTrue);
        expect(async.pendingTimers, isNotEmpty);
        container.dispose();
        async.flushMicrotasks();
        expect(async.pendingTimers, isEmpty);
      });
    });

    test('provider container can be disposed safely after reading all providers', () {
      final container = ProviderContainer();
      container.read(sessionRepositoryProvider);
      container.read(studyTimerServiceProvider);
      container.read(focusPracticeServiceProvider);
      expect(() => container.dispose(), returnsNormally);
    });

    test('focusSessionRepositoryProvider surfaces a failed init as an error, not a dead repository', () async {
      final repo = _FlakyInitFocusSessionRepository();
      final container = ProviderContainer(
        overrides: [
          focusSessionRepositoryFactoryProvider.overrideWithValue(() => repo),
        ],
      );
      addTearDown(container.dispose);

      await expectLater(
        container.read(focusSessionRepositoryProvider.future),
        throwsA(isA<FocusSessionRepositoryInitException>()),
      );
      expect(container.read(focusSessionRepositoryProvider).hasError, isTrue);
      expect(repo.initCalls, 1);
    });

    test('focusSessionRepositoryProvider retries init after invalidation and returns the repository', () async {
      final repo = _FlakyInitFocusSessionRepository();
      final container = ProviderContainer(
        overrides: [
          focusSessionRepositoryFactoryProvider.overrideWithValue(() => repo),
        ],
      );
      addTearDown(container.dispose);

      await expectLater(
        container.read(focusSessionRepositoryProvider.future),
        throwsA(isA<FocusSessionRepositoryInitException>()),
      );

      // The box became available: a retry (provider invalidation) recovers
      // without restarting the app.
      container.invalidate(focusSessionRepositoryProvider);
      final resolved = await container.read(focusSessionRepositoryProvider.future);
      expect(resolved, same(repo));
      expect(repo.initCalls, 2);
    });
  });
}
