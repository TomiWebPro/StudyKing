import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/models/learning_preference_model.dart';
import 'package:studyking/core/data/adapters/datetime_codec.dart';

class LearningPreferenceAdapter extends TypeAdapter<LearningPreference> {
  @override
  final int typeId = 43;

  @override
  LearningPreference read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return LearningPreference(
      studentId: _asStringOrEmpty(fields[0]),
      preferredBlockType: fields[1] as String? ?? 'exercise',
      optimalSessionDurationMinutes:
          (fields[2] as num?)?.toInt() ?? 25,
      prefersVisualExplanations: fields[3] as bool? ?? false,
      prefersStepByStep: fields[4] as bool? ?? true,
      spacedRepetitionEffectiveness:
          (fields[5] as num?)?.toDouble() ?? 0.0,
      methodEffectivenessScores: _asDoubleMap(fields[6]),
      methodObservationCounts: _asIntMap(fields[8]),
      lastUpdated: DateTimeCodec.orUnknown(fields[7] as DateTime?,
          context: 'LearningPreference ${fields[0]} lastUpdated'),
    );
  }

  /// Guarded field-0 read: absent or non-String values (legacy frames,
  /// interrupted writes) decode as '' instead of throwing a cast error
  /// that would make the whole box unreadable.
  static String _asStringOrEmpty(dynamic value) =>
      value is String ? value : '';

  /// Keeps only entries with a String key and a numeric value; malformed
  /// entries are skipped rather than failing the whole record.
  static Map<String, double> _asDoubleMap(dynamic raw) {
    if (raw is! Map) return const {};
    return {
      for (final entry in raw.entries)
        if (entry.key is String && entry.value is num)
          entry.key as String: (entry.value as num).toDouble(),
    };
  }

  static Map<String, int> _asIntMap(dynamic raw) {
    if (raw is! Map) return const {};
    return {
      for (final entry in raw.entries)
        if (entry.key is String && entry.value is num)
          entry.key as String: (entry.value as num).toInt(),
    };
  }

  @override
  void write(BinaryWriter writer, LearningPreference obj) {
    writer
      ..writeByte(9)
      ..writeByte(0)
      ..write(obj.studentId)
      ..writeByte(1)
      ..write(obj.preferredBlockType)
      ..writeByte(2)
      ..write(obj.optimalSessionDurationMinutes)
      ..writeByte(3)
      ..write(obj.prefersVisualExplanations)
      ..writeByte(4)
      ..write(obj.prefersStepByStep)
      ..writeByte(5)
      ..write(obj.spacedRepetitionEffectiveness)
      ..writeByte(6)
      ..write(obj.methodEffectivenessScores)
      ..writeByte(7)
      ..write(obj.lastUpdated)
      ..writeByte(8)
      ..write(obj.methodObservationCounts);
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LearningPreferenceAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}
