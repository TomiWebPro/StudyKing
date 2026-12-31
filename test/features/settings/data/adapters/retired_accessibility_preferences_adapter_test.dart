import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/features/settings/data/adapters.dart';
import 'package:studyking/features/settings/data/models/user_profile_model.dart';

/// The preferences as older versions wrote them.
class _OldPreferences {
  const _OldPreferences();
}

class _OldPreferencesAdapter extends TypeAdapter<_OldPreferences> {
  @override
  final int typeId = 34;

  @override
  _OldPreferences read(BinaryReader reader) => throw UnimplementedError();

  @override
  void write(BinaryWriter writer, _OldPreferences obj) {
    writer.writeByte(4);
    for (var field = 0; field < 4; field++) {
      writer
        ..writeByte(field)
        ..write(true);
    }
  }
}

/// The nine-field profile record of older versions.
class _OldProfileAdapter extends TypeAdapter<UserProfile> {
  @override
  final int typeId = 10;

  @override
  UserProfile read(BinaryReader reader) => throw UnimplementedError();

  @override
  void write(BinaryWriter writer, UserProfile obj) {
    final fields = [
      obj.id,
      obj.name,
      obj.studentId,
      obj.avatarIcon,
      obj.learningGoal,
      'evening',
      obj.notificationsEnabled,
      obj.language,
      const _OldPreferences(),
    ];
    writer.writeByte(fields.length);
    for (final (index, value) in fields.indexed) {
      writer
        ..writeByte(index)
        ..write(value);
    }
  }
}

void main() {
  late Directory dir;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('retired_preferences_');
    Hive
      ..init(dir.path)
      ..resetAdapters();
  });

  tearDown(() async {
    await Hive.close();
    Hive.resetAdapters();
    await dir.delete(recursive: true);
  });

  test('a profile that still holds the retired fields stays readable (#3953)',
      () async {
    Hive
      ..registerAdapter(_OldPreferencesAdapter())
      ..registerAdapter(_OldProfileAdapter());
    final old = await Hive.openBox<dynamic>('profile');
    await old.put(
      'p1',
      UserProfile(
        id: 'p1',
        name: 'Ada',
        studentId: 's1',
        learningGoal: 'Pass',
        notificationsEnabled: false,
        language: 'de',
      ),
    );
    await old.close();
    Hive.resetAdapters();
    registerSettingsAdapters();

    final box = await Hive.openBox<dynamic>('profile');
    final profile = box.get('p1') as UserProfile;

    expect(profile.toJson(), {
      'id': 'p1',
      'name': 'Ada',
      'studentId': 's1',
      'avatarIcon': null,
      'learningGoal': 'Pass',
      'notificationsEnabled': false,
      'language': 'de',
    });

    // Saved again, the record no longer carries them.
    await box.put('p1', profile);
    await box.compact();
    await box.close();
    final again = await Hive.openBox<dynamic>('profile');
    expect((again.get('p1') as UserProfile).name, 'Ada');
  });
}
