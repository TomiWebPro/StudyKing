import 'package:hive_flutter/hive_flutter.dart';

/// What an old profile record holds in its retired field 8: nothing the app
/// uses. The accessibility settings live in `SettingsBox`.
class RetiredAccessibilityPreferences {
  const RetiredAccessibilityPreferences();
}

/// Reads past the accessibility preferences older versions stored inside the
/// profile (#3953).
///
/// Hive decodes every stored field before the profile adapter picks the ones
/// it knows, so without an adapter for type 34 an old profile could not be
/// opened at all. Nothing writes this type any more; the ID stays taken.
class RetiredAccessibilityPreferencesAdapter
    extends TypeAdapter<RetiredAccessibilityPreferences> {
  @override
  final int typeId = 34;

  @override
  RetiredAccessibilityPreferences read(BinaryReader reader) {
    final fieldCount = reader.readByte();
    for (var i = 0; i < fieldCount; i++) {
      reader
        ..readByte()
        ..read();
    }
    return const RetiredAccessibilityPreferences();
  }

  @override
  void write(BinaryWriter writer, RetiredAccessibilityPreferences obj) {
    writer.writeByte(0);
  }
}
