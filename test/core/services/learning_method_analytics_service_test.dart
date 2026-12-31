import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:studyking/core/data/adapters/learning_preference_adapter.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/models/learning_preference_model.dart';
import 'package:studyking/core/services/learning_method_analytics_service.dart';

late String _hivePath;

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final dir = await Directory.systemTemp.createTemp('lma_test_');
    _hivePath = dir.path;
    Hive.init(_hivePath);
    Hive.registerAdapter(LearningPreferenceAdapter());
  });

  tearDownAll(() async {
    await Hive.close();
    try {
      await Hive.deleteFromDisk();
    } catch (e, stack) {
      // Best-effort cleanup: the temp directory is deleted right after.
      printOnFailure('Hive.deleteFromDisk failed during teardown: $e\n$stack');
    }
    await Directory(_hivePath).delete(recursive: true);
  });

  group('happy path', () {
    late LearningMethodAnalyticsService service;

    setUp(() async {
      service = LearningMethodAnalyticsService();
      await service.init();
      final box = Hive.box<LearningPreference>(HiveBoxNames.learningPreferences);
      await box.clear();
    });

    test('init reconnects a service after its Hive box closes', () async {
      await service.recordBlockTypeEngagement(
        studentId: 'stu1',
        blockType: 'quiz',
        quizScore: 0.8,
      );
      await Hive.box<LearningPreference>(HiveBoxNames.learningPreferences).close();
      await service.init();

      final result = await service.getPreference('stu1');
      expect(result.isSuccess, isTrue);
      expect(result.data!.methodEffectivenessScores['quiz'], 0.8);
    });

    test('getPreference returns empty preference for new student', () async {
      final result = await service.getPreference('stu1');
      expect(result.isSuccess, isTrue);
      expect(result.data!.studentId, 'stu1');
      expect(result.data!.methodEffectivenessScores, isEmpty);
    });

    test('recordBlockTypeEngagement updates scores and preferred type', () async {
      await service.recordBlockTypeEngagement(
        studentId: 'stu1',
        blockType: 'quiz',
        quizScore: 1.0,
      );
      final pref = (await service.getPreference('stu1')).data!;
      expect(pref.methodEffectivenessScores['quiz'], 1.0);
      expect(pref.preferredBlockType, 'quiz');
    });

    test('recordBlockTypeEngagement averages across calls and keeps best', () async {
      await service.recordBlockTypeEngagement(
        studentId: 'stu1',
        blockType: 'quiz',
        quizScore: 1.0,
      );
      await service.recordBlockTypeEngagement(
        studentId: 'stu1',
        blockType: 'exercise',
        quizScore: 0.0,
      );
      final pref = (await service.getPreference('stu1')).data!;
      // quiz stays at 1.0 (only the recorded blockType is averaged);
      // exercise is recorded once with score 0.0.
      expect(pref.methodEffectivenessScores['quiz'], 1.0);
      expect(pref.methodEffectivenessScores['exercise'], 0.0);
      expect(pref.preferredBlockType, 'quiz');
    });

    test('recordBlockTypeEngagement computes a true mean across repeated observations', () async {
      await service.recordBlockTypeEngagement(
        studentId: 'stu1',
        blockType: 'quiz',
        quizScore: 0.8,
      );
      await service.recordBlockTypeEngagement(
        studentId: 'stu1',
        blockType: 'quiz',
        quizScore: 0.4,
      );
      final pref = (await service.getPreference('stu1')).data!;
      // True mean of 0.8 and 0.4 is 0.6 (the old pseudo-count formula
      // froze the score near the first observation at ~0.795).
      expect(pref.methodEffectivenessScores['quiz'], closeTo(0.6, 1e-9));
      expect(pref.methodObservationCounts['quiz'], 2);
    });

    test('recordBlockTypeEngagement keeps averaging on a third observation', () async {
      await service.recordBlockTypeEngagement(
        studentId: 'stu1',
        blockType: 'quiz',
        quizScore: 0.8,
      );
      await service.recordBlockTypeEngagement(
        studentId: 'stu1',
        blockType: 'quiz',
        quizScore: 0.4,
      );
      await service.recordBlockTypeEngagement(
        studentId: 'stu1',
        blockType: 'quiz',
        quizScore: 0.4,
      );
      final pref = (await service.getPreference('stu1')).data!;
      expect(pref.methodEffectivenessScores['quiz'], closeTo((0.8 + 0.4 + 0.4) / 3, 1e-9));
      expect(pref.methodObservationCounts['quiz'], 3);
    });

    test('preferredBlockType stays a real block type after slides and text lessons', () async {
      // Slides lesson scores 1.0; the modality key gets the same observation.
      await service.recordBlockTypeEngagement(
        studentId: 'stu1',
        blockType: 'visual',
        quizScore: 1.0,
      );
      await service.recordVisualPreference(
        studentId: 'stu1',
        usedSlides: true,
        quizScore: 1.0,
      );
      await service.recordBlockTypeEngagement(
        studentId: 'stu1',
        blockType: 'text',
        quizScore: 0.0,
      );
      final pref = (await service.getPreference('stu1')).data!;
      // The modality key ties the best block type; it must never be chosen.
      expect(pref.preferredBlockType, 'visual');
    });

    test('preferredBlockType ignores modality and spaced-repetition scores above block scores', () async {
      await service.recordBlockTypeEngagement(
        studentId: 'stu1',
        blockType: 'text',
        quizScore: 0.3,
      );
      await service.recordVisualPreference(
        studentId: 'stu1',
        usedSlides: true,
        quizScore: 1.0,
      );
      await service.recordSpacedRepetitionEffectiveness(
        studentId: 'stu1',
        usedSpacedRepetition: true,
        retentionScore: 1.0,
      );
      // Recompute the preferred type after the analytics keys exist: the
      // fold must stay restricted to block-type keys (#2455).
      await service.recordBlockTypeEngagement(
        studentId: 'stu1',
        blockType: 'exercise',
        quizScore: 0.2,
      );
      final pref = (await service.getPreference('stu1')).data!;
      expect(pref.methodEffectivenessScores['visual_slides'], 1.0);
      expect(pref.methodEffectivenessScores['sr_adherence'], 1.0);
      expect(pref.preferredBlockType, 'text');
    });

    test('observation counts persist across service instances', () async {
      await service.recordBlockTypeEngagement(
        studentId: 'stu1',
        blockType: 'quiz',
        quizScore: 0.8,
      );
      final freshService = LearningMethodAnalyticsService();
      await freshService.init();
      await freshService.recordBlockTypeEngagement(
        studentId: 'stu1',
        blockType: 'quiz',
        quizScore: 0.4,
      );
      final pref = (await freshService.getPreference('stu1')).data!;
      expect(pref.methodEffectivenessScores['quiz'], closeTo(0.6, 1e-9));
      expect(pref.methodObservationCounts['quiz'], 2);
    });

    test('recordVisualPreference computes a true mean across repeated observations', () async {
      await service.recordVisualPreference(
        studentId: 'stu1',
        usedSlides: true,
        quizScore: 0.8,
      );
      await service.recordVisualPreference(
        studentId: 'stu1',
        usedSlides: true,
        quizScore: 0.4,
      );
      final pref = (await service.getPreference('stu1')).data!;
      expect(pref.methodEffectivenessScores['visual_slides'], closeTo(0.6, 1e-9));
      expect(pref.methodObservationCounts['visual_slides'], 2);
    });

    test('recordSpacedRepetitionEffectiveness computes a true mean across repeated observations', () async {
      await service.recordSpacedRepetitionEffectiveness(
        studentId: 'stu1',
        usedSpacedRepetition: true,
        retentionScore: 0.9,
      );
      await service.recordSpacedRepetitionEffectiveness(
        studentId: 'stu1',
        usedSpacedRepetition: true,
        retentionScore: 0.3,
      );
      final pref = (await service.getPreference('stu1')).data!;
      expect(pref.methodEffectivenessScores['sr_adherence'], closeTo(0.6, 1e-9));
      expect(pref.spacedRepetitionEffectiveness, closeTo(0.6, 1e-9));
      expect(pref.methodObservationCounts['sr_adherence'], 2);
    });

    test('recordSessionDuration decreases optimal when too long', () async {
      await service.recordSessionDuration(
        studentId: 'stu1',
        durationMinutes: 60,
        accuracyImprovement: 0.0,
      );
      final pref = (await service.getPreference('stu1')).data!;
      expect(pref.optimalSessionDurationMinutes, 20);
    });

    test('recordSessionDuration keeps optimal on strong improvement', () async {
      await service.recordSessionDuration(
        studentId: 'stu1',
        durationMinutes: 60,
        accuracyImprovement: 0.5,
      );
      final pref = (await service.getPreference('stu1')).data!;
      expect(pref.optimalSessionDurationMinutes, 25);
    });

    test('recordVisualPreference sets prefersVisual for high slide score', () async {
      await service.recordVisualPreference(
        studentId: 'stu1',
        usedSlides: true,
        quizScore: 1.0,
      );
      final pref = (await service.getPreference('stu1')).data!;
      expect(pref.methodEffectivenessScores['visual_slides'], 1.0);
      expect(pref.prefersVisualExplanations, isTrue);
    });

    test('recordSpacedRepetitionEffectiveness records sr score', () async {
      await service.recordSpacedRepetitionEffectiveness(
        studentId: 'stu1',
        usedSpacedRepetition: true,
        retentionScore: 0.9,
      );
      final pref = (await service.getPreference('stu1')).data!;
      expect(pref.spacedRepetitionEffectiveness, 0.9);
    });

    test('getLearningInsights reports hasData after recording', () async {
      await service.recordBlockTypeEngagement(
        studentId: 'stu1',
        blockType: 'quiz',
        quizScore: 0.8,
      );
      final result = await service.getLearningInsights('stu1');
      expect(result.isSuccess, isTrue);
      final insights = result.data!;
      expect(insights['hasData'], isTrue);
      expect(insights['preferredBlockType'], 'quiz');
    });

    test('getLearningInsights reports a failed read as a failure (#1807)',
        () async {
      final empty = await service.getLearningInsights('nobody');
      expect(empty.isSuccess, isTrue);
      expect(empty.data!['hasData'], isFalse);

      await Hive.box<LearningPreference>(HiveBoxNames.learningPreferences)
          .close();
      final failed = await service.getLearningInsights('nobody');
      expect(failed.isFailure, isTrue);
      expect(failed.data, isNull);
    });

    test('getAllPreferences returns stored preferences', () async {
      await service.recordBlockTypeEngagement(
        studentId: 'stu1',
        blockType: 'quiz',
        quizScore: 0.8,
      );
      final result = await service.getAllPreferences();
      expect(result.isSuccess, isTrue);
      expect(result.data!.length, 1);
    });
  });

  group('serialized writes (#3988)', () {
    test('concurrent recordBlockTypeEngagement calls both survive', () async {
      final box = _GatedLearningPreferenceBox();
      final service = LearningMethodAnalyticsService(box: box);

      // Hold the first write between its read and its put, then start a
      // second record for the same student: unserialized, the second call
      // reads the same pre-write snapshot and its put drops the first
      // observation.
      box.armGate();
      final first = service.recordBlockTypeEngagement(
        studentId: 'stu1',
        blockType: 'quiz',
        quizScore: 1.0,
      );
      await box.putStarted.future;
      final second = service.recordBlockTypeEngagement(
        studentId: 'stu1',
        blockType: 'quiz',
        quizScore: 0.0,
      );
      box.releaseGate();
      final results = await Future.wait([first, second]);

      expect(results.every((r) => r.isSuccess), isTrue);
      final pref = (await service.getPreference('stu1')).data!;
      expect(pref.methodObservationCounts['quiz'], 2);
      expect(pref.methodEffectivenessScores['quiz'], closeTo(0.5, 1e-9));
    });
  });

  group('failure paths', () {
    test('getPreference before init returns failure', () async {
      final service = LearningMethodAnalyticsService();
      final result = await service.getPreference('stu1');
      expect(result.isFailure, isTrue);
    });
  });
}

/// In-memory [Box] whose next [put] can be held open, so a test can start a
/// second read-modify-write while the first one is still between get and put.
class _GatedLearningPreferenceBox implements Box<LearningPreference> {
  final Map<dynamic, LearningPreference> storage = {};
  bool _gateArmed = false;
  Completer<void> _putGate = Completer<void>();
  final Completer<void> putStarted = Completer<void>();

  void armGate() {
    _gateArmed = true;
    _putGate = Completer<void>();
  }

  void releaseGate() {
    if (!_putGate.isCompleted) _putGate.complete();
  }

  @override
  LearningPreference? get(dynamic key, {LearningPreference? defaultValue}) =>
      storage[key] ?? defaultValue;

  @override
  Future<void> put(dynamic key, LearningPreference value) async {
    if (_gateArmed) {
      _gateArmed = false;
      if (!putStarted.isCompleted) putStarted.complete();
      await _putGate.future;
    }
    storage[key] = value;
  }

  @override
  bool get isOpen => true;

  @override
  Iterable<LearningPreference> get values => storage.values;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
