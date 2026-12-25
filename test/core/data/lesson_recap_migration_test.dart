import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/hive_initializer.dart';
import 'package:studyking/features/planner/data/models/plan_adherence_metric_model.dart';
import 'package:studyking/features/teaching/data/models/lesson_recap_model.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  LessonRecapModel makeRecap({
    String id = 'r1',
    DateTime? generatedAt,
  }) {
    return LessonRecapModel(
      id: id,
      sessionId: 's1',
      studentId: 'student-1',
      subjectId: 'subj-1',
      topicId: 'topic-1',
      topicTitle: 'Topic',
      generatedAt: generatedAt ?? DateTime.utc(2026, 1, 1),
    );
  }

  PlanAdherenceMetric makeMetric() => PlanAdherenceMetric(
        date: DateTime(2026, 1, 1),
        studentId: 'student-1',
        plannedQuestions: 10,
        actualQuestions: 8,
        plannedMinutes: 30,
        actualMinutes: 25,
        adherenceScore: 0.8,
      );

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('recap_migration_test_');
    Hive.init(tempDir.path);
    HiveInitializer.registerAdapters();
  });

  tearDown(() async {
    await Hive.close();
    await tempDir.delete(recursive: true);
  });

  group('HiveInitializer.migrateLessonRecaps', () {
    test('rewrites recap frames and sets the flag only after verification',
        () async {
      final recaps = await Hive.openBox<LessonRecapModel>(
        HiveBoxNames.lessonRecaps,
      );
      await recaps.put('missing', LessonRecapModel(
        id: 'missing',
        sessionId: 's2',
        studentId: 'student-1',
        subjectId: 'subj-1',
        topicId: 'topic-1',
        topicTitle: 'Topic',
        generatedAt: LessonRecapModel.unknownGeneratedAt,
      ));
      await recaps.put('utc', makeRecap(id: 'utc'));

      final versions = await Hive.openBox<int>(HiveBoxNames.dbVersion);
      await HiveInitializer.migrateLessonRecaps(recaps, versions);

      expect(versions.get('recaps45'), 1);
      expect(recaps.get('missing')!.generatedAt,
          LessonRecapModel.unknownGeneratedAt);
      expect(recaps.get('utc')!.generatedAt.isUtc, isTrue);
    });

    test('is idempotent once the version flag is set', () async {
      final recaps = await Hive.openBox<LessonRecapModel>(
        HiveBoxNames.lessonRecaps,
      );
      final versions = await Hive.openBox<int>(HiveBoxNames.dbVersion);
      await versions.put('recaps45', 1);
      await recaps.put('a', makeRecap());

      await HiveInitializer.migrateLessonRecaps(recaps, versions);

      expect(versions.get('recaps45'), 1);
      expect(recaps.get('a')!.id, 'r1');
    });

    test('a metric-shaped type-30 frame cannot abort startup', () async {
      // The historic shared type id 30 also stored plan-adherence metrics, so
      // a metric frame can live in the recap box and decode to the wrong
      // model. Writing it through an untyped box produces exactly that frame.
      final raw = await Hive.openBox<dynamic>(HiveBoxNames.lessonRecaps);
      await raw.put('metric', makeMetric());
      await raw.put('recap', makeRecap());
      await raw.close();

      final recaps = await Hive.openBox<LessonRecapModel>(
        HiveBoxNames.lessonRecaps,
      );
      final versions = await Hive.openBox<int>(HiveBoxNames.dbVersion);

      await expectLater(
        HiveInitializer.migrateLessonRecaps(recaps, versions),
        completes,
      );

      // An unreadable frame is permanent: it is skipped and does not keep the
      // migration pending on every launch (#564). Only a failed round-trip of
      // a written entry leaves the flag unset for retry.
      expect(versions.get('recaps45'), 1);
      expect(recaps.get('recap')!.id, 'r1');
    });
  });
}
