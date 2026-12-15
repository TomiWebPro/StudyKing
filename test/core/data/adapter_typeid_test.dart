import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:studyking/core/data/hive_initializer.dart';
import 'package:studyking/core/data/hive_type_ids.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/features/planner/data/adapters/pending_action_adapter.dart';
import 'package:studyking/features/planner/data/models/pending_action_model.dart';
import 'package:studyking/features/settings/data/models/accessibility_preferences.dart';
import 'package:studyking/features/settings/data/models/user_profile_model.dart';
import 'package:studyking/features/teaching/data/adapters/lesson_recap_adapter.dart';
import 'package:studyking/features/teaching/data/models/lesson_recap_model.dart';

class _OldRecap extends LessonRecapAdapter {
  @override
  int get typeId => 30;
}

/// Copy of Hive's internal DateTime adapter (typeId 18). `resetAdapters`
/// clears Hive's built-in registrations and nothing re-registers them,
/// so tests that reset must restore this before writing/reading frames
/// containing DateTime values.
class _InternalDateTimeAdapter extends TypeAdapter<DateTime> {
  @override
  final int typeId = 18;

  @override
  DateTime read(BinaryReader reader) {
    final millis = reader.readInt();
    final isUtc = reader.readBool();
    return DateTime.fromMillisecondsSinceEpoch(millis, isUtc: isUtc);
  }

  @override
  void write(BinaryWriter writer, DateTime obj) {
    writer.writeInt(obj.millisecondsSinceEpoch);
    writer.writeBool(obj.isUtc);
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is _InternalDateTimeAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}

void _restoreInternalDateTimeAdapter() {
  Hive.registerAdapter(_InternalDateTimeAdapter(), internal: true);
}

/// Pending actions as written before the typeId move: same body, id 5.
class _OldPendingAction extends PendingActionModelAdapter {
  @override
  int get typeId => 5;
}

/// The original `ProfileData` shape stored under typeId 5.
class _FakeProfileData {
  final String id;
  final String name;
  final String? studentId;
  final String? avatarIcon;
  final String? learningGoal;
  final String? preferredStudyTime;
  final bool notificationsEnabled;
  final String language;

  const _FakeProfileData({
    required this.id,
    required this.name,
    this.studentId,
    this.avatarIcon,
    this.learningGoal,
    this.preferredStudyTime,
    this.notificationsEnabled = true,
    this.language = 'en',
  });
}

class _LegacyProfileDataAdapter extends TypeAdapter<_FakeProfileData> {
  @override
  final int typeId = 5;

  @override
  _FakeProfileData read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return _FakeProfileData(
      id: fields[0] as String,
      name: fields[1] as String,
      studentId: fields[2] as String?,
      avatarIcon: fields[3] as String?,
      learningGoal: fields[4] as String?,
      preferredStudyTime: fields[5] as String?,
      notificationsEnabled: fields[6] as bool,
      language: fields[7] as String,
    );
  }

  @override
  void write(BinaryWriter writer, _FakeProfileData obj) {
    writer
      ..writeByte(8)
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
      ..write(obj.language);
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is _LegacyProfileDataAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}

/// A `UserProfile` frame from before field 8 became
/// `AccessibilityPreferences`: field 8 held a String.
class _FakeStringFieldProfile {
  final String id;
  final String name;
  final String language;

  const _FakeStringFieldProfile({
    required this.id,
    required this.name,
    required this.language,
  });
}

class _LegacyStringFieldProfileAdapter
    extends TypeAdapter<_FakeStringFieldProfile> {
  @override
  final int typeId = 10;

  @override
  _FakeStringFieldProfile read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return _FakeStringFieldProfile(
      id: fields[0] as String,
      name: fields[1] as String,
      language: fields[7] as String,
    );
  }

  @override
  void write(BinaryWriter writer, _FakeStringFieldProfile obj) {
    writer
      ..writeByte(9)
      ..writeByte(0)
      ..write(obj.id)
      ..writeByte(1)
      ..write(obj.name)
      ..writeByte(2)
      ..write(null)
      ..writeByte(3)
      ..write(null)
      ..writeByte(4)
      ..write(null)
      ..writeByte(5)
      ..write(null)
      ..writeByte(6)
      ..write(true)
      ..writeByte(7)
      ..write(obj.language)
      ..writeByte(8)
      ..write('default');
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is _LegacyStringFieldProfileAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}

void main() {
  test('production adapters have distinct IDs', () {
    final ids = <int>[];
    visitHiveAdapters(<T>(TypeAdapter<T> adapter) => ids.add(adapter.typeId));
    expect(ids.toSet(), hasLength(ids.length));
    expect(ids, containsAll([5, 10, 30, 45, 46]));
  });
  test('old type 30 recaps are rewritten with ID 45', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() async {
      await Hive.close();
      Hive.resetAdapters();
      await dir.delete(recursive: true);
    });
    Hive.init(dir.path);
    Hive.registerAdapter(_OldRecap());
    final box = await Hive.openBox<LessonRecapModel>('lesson_recaps');
    await box.put(
      'id',
      LessonRecapModel.fromJson({
        'id': 'id',
        'sessionId': 's',
        'studentId': 'st',
        'subjectId': 'su',
        'topicId': 't',
        'topicTitle': 'title',
        'generatedAt': DateTime.now().toIso8601String(),
      }),
    );
    await Hive.close();
    Hive.resetAdapters();
    await HiveInitializer.initialize();
    await Hive.close();
    Hive.resetAdapters();
    Hive.registerAdapter(LessonRecapAdapter());
    expect(
      (await HiveInitializer.box<LessonRecapModel>(
        'lesson_recaps',
      )).get('id')?.topicTitle,
      'title',
    );
  });

  test(
    'legacy type-5 profile/pending and String field-8 frames survive upgrade',
    () async {
      final dir = await Directory.systemTemp.createTemp();
      addTearDown(() async {
        await Hive.close();
        Hive.resetAdapters();
        await dir.delete(recursive: true);
      });
      Hive.init(dir.path);
      Hive.registerAdapter(_LegacyProfileDataAdapter());
      Hive.registerAdapter(_LegacyStringFieldProfileAdapter());

      final profiles = await Hive.openBox<dynamic>(HiveBoxNames.profile);
      await profiles.put(
        'p1',
        const _FakeProfileData(
          id: 'p1',
          name: 'Legacy User',
          studentId: 'stu-1',
          preferredStudyTime: 'Morning',
          notificationsEnabled: false,
          language: 'es',
        ),
      );
      await profiles.put('current_profile', 'p1');
      await profiles.put(
        'p2',
        const _FakeStringFieldProfile(
          id: 'p2',
          name: 'String Prefs',
          language: 'fr',
        ),
      );
      await Hive.close();
      Hive.resetAdapters();
      _restoreInternalDateTimeAdapter();
      Hive.init(dir.path);
      // The two legacy schemas both used typeId 5 (in different app
      // versions), so their frames are written in separate phases.
      Hive.registerAdapter(_OldPendingAction());

      final pending = await Hive.openBox<PendingActionModel>(
        HiveBoxNames.pendingActions,
      );
      await pending.put(
        'pa1',
        PendingActionModel(
          id: 'pa1',
          studentId: 'stu-1',
          actionType: 'reschedule',
          topicTitle: 'Photosynthesis',
          payload: const {'newTime': '12:00'},
          createdAt: DateTime(2026, 1, 2),
          status: 'pending',
        ),
      );
      await Hive.close();
      Hive.resetAdapters();
      _restoreInternalDateTimeAdapter();

      await HiveInitializer.initialize();

      final upgradedProfile = Hive.box<dynamic>(HiveBoxNames.profile).get('p1');
      expect(upgradedProfile, isA<UserProfile>());
      final profile = upgradedProfile as UserProfile;
      expect(profile.name, 'Legacy User');
      expect(profile.studentId, 'stu-1');
      expect(profile.preferredStudyTime, 'Morning');
      expect(profile.notificationsEnabled, isFalse);
      expect(profile.language, 'es');
      expect(profile.accessibilityPrefs, isNull);

      final upgradedStringProfile =
          Hive.box<dynamic>(HiveBoxNames.profile).get('p2') as UserProfile;
      expect(upgradedStringProfile.name, 'String Prefs');
      expect(upgradedStringProfile.language, 'fr');
      expect(upgradedStringProfile.accessibilityPrefs, isNull);

      final upgradedPending = Hive.box<PendingActionModel>(
        HiveBoxNames.pendingActions,
      ).get('pa1');
      expect(upgradedPending, isNotNull);
      expect(upgradedPending!.actionType, 'reschedule');
      expect(upgradedPending.topicTitle, 'Photosynthesis');
      expect(upgradedPending.payload['newTime'], '12:00');
      expect(Hive.box<int>(HiveBoxNames.dbVersion).get('legacy_type5_v1'), 1);

      // Rewriting proof: reopen with only the current adapters. The
      // strict generated profile adapter throws on a leftover String
      // field 8, and no type-5 adapter is registered at all here.
      await Hive.close();
      Hive.resetAdapters();
      _restoreInternalDateTimeAdapter();
      Hive.registerAdapter(UserProfileAdapter());
      Hive.registerAdapter(AccessibilityPreferencesAdapter());
      Hive.registerAdapter(PendingActionModelAdapter());
      final rewrittenProfile =
          (await HiveInitializer.box<dynamic>(HiveBoxNames.profile)).get('p1')
              as UserProfile;
      expect(rewrittenProfile.language, 'es');
      expect(rewrittenProfile.accessibilityPrefs, isNull);
      final rewrittenPending = (await HiveInitializer.box<PendingActionModel>(
        HiveBoxNames.pendingActions,
      )).get('pa1');
      expect(rewrittenPending?.payload['newTime'], '12:00');
    },
  );
}
