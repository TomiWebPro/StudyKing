import 'package:studyking/core/utils/logger.dart';

class LearningPreference {
  static final Logger _logger = const Logger('LearningPreference');

  /// Sentinel for a restored record whose persisted timestamp is absent:
  /// epoch, never the wall clock (which would look freshly updated).
  static final DateTime unknownLastUpdated =
      DateTime.fromMillisecondsSinceEpoch(0);

  final String studentId;
  final String preferredBlockType;
  final int optimalSessionDurationMinutes;
  final bool prefersVisualExplanations;
  final bool prefersStepByStep;
  final double spacedRepetitionEffectiveness;
  final Map<String, double> methodEffectivenessScores;
  final Map<String, int> methodObservationCounts;
  final DateTime lastUpdated;

  const LearningPreference({
    required this.studentId,
    this.preferredBlockType = 'exercise',
    this.optimalSessionDurationMinutes = 25,
    this.prefersVisualExplanations = false,
    this.prefersStepByStep = true,
    this.spacedRepetitionEffectiveness = 0.0,
    this.methodEffectivenessScores = const {},
    this.methodObservationCounts = const {},
    required this.lastUpdated,
  });

  factory LearningPreference.empty(String studentId) {
    return LearningPreference(
      studentId: studentId,
      lastUpdated: DateTime.now(),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'studentId': studentId,
      'preferredBlockType': preferredBlockType,
      'optimalSessionDurationMinutes': optimalSessionDurationMinutes,
      'prefersVisualExplanations': prefersVisualExplanations,
      'prefersStepByStep': prefersStepByStep,
      'spacedRepetitionEffectiveness': spacedRepetitionEffectiveness,
      'methodEffectivenessScores': methodEffectivenessScores,
      'methodObservationCounts': methodObservationCounts,
      'lastUpdated': lastUpdated.toIso8601String(),
    };
  }

  factory LearningPreference.fromMap(Map<String, dynamic> map) {
    final lastUpdated = map['lastUpdated'] != null
        ? DateTime.tryParse(map['lastUpdated'] as String)
        : null;
    if (lastUpdated == null) {
      _logger.w(
        'LearningPreference for ${map['studentId']} is missing a valid '
        'lastUpdated; using epoch sentinel instead of current time',
      );
    }
    return LearningPreference(
      studentId: map['studentId'] as String? ?? '',
      preferredBlockType: map['preferredBlockType'] as String? ?? 'exercise',
      optimalSessionDurationMinutes:
          (map['optimalSessionDurationMinutes'] as num?)?.toInt() ?? 25,
      prefersVisualExplanations:
          map['prefersVisualExplanations'] as bool? ?? false,
      prefersStepByStep: map['prefersStepByStep'] as bool? ?? true,
      spacedRepetitionEffectiveness:
          (map['spacedRepetitionEffectiveness'] as num?)?.toDouble() ?? 0.0,
      methodEffectivenessScores:
          (map['methodEffectivenessScores'] as Map<String, dynamic>?)
                  ?.map((k, v) => MapEntry(k, (v as num).toDouble())) ??
              {},
      methodObservationCounts:
          (map['methodObservationCounts'] as Map<String, dynamic>?)
                  ?.map((k, v) => MapEntry(k, (v as num).toInt())) ??
              {},
      lastUpdated: lastUpdated ?? unknownLastUpdated,
    );
  }

  LearningPreference copyWith({
    String? preferredBlockType,
    int? optimalSessionDurationMinutes,
    bool? prefersVisualExplanations,
    bool? prefersStepByStep,
    double? spacedRepetitionEffectiveness,
    Map<String, double>? methodEffectivenessScores,
    Map<String, int>? methodObservationCounts,
  }) {
    return LearningPreference(
      studentId: studentId,
      preferredBlockType: preferredBlockType ?? this.preferredBlockType,
      optimalSessionDurationMinutes:
          optimalSessionDurationMinutes ?? this.optimalSessionDurationMinutes,
      prefersVisualExplanations:
          prefersVisualExplanations ?? this.prefersVisualExplanations,
      prefersStepByStep: prefersStepByStep ?? this.prefersStepByStep,
      spacedRepetitionEffectiveness: spacedRepetitionEffectiveness ??
          this.spacedRepetitionEffectiveness,
      methodEffectivenessScores:
          methodEffectivenessScores ?? this.methodEffectivenessScores,
      methodObservationCounts:
          methodObservationCounts ?? this.methodObservationCounts,
      lastUpdated: DateTime.now(),
    );
  }
}
