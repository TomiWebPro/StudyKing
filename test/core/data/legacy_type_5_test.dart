import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:studyking/core/data/hive_type_ids.dart';
import 'package:studyking/features/planner/data/models/pending_action_model.dart';
import 'package:studyking/features/settings/data/models/user_profile_model.dart';

class _LegacyProfile {}

/// The frame early builds wrote for `ProfileData` (typeId 5).
class _LegacyProfileAdapter extends TypeAdapter<_LegacyProfile> {
  @override
  int get typeId => 5;

  @override
  _LegacyProfile read(BinaryReader reader) => throw UnimplementedError();

  @override
  void write(BinaryWriter writer, _LegacyProfile obj) {
    final fields = [
      'p1',
      'Ada',
      'student-1',
      null,
      'pass',
      'evening',
      false,
      'de',
    ];
    writer.writeByte(fields.length);
    for (var i = 0; i < fields.length; i++) {
      writer
        ..writeByte(i)
        ..write(fields[i]);
    }
  }
}

void _registerCurrentAdapters() {
  visitHiveAdapters(<T>(TypeAdapter<T> adapter) {
    Hive.registerAdapter<T>(adapter, override: true);
  });
}

void main() {
  late Directory dir;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('legacy_type_5_');
    Hive.init(dir.path);
  });

  tearDown(() async {
    await Hive.close();
    await dir.delete(recursive: true);
  });

  test('a legacy ProfileData frame reads as a UserProfile (#1803)', () async {
    Hive.registerAdapter(_LegacyProfileAdapter(), override: true);
    final old = await Hive.openBox<dynamic>('profile');
    await old.put('current_profile', 'p1');
    await old.put('p1', _LegacyProfile());
    await old.close();
    _registerCurrentAdapters();

    final box = await Hive.openBox<dynamic>('profile');
    final profile = box.get('p1') as UserProfile;

    expect(profile.name, 'Ada');
    expect(profile.studentId, 'student-1');
    expect(profile.preferredStudyTime, 'evening');
    expect(profile.notificationsEnabled, isFalse);
    expect(profile.language, 'de');

    // Saved again it uses the profile adapter and stays readable.
    await box.put('p1', profile);
    await box.close();
    final reopened = await Hive.openBox<dynamic>('profile');
    expect((reopened.get('p1') as UserProfile).name, 'Ada');
  });

  test('pending actions survive under the shared ID', () async {
    _registerCurrentAdapters();
    final box = await Hive.openBox<PendingActionModel>('pending_actions');
    await box.put(
      'a1',
      PendingActionModel(
        id: 'a1',
        studentId: 'student-1',
        actionType: 'schedule',
        topicTitle: 'Algebra',
        payload: {'minutes': 30},
        createdAt: DateTime.utc(2026, 12, 1),
      ),
    );
    await box.close();

    final action = (await Hive.openBox<PendingActionModel>(
      'pending_actions',
    )).get('a1')!;

    expect(action.topicTitle, 'Algebra');
    expect(action.payload, {'minutes': 30});
  });
}
