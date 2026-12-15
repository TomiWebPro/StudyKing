import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/features/settings/data/models/accessibility_preferences.dart';
import 'package:studyking/features/settings/data/models/user_profile_model.dart';

/// Hand-written compat adapter for [UserProfile] (typeId 10).
///
/// The generated `UserProfileAdapter` hard-casts field 8 to
/// `AccessibilityPreferences?`. Field 8 was a `String`
/// (`accessibilitySettings`, default `'default'`) until it was replaced
/// by `AccessibilityPreferences` under the same `@HiveField(8)`, so every
/// profile frame written before that change throws on decode. This
/// adapter is registered instead of the generated one (see
/// `visitHiveAdapters` in `core/data/hive_type_ids.dart`): a legacy
/// String (or any non-[AccessibilityPreferences] value) at field 8
/// decodes to `null` instead of aborting the whole record, and the
/// one-shot rewrite in `HiveInitializer` then persists the profile
/// under the current schema. Writes are inherited from the generated
/// adapter, so regenerated code cannot silently reintroduce the cast.
class CompatibleUserProfileAdapter extends UserProfileAdapter {
  @override
  UserProfile read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return fromFields(fields);
  }

  static UserProfile fromFields(Map<int, dynamic> fields) {
    final rawPrefs = fields[8];
    return UserProfile(
      id: fields[0] is String ? fields[0] as String : '',
      name: fields[1] is String ? fields[1] as String : '',
      studentId: fields[2] is String ? fields[2] as String : null,
      avatarIcon: fields[3] is String ? fields[3] as String : null,
      learningGoal: fields[4] is String ? fields[4] as String : null,
      preferredStudyTime:
          fields[5] is String ? fields[5] as String : null,
      notificationsEnabled:
          fields[6] is bool ? fields[6] as bool : true,
      language: fields[7] is String ? fields[7] as String : '',
      accessibilityPrefs:
          rawPrefs is AccessibilityPreferences ? rawPrefs : null,
    );
  }
}
