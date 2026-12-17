import 'package:studyking/core/data/enums.dart';

/// Decoders for enum fields persisted in Hive (as their index) or in
/// backup JSON (as an index or a name). Missing values fall back to the
/// legacy defaults so records written before the field existed keep
/// reading, and are never silently trusted (#2529).

/// Parses a persisted [GeneratedBy]. Legacy records without the field read
/// back as [GeneratedBy.manual].
GeneratedBy generatedByFromRaw(dynamic raw) {
  if (raw is int && raw >= 0 && raw < GeneratedBy.values.length) {
    return GeneratedBy.values[raw];
  }
  if (raw is String) {
    for (final value in GeneratedBy.values) {
      if (value.name == raw) return value;
    }
  }
  return GeneratedBy.manual;
}

/// Parses a persisted [ValidationStatus]. Legacy records without the field
/// read back as [ValidationStatus.pending] so older AI-created artefacts are
/// flagged for review instead of silently trusted
/// (vision_next_term.md §4.3).
ValidationStatus validationStatusFromRaw(dynamic raw) {
  if (raw is int && raw >= 0 && raw < ValidationStatus.values.length) {
    return ValidationStatus.values[raw];
  }
  if (raw is String) {
    for (final value in ValidationStatus.values) {
      if (value.name == raw) return value;
    }
  }
  return ValidationStatus.pending;
}
