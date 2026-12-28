import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/errors/data_failure.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/badge_service.dart';
import 'package:studyking/core/services/notification_service.dart';
import 'package:studyking/features/dashboard/data/models/badge_model.dart';
import 'package:studyking/features/dashboard/data/repositories/badge_repository.dart';

class _ThrowingBadgeBox implements Box<BadgeModel> {
  @override
  Iterable<BadgeModel> get values => throw Exception('Box values error');

  @override
  BadgeModel? get(dynamic key, {BadgeModel? defaultValue}) =>
      throw Exception('Box get error');

  @override
  Future<void> put(dynamic key, BadgeModel value) async =>
      throw Exception('Box put error');

  @override
  Future<void> delete(dynamic key) async =>
      throw Exception('Box delete error');

  @override
  Future<int> clear() async => throw Exception('Box clear error');

  @override
  bool get isOpen => true;

  @override
  String get name => 'badges';

  @override
  int get length => 0;

  @override
  bool get isNotEmpty => false;

  @override
  bool get isEmpty => true;

  @override
  bool containsKey(dynamic key) => throw Exception('Box containsKey error');

  @override
  Stream<BoxEvent> watch({dynamic key}) => const Stream.empty();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeBadgeBox implements Box<BadgeModel> {
  final Map<dynamic, BadgeModel> _storage = {};

  @override
  Iterable<BadgeModel> get values => _storage.values;

  @override
  BadgeModel? get(dynamic key, {BadgeModel? defaultValue}) =>
      _storage[key] ?? defaultValue;

  @override
  Future<void> put(dynamic key, BadgeModel value) async {
    _storage[key.toString()] = value;
  }

  @override
  Future<void> delete(dynamic key) async {
    _storage.remove(key.toString());
  }

  @override
  Future<int> clear() async {
    final count = _storage.length;
    _storage.clear();
    return count;
  }

  @override
  bool get isOpen => true;

  @override
  String get name => 'badges';

  @override
  int get length => _storage.length;

  @override
  bool get isNotEmpty => _storage.isNotEmpty;

  @override
  bool get isEmpty => _storage.isEmpty;

  @override
  bool containsKey(dynamic key) => _storage.containsKey(key.toString());

  @override
  Stream<BoxEvent> watch({dynamic key}) => const Stream.empty();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _BadgeModelAdapter extends TypeAdapter<BadgeModel> {
  @override
  final int typeId = 31;

  @override
  BadgeModel read(BinaryReader reader) {
    final id = reader.readString();
    final studentId = reader.readString();
    final name = reader.readString();
    final description = reader.readString();
    final iconName = reader.readString();
    final category = reader.readString();
    final unlockedAt = DateTime.fromMillisecondsSinceEpoch(reader.readInt());
    Map<String, dynamic>? criteria;
    if (reader.readBool()) {
      criteria = Map<String, dynamic>.from(jsonDecode(reader.readString()) as Map);
    }
    final definitionId = reader.readString();
    return BadgeModel(
      id: id,
      studentId: studentId,
      name: name,
      description: description,
      iconName: iconName,
      category: category,
      unlockedAt: unlockedAt,
      criteria: criteria,
      definitionId: definitionId,
    );
  }

  @override
  void write(BinaryWriter writer, BadgeModel obj) {
    writer.writeString(obj.id);
    writer.writeString(obj.studentId);
    writer.writeString(obj.name);
    writer.writeString(obj.description);
    writer.writeString(obj.iconName);
    writer.writeString(obj.category);
    writer.writeInt(obj.unlockedAt.millisecondsSinceEpoch);
    writer.writeBool(obj.criteria != null);
    if (obj.criteria != null) {
      writer.writeString(jsonEncode(obj.criteria));
    }
    writer.writeString(obj.definitionId);
  }
}

class _NoopNotificationService extends NotificationService {
  @override
  Future<Result<void>> showBadgeUnlocked({
    required int id,
    required String badgeName,
    required String badgeDescription,
  }) async =>
      Result.success(null);
}

BadgeModel createTestBadge({
  String id = 'badge-1',
  String studentId = 'student-1',
  String name = 'First Step',
  String description = 'Answered your first question!',
  String iconName = 'emoji_events',
  String category = 'milestone',
  DateTime? unlockedAt,
}) {
  return BadgeModel(
    id: id,
    studentId: studentId,
    name: name,
    description: description,
    iconName: iconName,
    category: category,
    unlockedAt: unlockedAt,
  );
}

class _UnavailableBadges extends BadgeRepository {
  @override
  Future<Result<void>> openBox(String boxName) async =>
      Result.failure('Failed to open box "$boxName": unavailable');
}

void main() {
  test('init converts open failure to Result.failure (#529)', () async {
    final result = await _UnavailableBadges().init();
    expect(result.isFailure, isTrue);
    expect(result.failure?.technicalDetail, contains('unavailable'));
  });

  group('BadgeRepository (attached to fake box)', () {
    late BadgeRepository repository;
    late _FakeBadgeBox fakeBox;

    setUp(() {
      repository = BadgeRepository();
      fakeBox = _FakeBadgeBox();
      repository.attachBox(fakeBox);
    });

    group('create', () {
      test('stores a badge', () async {
        final badge = createTestBadge();
        await repository.create(badge);
        final stored = await repository.get(badge.id);
        expect(stored.data, isNotNull);
        expect(stored.data?.name, 'First Step');
      });

      test('overwrites existing badge with same id', () async {
        await repository.create(createTestBadge(id: 'badge-1', name: 'Original'));
        await repository.create(createTestBadge(id: 'badge-1', name: 'Updated'));
        expect((await repository.get('badge-1')).data?.name, 'Updated');
      });

      test('returns Result.success when the save succeeds', () async {
        final badge = createTestBadge();
        final result = await repository.create(badge);
        expect(result.isSuccess, isTrue);
        expect(result.error, isNull);
      });
    });

    group('get', () {
      test('returns null for non-existent badge', () async {
        expect((await repository.get('none')).data, isNull);
      });

      test('returns stored badge', () async {
        await repository.create(createTestBadge());
        final result = await repository.get('badge-1');
        expect(result.data?.id, 'badge-1');
        expect(result.data?.studentId, 'student-1');
        expect(result.data?.category, 'milestone');
      });
    });

    group('getByStudent', () {
      test('returns badges for student sorted by unlockedAt descending', () async {
        final earlier = DateTime(2024, 1, 1);
        final later = DateTime(2024, 6, 1);
        await repository.create(createTestBadge(
            id: 'b1', studentId: 's1', unlockedAt: earlier));
        await repository.create(createTestBadge(
            id: 'b2', studentId: 's1', unlockedAt: later));
        await repository.create(createTestBadge(
            id: 'b3', studentId: 's2'));
        final result = await repository.getByStudent('s1');
        expect(result.isSuccess, isTrue);
        expect(result.data!.length, 2);
        expect(result.data!.first.id, 'b2');
      });

      test('returns empty list for student with no badges', () async {
        final result = await repository.getByStudent('none');
        expect(result.isSuccess, isTrue);
        expect(result.data, isEmpty);
      });

      test('orders by unlockedAt descending with multiple badges', () async {
        final first = DateTime(2024, 3, 1);
        final second = DateTime(2024, 2, 1);
        final third = DateTime(2024, 1, 1);
        await repository.create(createTestBadge(
            id: 'b1', studentId: 's1', unlockedAt: third));
        await repository.create(createTestBadge(
            id: 'b2', studentId: 's1', unlockedAt: second));
        await repository.create(createTestBadge(
            id: 'b3', studentId: 's1', unlockedAt: first));
        final result = await repository.getByStudent('s1');
        expect(result.isSuccess, isTrue);
        expect(result.data![0].id, 'b3');
        expect(result.data![1].id, 'b2');
        expect(result.data![2].id, 'b1');
      });

      test('returns Result.success with data', () async {
        await repository.create(createTestBadge(id: 'b1', studentId: 's1'));
        final result = await repository.getByStudent('s1');
        expect(result.isSuccess, isTrue);
        expect(result.error, isNull);
        expect(result.data, isNotNull);
      });
    });

    group('hasBadge', () {
      test('returns true when student has the badge', () async {
        await repository.create(createTestBadge(id: 'b1', studentId: 's1'));
        final result = await repository.hasBadge('s1', 'b1');
        expect(result.isSuccess, isTrue);
        expect(result.data, isTrue);
      });

      test('returns false when student lacks the badge', () async {
        await repository.create(createTestBadge(id: 'b1', studentId: 's1'));
        final result = await repository.hasBadge('s1', 'b2');
        expect(result.isSuccess, isTrue);
        expect(result.data, isFalse);
      });

      test('returns false when different student has the badge', () async {
        await repository.create(createTestBadge(id: 'b1', studentId: 's1'));
        final result = await repository.hasBadge('s2', 'b1');
        expect(result.isSuccess, isTrue);
        expect(result.data, isFalse);
      });
    });

    group('getBadgeMap', () {
      test('returns map of badge id to badge for student', () async {
        await repository.create(createTestBadge(
            id: 'b1', studentId: 's1', name: 'First'));
        await repository.create(createTestBadge(
            id: 'b2', studentId: 's1', name: 'Second'));
        await repository.create(createTestBadge(
            id: 'b3', studentId: 's2'));
        final result = await repository.getBadgeMap('s1');
        expect(result.isSuccess, isTrue);
        final map = result.data!;
        expect(map.length, 2);
        expect(map['b1']?.name, 'First');
        expect(map['b2']?.name, 'Second');
        expect(map['b3'], isNull);
      });

      test('returns empty map when student has no badges', () async {
        final result = await repository.getBadgeMap('none');
        expect(result.isSuccess, isTrue);
        expect(result.data, isEmpty);
      });

      test('propagates failure cleanly via Result', () async {
        await repository.create(createTestBadge(
            id: 'unique-id', studentId: 's1', category: 'accuracy'));
        final result = await repository.getBadgeMap('s1');
        expect(result.isSuccess, isTrue);
        expect(result.data!.containsKey('unique-id'), isTrue);
        expect(result.data!['unique-id']!.category, 'accuracy');
      });
    });

    group('getBadgeCount', () {
      test('returns correct count for student', () async {
        await repository.create(createTestBadge(
            id: 'b1', studentId: 's1'));
        await repository.create(createTestBadge(
            id: 'b2', studentId: 's1'));
        await repository.create(createTestBadge(
            id: 'b3', studentId: 's2'));
        final result = await repository.getBadgeCount('s1');
        expect(result.isSuccess, isTrue);
        expect(result.data, 2);
      });

      test('returns zero when student has no badges', () async {
        final result = await repository.getBadgeCount('none');
        expect(result.isSuccess, isTrue);
        expect(result.data, 0);
      });

      test('counts multiple badges for same student', () async {
        for (int i = 1; i <= 5; i++) {
          await repository.create(createTestBadge(
              id: 'b$i', studentId: 's1'));
        }
        final result = await repository.getBadgeCount('s1');
        expect(result.isSuccess, isTrue);
        expect(result.data, 5);
      });
    });

    group('getAll', () {
      test('returns all badges', () async {
        await repository.create(createTestBadge(id: 'b1'));
        await repository.create(createTestBadge(id: 'b2'));
        expect((await repository.getAll()).data!.length, 2);
      });

      test('returns empty when no badges', () async {
        expect((await repository.getAll()).data, isEmpty);
      });
    });

    group('delete', () {
      test('removes a badge', () async {
        await repository.create(createTestBadge());
        await repository.delete('badge-1');
        expect((await repository.get('badge-1')).data, isNull);
      });

      test('does nothing for non-existent id', () async {
        await repository.delete('none');
      });
    });

  });

  group('BadgeRepository (init with real Hive)', () {
    late BadgeRepository repository;
    late String hivePath;

    setUpAll(() {
      Hive.registerAdapter(_BadgeModelAdapter());
    });

    setUp(() async {
      final dir = await Directory.systemTemp.createTemp('badge_repo_test_');
      hivePath = dir.path;
      Hive.init(hivePath);
      repository = BadgeRepository();
      await repository.init();
    });

    tearDown(() async {
      await repository.box.close();
      await Hive.deleteBoxFromDisk('badges');
    });

    test('init opens badge box and supports CRUD', () async {
      final badge = createTestBadge(id: 'init-1', name: 'Init Test');
      await repository.create(badge);
      final stored = await repository.get('init-1');
      expect(stored.data, isNotNull);
      expect(stored.data!.name, 'Init Test');
    });

    test('getByStudent works after init', () async {
      await repository.create(createTestBadge(id: 'a1', studentId: 's1'));
      await repository.create(createTestBadge(id: 'a2', studentId: 's1'));
      await repository.create(createTestBadge(id: 'b1', studentId: 's2'));

      final result = await repository.getByStudent('s1');
      expect(result.isSuccess, isTrue);
      expect(result.data!.length, 2);
    });

    test('hasBadge works after init', () async {
      await repository.create(createTestBadge(id: 'h1', studentId: 's1'));
      final has = await repository.hasBadge('s1', 'h1');
      expect(has.isSuccess, isTrue);
      expect(has.data, isTrue);
      final notHas = await repository.hasBadge('s1', 'none');
      expect(notHas.isSuccess, isTrue);
      expect(notHas.data, isFalse);
    });

    test('hasBadge matches a badge unlocked through checkAndUnlockBadges '
        'by definition id, not by the opaque storage key', () async {
      final service = BadgeService(
        repository: repository,
        getStats: (_) async => Result.success({'totalAttempts': 1}),
        notificationService: _NoopNotificationService(),
      );

      final unlocked = await service.checkAndUnlockBadges('s1');

      expect(unlocked.isSuccess, isTrue);
      expect(unlocked.data!.map((b) => b.definitionId), contains('first_attempt'));
      expect(
        unlocked.data!.every((b) => b.id != 'first_attempt'),
        isTrue,
        reason: 'the storage key must stay opaque, not the definition id',
      );
      expect((await repository.hasBadge('s1', 'first_attempt')).data, isTrue);
      expect((await service.hasBadge('s1', 'first_attempt')).data, isTrue);
      expect((await repository.hasBadge('s1', 'century')).data, isFalse);
    });

    test('getBadgeCount works after init', () async {
      await repository.create(createTestBadge(id: 'c1', studentId: 's1'));
      await repository.create(createTestBadge(id: 'c2', studentId: 's1'));
      final result = await repository.getBadgeCount('s1');
      expect(result.isSuccess, isTrue);
      expect(result.data, 2);
    });

    test('getBadgeMap works after init', () async {
      await repository.create(createTestBadge(id: 'm1', studentId: 's1'));
      final result = await repository.getBadgeMap('s1');
      expect(result.isSuccess, isTrue);
      expect(result.data!, contains('m1'));
    });

    test('delete works after init', () async {
      await repository.create(createTestBadge(id: 'd1'));
      await repository.delete('d1');
      expect((await repository.get('d1')).data, isNull);
    });

    test('getAll works after init', () async {
      await repository.create(createTestBadge(id: 'g1'));
      await repository.create(createTestBadge(id: 'g2'));
      expect((await repository.getAll()).data, hasLength(2));
    });
  });

  group('BadgeRepository (throwing fake box)', () {
    late BadgeRepository repository;
    late _ThrowingBadgeBox throwingBox;

    setUp(() {
      repository = BadgeRepository();
      throwingBox = _ThrowingBadgeBox();
      repository.attachBox(throwingBox);
    });

    test('create with throwing box returns error gracefully', () async {
      final badge = createTestBadge();
      await repository.create(badge);
      expect((await repository.get(badge.id)).isFailure, isTrue);
    });

    test('create with throwing box returns failure Result', () async {
      final badge = createTestBadge();
      final result = await repository.create(badge);
      expect(result.isFailure, isTrue);
      expect(result.failure, isNotNull);
      expect(result.failure?.code, DataFailureCode.storagePut);
    });

    test('get with throwing box returns failure', () async {
      final result = await repository.get('any');
      expect(result.isFailure, isTrue);
    });

    test('getAll with throwing box returns failure', () async {
      final result = await repository.getAll();
      expect(result.isFailure, isTrue);
    });

    test('delete with throwing box returns failure', () async {
      final result = await repository.delete('any');
      expect(result.isFailure, isTrue);
    });

    test('getByStudent with throwing box returns failure', () async {
      final result = await repository.getByStudent('s1');
      expect(result.isFailure, isTrue);
      expect(result.error, isNotNull);
      expect(result.error, contains('Failed to getByStudent'));
    });

    test('hasBadge with throwing box returns failure', () async {
      final result = await repository.hasBadge('s1', 'b1');
      expect(result.isFailure, isTrue);
      expect(result.error, contains('Failed to hasBadge'));
    });

    test('getBadgeMap with throwing box returns failure', () async {
      final result = await repository.getBadgeMap('s1');
      expect(result.isFailure, isTrue);
    });

    test('getBadgeCount with throwing box returns failure', () async {
      final result = await repository.getBadgeCount('s1');
      expect(result.isFailure, isTrue);
      expect(result.error, contains('Failed to getBadgeCount'));
    });

    test('Result failure wraps logged descriptive error', () async {
      final result = await repository.getByStudent('s1');
      expect(result.isFailure, isTrue);
      expect(result.error!.isNotEmpty, isTrue);
    });
  });
}
