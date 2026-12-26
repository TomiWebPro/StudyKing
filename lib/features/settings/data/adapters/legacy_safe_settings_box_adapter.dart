import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/utils/logger.dart';

import '../models/settings_box.dart';

/// Thrown when a persisted [SettingsBox] frame cannot be decoded safely.
///
/// Carries the field-level reason from [SettingsBox.fromLegacyFields], so the
/// repository's `Result` failure names the corrupt field instead of a bare
/// `TypeError` from a cast.
class SettingsBoxDecodeException extends HiveError {
  SettingsBoxDecodeException(super.message);
}

/// Reads [SettingsBox] records without crashing on fields added after the
/// record was written.
///
/// Extends the generated [SettingsBoxAdapter] so the typeId (4) and [write]
/// stay exactly as generated; only [read] is replaced. A missing field falls
/// back to the model default, a wrong-typed field is rejected with a logged,
/// typed [SettingsBoxDecodeException] instead of a `TypeError`.
class LegacySafeSettingsBoxAdapter extends SettingsBoxAdapter {
  static final _logger = const Logger('LegacySafeSettingsBoxAdapter');

  @override
  SettingsBox read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    final decoded = SettingsBox.fromLegacyFields(fields);
    if (decoded.isFailure) {
      final message = decoded.error ?? 'unknown decode failure';
      _logger.w('Rejecting corrupt SettingsBox frame', message);
      throw SettingsBoxDecodeException(message);
    }
    return decoded.data!;
  }
}
