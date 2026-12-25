import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/features/settings/data/models/user_profile_model.dart';
import 'package:studyking/features/settings/services/user_profile_schema_migration.dart';

/// The pre-#2267 adapter: writes only the six original fields and reads the
/// later ones with the unchecked casts that crashed on old records.
class _LegacyUserProfileAdapter extends TypeAdapter<UserProfile> {
  @override
  final int typeId = 10;

  @override
  UserProfile read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return UserProfile(
      id: fields[0] as String,
      name: fields[1] as String,
      studentId: fields[2] as String?,
      notificationsEnabled: fields[6] as bool,
      language: fields[7] as String,
    );
  }

  @override
  void write(BinaryWriter writer, UserProfile obj) {
    writer
      ..writeByte(6)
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
      ..write(obj.preferredStudyTime);
  }
}

/// Reads the post-migration frame with the old force casts: it only succeeds
/// if the backfill actually persisted the new fields.
class _StrictUserProfileAdapter extends TypeAdapter<UserProfile> {
  @override
  final int typeId = 10;

  @override
  UserProfile read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return UserProfile(
      id: fields[0] as String,
      name: fields[1] as String,
      studentId: fields[2] as String?,
      notificationsEnabled: fields[6] as bool,
      language: fields[7] as String,
    );
  }

  @override
  void write(BinaryWriter writer, UserProfile obj) =>
      _LegacyUserProfileAdapter().write(writer, obj);
}

void main() {
  late Directory dir;

  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    dir = await Directory.systemTemp.createTemp('profile_migration_test_');
    Hive.init(dir.path);
  });

  tearDown(() async {
    await Hive.close();
    Hive.resetAdapters();
    await Hive.deleteFromDisk();
    await dir.delete(recursive: true);
  });

  /// Writes one record with the legacy adapter, then swaps in the current
  /// adapter and reopens the box the way a real app upgrade does.
  Future<Box<dynamic>> seedLegacyRecord(
      String key, UserProfile profile) async {
    Hive.registerAdapter(_LegacyUserProfileAdapter());
    final box = await Hive.openBox<dynamic>(HiveBoxNames.profile);
    await box.put(key, profile);
    await box.close();
    Hive.resetAdapters();
    Hive.registerAdapter(UserProfileAdapter());
    return Hive.openBox<dynamic>(HiveBoxNames.profile);
  }

  test('backfills fields missing from an old-format record and round-trips',
      () async {
    final box = await seedLegacyRecord(
      'p1',
      UserProfile(id: 'p1', name: 'Legacy', studentId: 's1'),
    );

    final result = await UserProfileSchemaMigration.backfillMissingFields();
    expect(result.isSuccess, isTrue);

    // Compact drops the superseded legacy frame, then the strict adapter
    // (old unchecked casts) proves the values were persisted, not merely
    // re-derived on read.
    await box.compact();
    await box.close();
    Hive.resetAdapters();
    Hive.registerAdapter(_StrictUserProfileAdapter());
    final reopened = await Hive.openBox<dynamic>(HiveBoxNames.profile);

    final migrated = reopened.get('p1') as UserProfile;
    expect(migrated.id, 'p1');
    expect(migrated.studentId, 's1');
    expect(migrated.notificationsEnabled, isTrue);
    expect(migrated.language, '');
  });
}
