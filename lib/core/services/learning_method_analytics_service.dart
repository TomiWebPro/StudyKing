import 'package:studyking/core/data/hive_initializer.dart';
import 'package:studyking/core/utils/serialized_write_queue.dart';
import 'dart:math';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:meta/meta.dart' show visibleForTesting;
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/models/learning_preference_model.dart';
import 'package:studyking/core/errors/result.dart';

class LearningMethodAnalyticsService {

  /// Keys of [LearningPreference.methodEffectivenessScores] that name an
  /// actual lesson block type. Modality (`visual_slides`/`visual_text`) and
  /// spaced-repetition (`sr_adherence`) analytics share the same map, so the
  /// preferred-type fold must filter to this set — otherwise an analytics key
  /// becomes the student's "preferred content type" and is injected into the
  /// tutor prompt (#2455).
  static const Set<String> _blockTypeKeys = {
    'text',
    'visual',
    'explanation',
    'example',
    'exercise',
    'slide',
    'quiz',
    'summary',
    'analogy',
  };

  Box<LearningPreference>? _box;

  /// [box] is a test seam: production callers leave it null and [init] opens
  /// the Hive box, while unit tests inject a hand-written fake.
  LearningMethodAnalyticsService({
    @visibleForTesting Box<LearningPreference>? box,
  }) : _box = box;

  Future<void> init() async {
    if (_box?.isOpen == true) return;
    _box = Hive.isBoxOpen(HiveBoxNames.learningPreferences)
        ? Hive.box<LearningPreference>(HiveBoxNames.learningPreferences)
        : await HiveInitializer.box<LearningPreference>(HiveBoxNames.learningPreferences);
  }

  Box<LearningPreference> get _requireBox {
    if (_box == null || !_box!.isOpen) {
      throw StateError('LearningMethodAnalyticsService not initialized');
    }
    return _box!;
  }

  Future<Result<LearningPreference>> getPreference(String studentId) async {
    return Result.capture(() async {
      final box = _requireBox;
      final existing = box.get(studentId);
      if (existing != null) return existing;
      return LearningPreference.empty(studentId);
    }, context: 'getPreference');
  }

  static final SerializedWriteQueue _writes = SerializedWriteQueue();

  /// Reads, changes and saves one student's preferences, one write at a time:
  /// two records in flight would otherwise drop each other (#3988).
  Future<Result<void>> _update(
    String studentId,
    String context,
    LearningPreference Function(LearningPreference current) change,
  ) =>
      Result.capture(
        () => _writes.run(studentId, () async {
          final box = _requireBox;
          final current =
              box.get(studentId) ?? LearningPreference.empty(studentId);
          await box.put(studentId, change(current));
        }),
        context: context,
      );

  /// [current] with [score] added to the running average under [key].
  static LearningPreference _observe(
    LearningPreference current,
    String key,
    double score,
  ) {
    final scores = Map<String, double>.from(current.methodEffectivenessScores);
    final counts = Map<String, int>.from(current.methodObservationCounts);
    final count = counts[key] ?? 0;
    scores[key] = (((scores[key] ?? 0.0) * count) + score) / (count + 1);
    counts[key] = count + 1;
    return current.copyWith(
      methodEffectivenessScores: scores,
      methodObservationCounts: counts,
    );
  }

  Future<Result<void>> recordBlockTypeEngagement({
    required String studentId,
    required String blockType,
    required double quizScore,
  }) =>
      _update(studentId, 'recordBlockTypeEngagement', (current) {
        final updated = _observe(current, blockType, quizScore);
        final preferred = updated.methodEffectivenessScores.entries
            .where((e) => _blockTypeKeys.contains(e.key))
            .fold<MapEntry<String, double>?>(
              null,
              (best, e) => best == null || e.value > best.value ? e : best,
            );
        return updated.copyWith(
          preferredBlockType: preferred?.key ?? current.preferredBlockType,
        );
      });

  Future<Result<void>> recordSessionDuration({
    required String studentId,
    required int durationMinutes,
    required double accuracyImprovement,
  }) =>
      _update(studentId, 'recordSessionDuration', (current) {
        final optimal = current.optimalSessionDurationMinutes;
        final int newOptimal;
        if (accuracyImprovement > 0.1) {
          newOptimal = optimal;
        } else if (durationMinutes > optimal + 5) {
          newOptimal = max(10, optimal - 5);
        } else {
          newOptimal = min(60, optimal + 5);
        }
        return current.copyWith(optimalSessionDurationMinutes: newOptimal);
      });

  Future<Result<void>> recordVisualPreference({
    required String studentId,
    required bool usedSlides,
    required double quizScore,
  }) =>
      _update(studentId, 'recordVisualPreference', (current) {
        final updated = _observe(
          current,
          'visual_${usedSlides ? "slides" : "text"}',
          quizScore,
        );
        final slides =
            updated.methodEffectivenessScores['visual_slides'] ?? 0.0;
        final plain = updated.methodEffectivenessScores['visual_text'] ?? 0.0;
        return updated.copyWith(
          prefersVisualExplanations: slides > plain && slides > 0.5,
        );
      });

  Future<Result<void>> recordSpacedRepetitionEffectiveness({
    required String studentId,
    required bool usedSpacedRepetition,
    required double retentionScore,
  }) =>
      _update(studentId, 'recordSpacedRepetitionEffectiveness', (current) {
        final updated = _observe(current, 'sr_adherence', retentionScore);
        return updated.copyWith(
          spacedRepetitionEffectiveness:
              updated.methodEffectivenessScores['sr_adherence'],
        );
      });
  Future<Result<Map<String, dynamic>>> getLearningInsights(String studentId) async {
    return Result.capture(() async {
      // A record that is not there is a success with an empty preference; a
      // failed read must not look like one (#1807).
      final pref = (await getPreference(studentId)).requireData();

      final insights = <String, dynamic>{
        'preferredBlockType': pref.preferredBlockType,
        'optimalSessionMinutes': pref.optimalSessionDurationMinutes,
        'prefersVisual': pref.prefersVisualExplanations,
        'prefersStepByStep': pref.prefersStepByStep,
        'srEffectiveness': pref.spacedRepetitionEffectiveness,
        'methodScores': pref.methodEffectivenessScores,
        'hasData': pref.methodEffectivenessScores.isNotEmpty,
      };

      return insights;
    }, context: 'getLearningInsights');
  }

  Future<Result<List<LearningPreference>>> getAllPreferences() async {
    return Result.capture(() async {
      final box = _requireBox;
      return box.values.toList();
    }, context: 'getAllPreferences');
  }
}
