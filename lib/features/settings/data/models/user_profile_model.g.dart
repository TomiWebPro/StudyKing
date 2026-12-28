// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'user_profile_model.dart';

// **************************************************************************
// TypeAdapterGenerator
// **************************************************************************

// Hand-maintained decode contract (#2267): a record written by an older
// version backfills the fields added later with the model's documented
// defaults; a corrupt frame throws AdapterDecodeException and surfaces as
// Result.failure at the repository boundary instead of a defaulted profile.
class UserProfileAdapter extends TypeAdapter<UserProfile> {
  static const String _adapter = 'UserProfile';

  @override
  final int typeId = 10;

  @override
  UserProfile read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return UserProfile(
      id: AdapterDecodeUtils.required<String>(fields, 0, _adapter, 'id'),
      name: AdapterDecodeUtils.required<String>(fields, 1, _adapter, 'name'),
      studentId: AdapterDecodeUtils.optional<String>(fields, 2, _adapter, 'studentId'),
      avatarIcon: AdapterDecodeUtils.optional<String>(fields, 3, _adapter, 'avatarIcon'),
      learningGoal: AdapterDecodeUtils.optional<String>(fields, 4, _adapter, 'learningGoal'),
      preferredStudyTime: AdapterDecodeUtils.optional<String>(fields, 5, _adapter, 'preferredStudyTime'),
      notificationsEnabled: AdapterDecodeUtils.migrated<bool>(
          fields, 6, true, _adapter, 'notificationsEnabled'),
      language: AdapterDecodeUtils.migrated<String>(
          fields, 7, '', _adapter, 'language'),
      accessibilityPrefs: AdapterDecodeUtils.optional<AccessibilityPreferences>(
          fields, 8, _adapter, 'accessibilityPrefs'),
    );
  }

  @override
  void write(BinaryWriter writer, UserProfile obj) {
    writer
      ..writeByte(9)
      ..writeByte(0)
      ..write(obj.id)
      ..writeByte(1)
      ..write(obj.name)
      ..writeByte(2)
      ..write(obj.studentId)
      ..writeByte(3)
      ..write(obj.avatarIcon)
      ..writeByte(4)
      ..write(obj.learningGoal)
      ..writeByte(5)
      ..write(obj.preferredStudyTime)
      ..writeByte(6)
      ..write(obj.notificationsEnabled)
      ..writeByte(7)
      ..write(obj.language)
      ..writeByte(8)
      ..write(obj.accessibilityPrefs);
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is UserProfileAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}
