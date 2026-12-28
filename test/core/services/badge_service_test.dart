import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/badge_service.dart';
import 'package:studyking/core/services/notification_service.dart';
import 'package:studyking/features/dashboard/data/models/badge_model.dart';
import 'package:studyking/features/dashboard/data/repositories/badge_repository.dart';
import 'package:studyking/l10n/generated/app_localizations_en.dart';
import 'package:studyking/l10n/generated/app_localizations_es.dart';

class _FakeBadgeRepository implements BadgeRepository {
  final List<BadgeModel> _badges = [];
  Map<String, BadgeModel> _badgeMap = {};
  bool _hasBadgeResult = false;
  int _badgeCount = 0;
  bool failInit = false;
  bool failGetByStudent = false;
  bool failGetBadgeMap = false;
  bool failHasBadge = false;
  bool failGetBadgeCount = false;
  bool failCreate = false;

  @override
  bool get isOpen => true;

  @override
  Future<Result<void>> ensureOpen() async => Result.success(null);

  @override
  Future<Result<void>> init() async => failInit
      ? Result.failure('unavailable')
      : Result.success(null);

  @override
  Future<Result<List<BadgeModel>>> getByStudent(String studentId) async {
    if (failGetByStudent) return Result.failure('getByStudent failed');
    return Result.success(List<BadgeModel>.from(_badges));
  }

  @override
  Future<Result<Map<String, BadgeModel>>> getBadgeMap(String studentId) async {
    if (failGetBadgeMap) return Result.failure('getBadgeMap failed');
    return Result.success(Map<String, BadgeModel>.from(_badgeMap));
  }

  @override
  Future<Result<void>> create(BadgeModel badge) async {
    if (failCreate) return Result.failure('create failed');
    _badges.add(badge);
    _badgeMap = {for (final b in _badges) b.id: b};
    return Result.success(null);
  }

  @override
  Future<Result<bool>> hasBadge(String studentId, String badgeId) async {
    if (failHasBadge) return Result.failure('hasBadge failed');
    return Result.success(_hasBadgeResult);
  }

  @override
  Future<Result<int>> getBadgeCount(String studentId) async {
    if (failGetBadgeCount) return Result.failure('getBadgeCount failed');
    return Result.success(_badgeCount);
  }

  @override
  Future<Result<void>> openBox(String boxName) async => Result.success(null);

  @override
  void attachBox(Box<BadgeModel> box) {}

  @override
  Future<Result<void>> save(String key, BadgeModel item) async => Result.success(null);

  @override
  Future<Result<BadgeModel?>> get(String key) async => Result.success(null);

  @override
  Future<Result<List<BadgeModel>>> getAll() async => Result.success([]);

  @override
  Future<Result<void>> delete(String key) async => Result.success(null);

  @override
  List<BadgeModel> filterBy<K>(K Function(BadgeModel) getter, K value) => [];

  @override
  Future<Result<void>> put(String key, BadgeModel item) async => Result.success(null);

  @override
  Box<BadgeModel> get box => _box!;
  Box<BadgeModel>? _box;
}

List<String> _capturedLogs = [];
void _installLogCapture() {
  _capturedLogs.clear();
  debugPrint = (String? message, {int? wrapWidth}) {
    if (message != null) _capturedLogs.add(message);
  };
}

class _FakeNotificationService extends NotificationService {
  final List<({int id, String name, String description})> unlocked = [];

  @override
  Future<Result<void>> showBadgeUnlocked({
    required int id,
    required String badgeName,
    required String badgeDescription,
  }) async {
    unlocked.add((id: id, name: badgeName, description: badgeDescription));
    return Result.success(null);
  }
}

void _uninstallLogCapture() {
  debugPrint = debugPrintThrottled;
}

void main() {
  group('BadgeService', () {
    late _FakeBadgeRepository mockRepo;
    late BadgeService service;

    setUp(() {
      mockRepo = _FakeBadgeRepository();
      service = BadgeService(
        repository: mockRepo,
        getStats: (studentId) async => Result.success({
          'totalAttempts': 0,
          'correctAttempts': 0,
          'accuracy': 0,
          'totalStudyTimeHours': 0.0,
          'weeklyActivity': 0,
          'dailyActivity': 0,
          'topicsStudied': 0,
        }),
        notificationService: null,
      );
    });

    test('an unavailable badge box stops reads and unlocks (#529)', () async {
      mockRepo.failInit = true;
      expect((await service.getBadges('s')).error, 'unavailable');
      expect((await service.checkAndUnlockBadges('s')).error, 'unavailable');
      expect((await service.hasBadge('s', 'b')).error, 'unavailable');
      expect((await service.getBadgeCount('s')).error, 'unavailable');
      expect((await service.getLockedBadges('s')).error, 'unavailable');
    });

    group('getBadges', () {
      test('returns empty list when no badges', () async {
        final badges = await service.getBadges('student1');
        expect(badges.isSuccess, isTrue);
        expect(badges.data!, isEmpty);
      });

      test('returns badges from repository', () async {
        mockRepo._badges.add(BadgeModel(
          id: 'first_attempt_student1', studentId: 'student1',
          name: 'First Step', description: 'First question',
        ));
        final badges = await service.getBadges('student1');
        expect(badges.data!, hasLength(1));
        expect(badges.data!.first.name, equals('First Step'));
      });

      test('propagates failure when repository fails', () async {
        mockRepo.failGetByStudent = true;
        final result = await service.getBadges('student1');
        expect(result.isFailure, isTrue);
        expect(result.error, contains('getByStudent failed'));
      });

      test('behavioral: uses injected repository via override', () async {
        final custom = _FakeBadgeRepository();
        custom._badges.add(BadgeModel(
          id: 'custom_badge', studentId: 's1', name: 'Custom', description: 'd',
        ));
        final customService = BadgeService(
          repository: custom,
          getStats: (id) async => Result.success({}),
          notificationService: null,
        );
        final result = await customService.getBadges('s1');
        expect(result.isSuccess, isTrue);
        expect(result.data!.first.id, 'custom_badge');
      });
    });

    group('checkAndUnlockBadges', () {
      test('runs without errors with minimal stats', () async {
        final unlocked = await service.checkAndUnlockBadges('student1');
        expect(unlocked.isSuccess, isTrue);
        expect(unlocked.data!, isEmpty);
      });

      test('propagates getBadgeMap failure', () async {
        mockRepo.failGetBadgeMap = true;
        final result = await service.checkAndUnlockBadges('student1');
        expect(result.isFailure, isTrue);
      });

      test('accuracy_gold unlocks at 90% but not at a rounded-up 89.5% '
          '(#1264)', () async {
        Future<Result<Map<String, dynamic>>> statsAt(double exact) async =>
            Result.success({
              'totalAttempts': 200,
              'correctAttempts': (exact * 2).round(),
              'accuracy': 90,
              'accuracyExact': exact,
              'totalStudyTimeHours': 1.0,
              'weeklyActivity': 1,
              'dailyActivity': 1,
              'topicsStudied': 1,
            });

        final belowService = BadgeService(
          repository: mockRepo,
          getStats: (_) => statsAt(89.5),
          notificationService: null,
        );
        final below = await belowService.checkAndUnlockBadges('student1');
        expect(
          below.data!.map((b) => b.definitionId),
          isNot(contains('accuracy_gold')),
        );

        final atService = BadgeService(
          repository: mockRepo,
          getStats: (_) => statsAt(90.0),
          notificationService: null,
        );
        final at = await atService.checkAndUnlockBadges('student1');
        expect(at.data!.map((b) => b.definitionId), contains('accuracy_gold'));
      });
    });

    group('checkAndUnlockBadges persistence', () {
      Future<Result<Map<String, dynamic>>> satisfyingStats(String studentId) async =>
          Result.success({
            'totalAttempts': 1,
            'correctAttempts': 1,
            'accuracy': 50,
            'totalStudyTimeHours': 1.0,
            'weeklyActivity': 1,
            'dailyActivity': 1,
            'topicsStudied': 1,
          });

      test('does not report badge unlocked when the write fails', () async {
        _installLogCapture();
        addTearDown(_uninstallLogCapture);

        mockRepo.failCreate = true;
        final failingService = BadgeService(
          repository: mockRepo,
          getStats: satisfyingStats,
          notificationService: null,
        );

        final result = await failingService.checkAndUnlockBadges('student1');

        expect(result.isSuccess, isTrue);
        expect(result.data, isEmpty);
        expect(
          _capturedLogs.any(
            (l) => l.contains('[W]') && l.contains('Failed to persist badge'),
          ),
          isTrue,
        );
      });

      test('reports badge unlocked and persists it when the write succeeds',
          () async {
        final okService = BadgeService(
          repository: mockRepo,
          getStats: satisfyingStats,
          notificationService: null,
        );

        final result = await okService.checkAndUnlockBadges('student1');

        expect(result.isSuccess, isTrue);
        expect(result.data, hasLength(1));
        expect(result.data!.first.definitionId, 'first_attempt');
        expect(mockRepo._badges, hasLength(1));
      });

      test('second call with unchanged stats unlocks nothing and shows no '
          'second notification', () async {
        final notif = _FakeNotificationService();
        final idempotentService = BadgeService(
          repository: mockRepo,
          getStats: satisfyingStats,
          notificationService: notif,
        );

        final first = await idempotentService.checkAndUnlockBadges('student1');
        final second = await idempotentService.checkAndUnlockBadges('student1');

        expect(first.isSuccess, isTrue);
        expect(first.data, hasLength(1));
        expect(second.isSuccess, isTrue);
        expect(second.data, isEmpty);
        expect(notif.unlocked, hasLength(1));
        expect(mockRepo._badges, hasLength(1));
        expect(mockRepo._badges.first.definitionId, 'first_attempt');
        expect(mockRepo._badges.first.id, 'first_attempt_student1');
      });
    });

    group('hasBadge', () {
      test('returns true when badge exists', () async {
        mockRepo._hasBadgeResult = true;
        expect((await service.hasBadge('student1', 'century')).data!, isTrue);
      });

      test('returns false when badge does not exist', () async {
        mockRepo._hasBadgeResult = false;
        expect((await service.hasBadge('student1', 'nonexistent')).data!, isFalse);
      });

      test('propagates failure when repository fails', () async {
        mockRepo.failHasBadge = true;
        final result = await service.hasBadge('student1', 'any');
        expect(result.isFailure, isTrue);
      });
    });

    group('getBadgeCount', () {
      test('returns badge count from repository', () async {
        mockRepo._badgeCount = 3;
        expect((await service.getBadgeCount('student1')).data!, equals(3));
      });

      test('propagates failure when repository fails', () async {
        mockRepo.failGetBadgeCount = true;
        final result = await service.getBadgeCount('student1');
        expect(result.isFailure, isTrue);
      });
    });

    group('getBadgesByCategory', () {
      test('returns empty map when no badges', () async {
        final categorized = await service.getBadgesByCategory('student1');
        expect(categorized.isSuccess, isTrue);
        expect(categorized.data!, isEmpty);
      });

      test('groups badges by category', () async {
        mockRepo._badges.addAll([
          BadgeModel(
            id: 'b1', studentId: 's1', name: 'First Step',
            description: 'd', category: 'milestone',
          ),
          BadgeModel(
            id: 'b2', studentId: 's1', name: 'Century',
            description: 'd', category: 'milestone',
          ),
          BadgeModel(
            id: 'b3', studentId: 's1', name: 'Gold',
            description: 'd', category: 'accuracy',
          ),
        ]);

        final categorized = await service.getBadgesByCategory('s1');

        expect(categorized.data!.length, equals(2));
        expect(categorized.data!['milestone']!.length, equals(2));
        expect(categorized.data!['accuracy']!.length, equals(1));
      });
    });

    group('getLockedBadges', () {
      test('returns all definitions when no badges are earned', () async {
        final locked = await service.getLockedBadges('student1');
        expect(locked.isSuccess, isTrue);
        expect(locked.data!, hasLength(BadgeDefinitions.all.length));
      });

      test('excludes earned badges from locked list', () async {
        // Seed with the same key format the real repository
        // produces (BadgeModel.id, i.e. '<definition>_<studentId>').
        mockRepo._badgeMap = {
          'first_attempt_student1': BadgeModel(
            id: 'first_attempt_student1',
            studentId: 'student1', name: 'First Step', description: 'd',
          ),
        };
        final locked = await service.getLockedBadges('student1');
        expect(locked.isSuccess, isTrue);
        expect(locked.data!.length, lessThan(BadgeDefinitions.all.length));
        expect(
          locked.data!.any((d) => d.id == 'first_attempt'),
          isFalse,
        );
      });

      test('propagates failure when getBadgeMap fails', () async {
        mockRepo.failGetBadgeMap = true;
        final result = await service.getLockedBadges('student1');
        expect(result.isFailure, isTrue);
      });
    });

    group('getBadgeStats', () {
      test('returns stats with zero unlocked badges', () async {
        final stats = await service.getBadgeStats('student1');
        expect(stats.isSuccess, isTrue);
        expect(stats.data!['total'], greaterThan(0));
        expect(stats.data!['unlocked'], equals(0));
        expect(stats.data!['locked'], greaterThan(0));
        expect(stats.data!['completionPercentage'], equals(0.0));
      });

      test('returns stats with some unlocked badges', () async {
        mockRepo._badges.add(BadgeModel(
          id: 'b1', studentId: 's1', name: 'First Step', description: 'd',
        ));

        final stats = await service.getBadgeStats('s1');
        expect(stats.isSuccess, isTrue);
        expect(stats.data!['unlocked'], equals(1));
        expect(stats.data!['locked'], equals(stats.data!['total'] - 1));
      });
    });

    group('checkAndUnlockBadges with failing stats', () {
      test('logs warning, degrades gracefully and unlocks nothing when getStats fails', () async {
        _installLogCapture();
        addTearDown(_uninstallLogCapture);

        final failingService = BadgeService(
          repository: mockRepo,
          getStats: (studentId) async => Result.failure('stats unavailable'),
          notificationService: null,
        );

        final result = await failingService.checkAndUnlockBadges('student1');

        expect(result.isSuccess, isTrue);
        expect(result.data!, isEmpty);
        expect(
          _capturedLogs.any((l) => l.contains('[W]') && l.contains('getStats')),
          isTrue,
        );
      });
    });

    group('checkAndUnlockBadges notification localization', () {
      Future<Result<Map<String, dynamic>>> firstQuestionStats(String studentId) async =>
          Result.success({
            'totalAttempts': 1,
            'correctAttempts': 1,
            'accuracy': 50,
            'totalStudyTimeHours': 0.5,
            'weeklyActivity': 1,
            'dailyActivity': 1,
            'topicsStudied': 1,
          });

      test('passes localized name and description to the notification',
          () async {
        final notif = _FakeNotificationService();
        final localizedService = BadgeService(
          repository: mockRepo,
          getStats: firstQuestionStats,
          notificationService: notif,
          l10n: AppLocalizationsEs(),
        );

        final result = await localizedService.checkAndUnlockBadges('student1');

        expect(result.isSuccess, isTrue);
        expect(result.data, hasLength(1));
        expect(notif.unlocked, hasLength(1));
        expect(notif.unlocked.first.name, equals('Primer paso'));
        expect(
          notif.unlocked.first.description,
          equals('¡Respondió su primera pregunta!'),
        );
      });

      test('falls back to English definitions when no l10n is set', () async {
        final notif = _FakeNotificationService();
        final englishService = BadgeService(
          repository: mockRepo,
          getStats: firstQuestionStats,
          notificationService: notif,
        );

        await englishService.checkAndUnlockBadges('student1');

        expect(notif.unlocked, hasLength(1));
        expect(notif.unlocked.first.name, equals('First Step'));
        expect(
          notif.unlocked.first.description,
          equals('Answered your first question!'),
        );
      });

      test('updateLocalization switches the notification language', () async {
        final notif = _FakeNotificationService();
        final switchingService = BadgeService(
          repository: mockRepo,
          getStats: firstQuestionStats,
          notificationService: notif,
          l10n: AppLocalizationsEs(),
        )..updateLocalization(AppLocalizationsEn());

        await switchingService.checkAndUnlockBadges('student1');

        expect(notif.unlocked, hasLength(1));
        expect(notif.unlocked.first.name, equals('First Step'));
        expect(
          notif.unlocked.first.description,
          equals('Answered your first question!'),
        );
      });
    });

    group('badge notification ids', () {
      test('badgeNotificationId is deterministic, int32-bounded and distinct per badge', () {
        final first = BadgeService.badgeNotificationId('first_attempt_student1');
        final again = BadgeService.badgeNotificationId('first_attempt_student1');
        final century = BadgeService.badgeNotificationId('century_student1');

        expect(again, equals(first));
        expect(first, greaterThanOrEqualTo(0));
        expect(first, lessThanOrEqualTo(0x7FFFFFFF));
        expect(century, greaterThanOrEqualTo(0));
        expect(century, lessThanOrEqualTo(0x7FFFFFFF));
        expect(century, isNot(equals(first)));
      });

      test('every badge unlocked in one run gets a distinct int32 id', () async {
        final notif = _FakeNotificationService();
        final allBadgesService = BadgeService(
          repository: mockRepo,
          getStats: (studentId) async => Result.success({
            'totalAttempts': 150,
            'correctAttempts': 140,
            'accuracy': 95,
            'accuracyExact': 95.0,
            'totalStudyTimeHours': 11.0,
            'weeklyActivity': 7,
            'dailyActivity': 5,
            'topicsStudied': 3,
          }),
          notificationService: notif,
        );

        final result = await allBadgesService.checkAndUnlockBadges('student1');

        expect(result.isSuccess, isTrue);
        // Stats satisfy every definition, so several badges unlock in one run.
        expect(notif.unlocked.length, greaterThanOrEqualTo(2));
        expect(notif.unlocked.length, equals(result.data!.length));
        for (final entry in notif.unlocked) {
          expect(entry.id, greaterThanOrEqualTo(0));
          expect(entry.id, lessThanOrEqualTo(0x7FFFFFFF));
        }
        final ids = notif.unlocked.map((e) => e.id).toList();
        expect(ids.toSet(), hasLength(ids.length));
      });
    });
  });
}
