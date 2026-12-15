import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:studyking/features/settings/data/adapters/user_profile_adapter.dart';
import 'package:studyking/features/settings/data/models/accessibility_preferences.dart';
import 'package:studyking/features/settings/data/models/user_profile_model.dart';

/// A profile frame as written before field 8 became
/// `AccessibilityPreferences`: field 8 held the String
/// `accessibilitySettings` (default `'default'`).
class _LegacyStringProfile {
  final String id;
  final String name;
  final String language;
  const _LegacyStringProfile({
    required this.id,
    required this.name,
    required this.language,
  });
}

class _LegacyStringProfileAdapter extends TypeAdapter<_LegacyStringProfile> {
  @override
  final int typeId = 10;

  @override
  _LegacyStringProfile read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return _LegacyStringProfile(
      id: fields[0] as String,
      name: fields[1] as String,
      language: fields[7] as String,
    );
  }

  @override
  void write(BinaryWriter writer, _LegacyStringProfile obj) {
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
      other is _LegacyStringProfileAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}

void main() {
  group('CompatibleUserProfileAdapter.fromFields', () {
    test('legacy String at field 8 decodes to null prefs, keeps fields', () {
      final profile = CompatibleUserProfileAdapter.fromFields({
        0: 'p1',
        1: 'Legacy User',
        2: 'stu-1',
        3: 'icon',
        4: 'goal',
        5: 'Morning',
        6: false,
        7: 'es',
        8: 'default',
      });

      expect(profile.id, 'p1');
      expect(profile.name, 'Legacy User');
      expect(profile.studentId, 'stu-1');
      expect(profile.language, 'es');
      expect(profile.notificationsEnabled, isFalse);
      expect(profile.accessibilityPrefs, isNull);
    });

    test('AccessibilityPreferences at field 8 is preserved', () {
      final prefs = AccessibilityPreferences(boldText: true);
      final profile = CompatibleUserProfileAdapter.fromFields({
        0: 'p2',
        1: 'Modern User',
        6: true,
        7: 'en',
        8: prefs,
      });

      expect(profile.accessibilityPrefs, same(prefs));
      expect(profile.accessibilityPrefs!.boldText, isTrue);
    });

    test('missing fields fall back to defaults instead of throwing', () {
      final profile = CompatibleUserProfileAdapter.fromFields({});

      expect(profile.id, '');
      expect(profile.name, '');
      expect(profile.notificationsEnabled, isTrue);
      expect(profile.language, '');
      expect(profile.accessibilityPrefs, isNull);
    });
  });

  group('CompatibleUserProfileAdapter (Hive frames)', () {
    late Directory dir;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('user_profile_adapter_');
      Hive.init(dir.path);
    });

    tearDown(() async {
      await Hive.close();
      Hive.resetAdapters();
      await dir.delete(recursive: true);
    });

    test('a legacy String field-8 frame decodes instead of throwing', () async {
      Hive.registerAdapter(_LegacyStringProfileAdapter());
      final legacyBox = await Hive.openBox<dynamic>('legacy_profile');
      await legacyBox.put(
        'p1',
        const _LegacyStringProfile(
          id: 'p1',
          name: 'Legacy User',
          language: 'es',
        ),
      );
      await legacyBox.close();

      Hive.resetAdapters();
      Hive.registerAdapter(CompatibleUserProfileAdapter());
      Hive.registerAdapter(AccessibilityPreferencesAdapter());

      final box = await Hive.openBox<dynamic>('legacy_profile');
      final decoded = box.get('p1');
      expect(decoded, isA<UserProfile>());
      final profile = decoded as UserProfile;
      expect(profile.name, 'Legacy User');
      expect(profile.language, 'es');
      expect(profile.accessibilityPrefs, isNull);
    });

    test(
      'modern frames with prefs round-trip through the compat adapter',
      () async {
        Hive.registerAdapter(CompatibleUserProfileAdapter());
        Hive.registerAdapter(AccessibilityPreferencesAdapter());
        final box = await Hive.openBox<dynamic>('modern_profile');
        await box.put(
          'p2',
          UserProfile(
            id: 'p2',
            name: 'Modern User',
            language: 'fr',
            accessibilityPrefs: AccessibilityPreferences(highContrast: true),
          ),
        );
        await box.close();

        Hive.resetAdapters();
        Hive.registerAdapter(CompatibleUserProfileAdapter());
        Hive.registerAdapter(AccessibilityPreferencesAdapter());

        final reopened = await Hive.openBox<dynamic>('modern_profile');
        final profile = reopened.get('p2') as UserProfile;
        expect(profile.language, 'fr');
        expect(profile.accessibilityPrefs?.highContrast, isTrue);
      },
    );
  });
}
