import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/services/prep_budget.dart';
import 'package:studyking/core/services/prep_budget_repository.dart';

/// In-memory fake settings box that can partially apply a batch write and
/// then throw, simulating a disk failure mid-save (#1806).
class _FakeSettingsBox implements Box<dynamic> {
  _FakeSettingsBox({
    Map<dynamic, dynamic>? initial,
    this.failPutAllOnce = false,
    this.failDeleteAllOnce = false,
  }) : store = Map<dynamic, dynamic>.of(initial ?? const {});

  final Map<dynamic, dynamic> store;
  final bool failPutAllOnce;
  final bool failDeleteAllOnce;
  int putAllCalls = 0;
  bool _putAllFailed = false;
  bool _deleteFailed = false;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      super.noSuchMethod(invocation);

  @override
  bool get isOpen => true;

  @override
  String get name => 'fake-settings';

  @override
  dynamic get(dynamic key, {dynamic defaultValue}) =>
      store.containsKey(key) ? store[key] : defaultValue;

  @override
  bool containsKey(dynamic key) => store.containsKey(key);

  @override
  Future<void> put(dynamic key, dynamic value) async {
    store[key] = value;
  }

  @override
  Future<void> putAll(Map<dynamic, dynamic> entries) async {
    putAllCalls++;
    if (failPutAllOnce && !_putAllFailed) {
      _putAllFailed = true;
      final first = entries.entries.first;
      store[first.key] = first.value;
      throw StateError('injected putAll failure');
    }
    store.addAll(entries);
  }

  @override
  Future<void> deleteAll(Iterable<dynamic> keys) async {
    if (failDeleteAllOnce && !_deleteFailed) {
      _deleteFailed = true;
      store.remove(keys.first);
      throw StateError('injected deleteAll failure');
    }
    for (final key in keys) {
      store.remove(key);
    }
  }

  @override
  Iterable<dynamic> get keys => store.keys;
}

void main() {
  group('PrepBudgetRepository', () {
    late PrepBudgetRepository repo;

    setUp(() async {
      await Hive.openBox(HiveBoxNames.settings);
      await Hive.box(HiveBoxNames.settings).clear();
      repo = PrepBudgetRepository();
    });

    test('init opens the settings box', () async {
      final result = await repo.init();
      expect(result.isSuccess, isTrue);
    });

    test('load returns defaults when no keys persisted', () async {
      await repo.init();
      final result = repo.load();
      expect(result.isSuccess, isTrue);
      expect(result.data, isNotNull);
      expect(result.data!.enabled, isTrue);
      expect(result.data!.caps[PrepCategory.pdfIngestion], 200000);
      expect(result.data!.caps[PrepCategory.questionVariants], 150000);
      expect(result.data!.caps[PrepCategory.lessonPrep], 100000);
      expect(result.data!.caps[PrepCategory.embeddings], 50000);
      expect(result.data!.caps[PrepCategory.background], 50000);
    });

    test('save then load round-trips the budget', () async {
      await repo.init();
      final budget = PrepBudget.defaults.copyWith(enabled: false, caps: {
        for (final c in PrepCategory.values) c: 100000,
      });
      final saveResult = await repo.save(budget);
      expect(saveResult.isSuccess, isTrue);

      final repo2 = PrepBudgetRepository();
      await repo2.init();
      final loadResult = repo2.load();
      expect(loadResult.isSuccess, isTrue);
      expect(loadResult.data, isNotNull);
      expect(loadResult.data!.enabled, isFalse);
      expect(loadResult.data!.caps[PrepCategory.pdfIngestion], 100000);
    });

    test('save stores enabled flag and caps as raw keys', () async {
      await repo.init();
      final budget = PrepBudget(
        enabled: false,
        caps: {PrepCategory.background: 25000},
      );
      final result = await repo.save(budget);
      expect(result.isSuccess, isTrue);

      final box = Hive.box(HiveBoxNames.settings);
      expect(box.get('prepBudgetEnabled'), isFalse);
      final caps = box.get('prepBudgetCaps') as Map?;
      expect(caps, isNotNull);
      expect(caps!['pdf_ingestion'] is int || caps['pdf_ingestion'] is num, isTrue);
    });

    test('load fills missing categories from defaults', () async {
      await repo.init();
      final box = Hive.box(HiveBoxNames.settings);
      await box.put('prepBudgetEnabled', true);
      // Only persist one category; others must fall back to defaults.
      await box.put('prepBudgetCaps', {'embeddings': 75000});

      final result = repo.load();
      expect(result.isSuccess, isTrue);
      expect(result.data, isNotNull);
      expect(result.data!.enabled, isTrue);
      expect(result.data!.caps[PrepCategory.embeddings], 75000);
      // Missing categories fall back to defaults.
      expect(result.data!.caps[PrepCategory.pdfIngestion], 200000);
      expect(result.data!.caps[PrepCategory.background], 50000);
    });

    // Issue #1068: a failed load must be a failure, never a permissive
    // defaults success that re-enables preparation the student turned off.
    test('load fails (not defaults) when box is not open', () {
      final repo2 = PrepBudgetRepository();
      // No init call, so _box is null.
      final result = repo2.load();
      expect(result.isFailure, isTrue);
      expect(result.data, isNull);
      expect(result.error, isNotNull);
    });

    test('load fails when a persisted value cannot be decoded', () async {
      await repo.init();
      final box = Hive.box(HiveBoxNames.settings);
      // Corrupt the master-switch value: a String where a bool belongs.
      await box.put('prepBudgetEnabled', 'not-a-bool');

      final result = repo.load();
      expect(result.isFailure, isTrue);
      expect(result.data, isNull);
      expect(result.error, contains('Failed to load prep budget'));
    });

    // Issue #1805: malformed caps/disabled values must fail the load, not
    // silently fall back to permissive defaults.
    test('load fails when caps value is not a Map', () async {
      await repo.init();
      final box = Hive.box(HiveBoxNames.settings);
      await box.put('prepBudgetCaps', 'not-a-map');
      final result = repo.load();
      expect(result.isFailure, isTrue);
      expect(result.data, isNull);
    });

    test('load fails when a cap entry is not a num', () async {
      await repo.init();
      final box = Hive.box(HiveBoxNames.settings);
      await box.put('prepBudgetCaps', {'pdf_ingestion': 'lots'});
      final result = repo.load();
      expect(result.isFailure, isTrue);
      expect(result.data, isNull);
    });

    test('load fails when disabled subjects contain non-String entries', () async {
      await repo.init();
      final box = Hive.box(HiveBoxNames.settings);
      await box.put('prepBudgetDisabledSubjects', ['math', 42]);
      final result = repo.load();
      expect(result.isFailure, isTrue);
      expect(result.data, isNull);
    });

    test('load fails when disabled subjects is not a List', () async {
      await repo.init();
      final box = Hive.box(HiveBoxNames.settings);
      await box.put('prepBudgetDisabledSubjects', 'math');
      final result = repo.load();
      expect(result.isFailure, isTrue);
      expect(result.data, isNull);
    });

    test('save fails when box is not open', () async {
      final repo2 = PrepBudgetRepository();
      // No init call, so _box is null.
      final result = await repo2.save(PrepBudget.defaults);
      expect(result.isFailure, isTrue);
    });

    // Issue #1806: a failed save must not leave a half-applied budget.
    test('save rolls back when the batch write partially applies then fails', () async {
      final previousCaps = <String, int>{
        'pdf_ingestion': 111,
        'question_variants': 222,
        'lesson_prep': 333,
        'embeddings': 444,
        'background': 555,
      };
      final box = _FakeSettingsBox(
        failPutAllOnce: true,
        initial: {
          'prepBudgetEnabled': false,
          'prepBudgetCaps': previousCaps,
          'prepBudgetQuietStart': 22,
          'prepBudgetQuietEnd': 8,
          'prepBudgetDisabledSubjects': ['math'],
          'prepBudgetWindow': 'week',
        },
      );
      final failingRepo = PrepBudgetRepository()..attachBox(box);
      final result = await failingRepo.save(
        PrepBudget.defaults.copyWith(enabled: true),
      );
      expect(result.isFailure, isTrue);
      expect(box.store['prepBudgetEnabled'], isFalse);
      expect(box.store['prepBudgetCaps'], previousCaps);
      expect(box.store['prepBudgetQuietStart'], 22);
      expect(box.store['prepBudgetDisabledSubjects'], ['math']);
    });

    test('save rolls back when deleting removed quiet-hours keys fails', () async {
      final box = _FakeSettingsBox(
        failDeleteAllOnce: true,
        initial: {
          'prepBudgetEnabled': false,
          'prepBudgetCaps': {'pdf_ingestion': 111},
          'prepBudgetQuietStart': 22,
          'prepBudgetQuietEnd': 8,
          'prepBudgetDisabledSubjects': ['math'],
          'prepBudgetWindow': 'week',
        },
      );
      final failingRepo = PrepBudgetRepository()..attachBox(box);
      final result = await failingRepo.save(
        PrepBudget.defaults.copyWith(enabled: true),
      );
      expect(result.isFailure, isTrue);
      expect(box.store['prepBudgetEnabled'], isFalse);
      expect(box.store['prepBudgetQuietStart'], 22);
      expect(box.store['prepBudgetQuietEnd'], 8);
    });

    test('save applies the budget as a single batch on success', () async {
      final box = _FakeSettingsBox();
      final batchRepo = PrepBudgetRepository()..attachBox(box);
      final result = await batchRepo.save(
        PrepBudget.defaults.copyWith(enabled: false),
      );
      expect(result.isSuccess, isTrue);
      expect(box.putAllCalls, 1);
      expect(box.store['prepBudgetEnabled'], isFalse);
      expect(box.store.containsKey('prepBudgetQuietStart'), isFalse);
    });

    test('save then load round-trips quiet hours', () async {
      await repo.init();
      final budget = PrepBudget.defaults.copyWith(quietHoursStart: 22, quietHoursEnd: 8);
      await repo.save(budget);

      final repo2 = PrepBudgetRepository();
      await repo2.init();
      final result = repo2.load();
      expect(result.isSuccess, isTrue);
      expect(result.data!.quietHoursStart, 22);
      expect(result.data!.quietHoursEnd, 8);
    });

    test('save deletes quiet hours keys when null', () async {
      await repo.init();
      final withQuiet = PrepBudget.defaults.copyWith(quietHoursStart: 22, quietHoursEnd: 8);
      await repo.save(withQuiet);
      final box = Hive.box(HiveBoxNames.settings);
      expect(box.get('prepBudgetQuietStart'), 22);
      expect(box.get('prepBudgetQuietEnd'), 8);

      final withoutQuiet = PrepBudget.defaults.copyWith();
      await repo.save(withoutQuiet);
      expect(box.get('prepBudgetQuietStart'), isNull);
      expect(box.get('prepBudgetQuietEnd'), isNull);
    });

    test('save then load round-trips disabled subjects', () async {
      await repo.init();
      final budget = PrepBudget.defaults.copyWith(disabledSubjects: {'math', 'history'});
      await repo.save(budget);

      final repo2 = PrepBudgetRepository();
      await repo2.init();
      final result = repo2.load();
      expect(result.isSuccess, isTrue);
      expect(result.data!.disabledSubjects, containsAll(['math', 'history']));
    });

    test('load returns empty disabledSubjects when not persisted', () async {
      await repo.init();
      final result = repo.load();
      expect(result.isSuccess, isTrue);
      expect(result.data!.disabledSubjects, isEmpty);
    });

    test('load returns null quiet hours when not persisted', () async {
      await repo.init();
      final result = repo.load();
      expect(result.isSuccess, isTrue);
      expect(result.data!.quietHoursStart, isNull);
      expect(result.data!.quietHoursEnd, isNull);
    });

    // Issue #893: the rolling window persists alongside the caps.
    test('save then load round-trips the budget window', () async {
      await repo.init();
      final budget = PrepBudget.defaults.copyWith(window: PrepBudgetWindow.day);
      final saveResult = await repo.save(budget);
      expect(saveResult.isSuccess, isTrue);

      final repo2 = PrepBudgetRepository();
      await repo2.init();
      final result = repo2.load();
      expect(result.isSuccess, isTrue);
      expect(result.data!.window, PrepBudgetWindow.day);
    });

    test('load defaults to a week window when none was persisted', () async {
      await repo.init();
      final result = repo.load();
      expect(result.isSuccess, isTrue);
      expect(result.data!.window, PrepBudgetWindow.week);
    });
  });
}
