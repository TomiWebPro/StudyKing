import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/services/prep_budget.dart';
import 'package:studyking/core/services/prep_budget_repository.dart';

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
      expect(result.data!.caps[PrepCategory.pdfIngestion], 180000);
      expect(result.data!.caps[PrepCategory.questionVariants], 135000);
      expect(result.data!.caps[PrepCategory.lessonPrep], 90000);
      expect(result.data!.caps[PrepCategory.embeddings], 45000);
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
      await box.put('prepBudgetCaps', {'embeddings': 40000});

      final result = repo.load();
      expect(result.isSuccess, isTrue);
      expect(result.data, isNotNull);
      expect(result.data!.enabled, isTrue);
      expect(result.data!.caps[PrepCategory.embeddings], 40000);
      // Missing categories fall back to defaults.
      expect(result.data!.caps[PrepCategory.pdfIngestion], 180000);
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

    // Issue #1934: a partially persisted prep state must never load as
    // permissive defaults (master switch back on, full caps).
    test('load fails when only a non-master prep key is persisted', () async {
      await repo.init();
      final box = Hive.box(HiveBoxNames.settings);
      await box.put('prepBudgetWindow', PrepBudgetWindow.day.name);

      final result = repo.load();
      expect(result.isFailure, isTrue);
      expect(result.data, isNull);
      expect(result.error, contains('Failed to load prep budget'));
    });

    test('load fails when caps are persisted without the master switch', () async {
      await repo.init();
      final box = Hive.box(HiveBoxNames.settings);
      await box.put('prepBudgetCaps', {'embeddings': 75000});

      final result = repo.load();
      expect(result.isFailure, isTrue);
      expect(result.data, isNull);
    });

    test('load fails when the master switch is persisted without caps', () async {
      await repo.init();
      final box = Hive.box(HiveBoxNames.settings);
      await box.put('prepBudgetEnabled', false);

      final result = repo.load();
      expect(result.isFailure, isTrue);
      expect(result.data, isNull);
    });

    test('load returns defaults when the box only holds unrelated settings', () async {
      await repo.init();
      final box = Hive.box(HiveBoxNames.settings);
      // The settings box is shared: an unrelated key is not partial prep
      // state and must not turn a first run into a failure.
      await box.put('dailyCapMinutes', 60);

      final result = repo.load();
      expect(result.isSuccess, isTrue);
      expect(result.data, isNotNull);
      expect(result.data!.enabled, isTrue);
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

    // Issue #1041: a legacy persisted budget whose caps sum past the
    // reference (old defaults summed to 550k) is clamped back inside the
    // partition on load instead of resurrecting the over-allocation.
    test('load clamps legacy over-allocated caps to the reference total',
        () async {
      await repo.init();
      final box = Hive.box(HiveBoxNames.settings);
      await box.put('prepBudgetEnabled', true);
      await box.put('prepBudgetCaps', {
        'pdf_ingestion': 200000,
        'question_variants': 150000,
        'lesson_prep': 100000,
        'embeddings': 50000,
        'background': 50000,
      });

      final result = repo.load();
      expect(result.isSuccess, isTrue);
      expect(result.data!.totalCappedTokens,
          lessThanOrEqualTo(PrepBudget.referenceTotalTokens));
      expect(result.data!.caps[PrepCategory.pdfIngestion], 181818);
      expect(result.data!.caps[PrepCategory.background], 45454);
    });

    // Issue #1805: a value that does not decode fails the load instead of
    // becoming a permissive default.
    for (final entry in <String, Object>{
      'prepBudgetCaps': {'background': 'lots'},
      'prepBudgetDisabledSubjects': ['math', 7],
      'prepBudgetWindow': 'fortnight',
      'prepBudgetQuietStart': 'late',
    }.entries) {
      test('load fails on a malformed ${entry.key}', () async {
        await repo.init();
        await repo.save(PrepBudget.defaults);
        final box = Hive.box(HiveBoxNames.settings);
        final key = box.keys.cast<String>().firstWhere(
              (k) => k == entry.key,
              orElse: () => entry.key,
            );
        await box.put(key, entry.value);

        final result = repo.load();
        expect(result.isFailure, isTrue);
        expect(result.data, isNull);
      });
    }

    test('a negative cap is zeroed without inflating the others', () {
      final clamped = const PrepBudget(enabled: true, caps: {
        PrepCategory.lessonPrep: 100000,
        PrepCategory.pdfIngestion: -5,
      }).clampedToReferenceBudget();
      expect(clamped.caps[PrepCategory.lessonPrep], 100000);
      expect(clamped.caps[PrepCategory.pdfIngestion], 0);
    });

    test('save clamps over-allocated caps before persisting', () async {
      await repo.init();
      final overAllocated = PrepBudget(
        enabled: true,
        caps: {for (final c in PrepCategory.values) c: 200000},
      );
      final saveResult = await repo.save(overAllocated);
      expect(saveResult.isSuccess, isTrue);

      final loaded = repo.load();
      expect(loaded.data!.totalCappedTokens,
          lessThanOrEqualTo(PrepBudget.referenceTotalTokens));
    });


    test('save fails when box is not open', () async {
      final repo2 = PrepBudgetRepository();
      // No init call, so _box is null.
      final result = await repo2.save(PrepBudget.defaults);
      expect(result.isFailure, isTrue);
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
