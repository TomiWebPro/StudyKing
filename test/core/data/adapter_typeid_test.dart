import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:hive/src/adapters/date_time_adapter.dart';
import 'package:hive/src/registry/type_registry_impl.dart';
import 'package:studyking/core/data/adapters.dart';
import 'package:studyking/core/data/hive_initializer.dart';
import 'package:studyking/core/data/hive_type_ids.dart';
import 'package:studyking/features/flashcards/data/adapters/adapters.dart';
import 'package:studyking/features/ingestion/data/adapters/adapters.dart';
import 'package:studyking/features/lessons/data/adapters.dart';
import 'package:studyking/features/planner/data/adapters.dart';
import 'package:studyking/features/planner/data/models/plan_adherence_metric_model.dart';
import 'package:studyking/features/practice/data/adapters.dart';
import 'package:studyking/features/sessions/data/adapters/adapters.dart';
import 'package:studyking/features/settings/data/adapters.dart';
import 'package:studyking/features/subjects/data/adapters.dart';
import 'package:studyking/features/teaching/data/adapters/lesson_recap_adapter.dart';
import 'package:studyking/features/teaching/data/models/lesson_recap_model.dart';

class _OldRecap extends LessonRecapAdapter {
  @override
  int get typeId => 30;
}

/// Every entry point that can put adapters into Hive's global registry.
final Map<String, void Function()> _registrationEntryPoints = {
  'HiveInitializer.registerAdapters': HiveInitializer.registerAdapters,
  'registerPlannerAdapters': registerPlannerAdapters,
  'registerCoreDataAdapters': registerCoreDataAdapters,
  'registerSessionAdapters': registerSessionAdapters,
  'registerIngestionAdapters': registerIngestionAdapters,
  'registerLessonAdapters': registerLessonAdapters,
  'registerSettingsAdapters': registerSettingsAdapters,
  'registerSubjectsAdapters': registerSubjectsAdapters,
  'registerPracticeAdapters': registerPracticeAdapters,
  'registerFlashcardAdapters': registerFlashcardAdapters,
};

/// The adapters Hive actually holds, keyed by their app-level typeId.
Map<int, TypeAdapter> _registeredAdapters() {
  final registry = Hive as TypeRegistryImpl;
  final adapters = <int, TypeAdapter>{};
  for (var typeId = 0; typeId <= 223; typeId++) {
    final resolved = registry.findAdapterForTypeId(
      typeId + TypeRegistryImpl.reservedTypeIds,
    );
    if (resolved != null) adapters[typeId] = resolved.adapter;
  }
  return adapters;
}

void main() {
  tearDown(Hive.resetAdapters);

  test('production adapters have distinct IDs', () {
    final ids = <int>[];
    visitHiveAdapters(<T>(TypeAdapter<T> adapter) => ids.add(adapter.typeId));
    expect(ids.toSet(), hasLength(ids.length));
    expect(ids, containsAll([30, 45]));
  });

  test('old type 30 recaps are rewritten with ID 45', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() async {
      await Hive.close();
      Hive.resetAdapters();
      await dir.delete(recursive: true);
    });
    Hive.init(dir.path);
    Hive.registerAdapter(_OldRecap());
    final box = await Hive.openBox<LessonRecapModel>('lesson_recaps');
    await box.put(
      'id',
      LessonRecapModel.fromJson({
        'id': 'id',
        'sessionId': 's',
        'studentId': 'st',
        'subjectId': 'su',
        'topicId': 't',
        'topicTitle': 'title',
        'generatedAt': DateTime.now().toIso8601String(),
      }),
    );
    await Hive.close();
    Hive.resetAdapters();
    await HiveInitializer.initialize();
    await Hive.close();
    Hive.resetAdapters();
    Hive.registerAdapter(LessonRecapAdapter());
    expect(
      (await HiveInitializer.box<LessonRecapModel>(
        'lesson_recaps',
      )).get('id')?.topicTitle,
      'title',
    );
  });

  test('type 30 metrics still decode through the single owner', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() async {
      await Hive.close();
      Hive.resetAdapters();
      await dir.delete(recursive: true);
    });
    Hive.init(dir.path);
    Hive.resetAdapters();
    Hive.registerAdapter(DateTimeWithTimezoneAdapter(), internal: true);
    HiveInitializer.registerAdapters();

    final box = await Hive.openBox<PlanAdherenceMetric>('adherence_metrics');
    await box.put(
      'metric',
      PlanAdherenceMetric(
        date: DateTime(2026, 1, 2),
        studentId: 'student-1',
        plannedQuestions: 10,
        actualQuestions: 8,
        plannedMinutes: 60,
        actualMinutes: 45,
        adherenceScore: 0.8,
        metadata: {'source': 'test'},
      ),
    );

    final restored = box.get('metric')!;
    expect(restored.studentId, 'student-1');
    expect(restored.adherenceScore, 0.8);
    expect(restored.metadata!['source'], 'test');
  });

  test('every registration entry point resolves through the single registry',
      () {
    final expected = <int, Type>{};
    visitHiveAdapters(<T>(TypeAdapter<T> adapter) {
      expected[adapter.typeId] = adapter.runtimeType;
    });

    for (final entry in _registrationEntryPoints.entries) {
      Hive.resetAdapters();
      entry.value();
      final registered = _registeredAdapters();
      expect(registered, isNotEmpty,
          reason: '${entry.key} registered no adapters');
      for (final adapter in registered.entries) {
        final owned = expected[adapter.key];
        expect(owned, isNotNull,
            reason: '${entry.key} registered typeId ${adapter.key} '
                '(${adapter.value.runtimeType}) outside the single registry');
        expect(adapter.value.runtimeType, owned,
            reason: '${entry.key} resolves typeId ${adapter.key} to '
                '${adapter.value.runtimeType}, but the single registry owns '
                'it as $owned');
      }
    }
  });
}
