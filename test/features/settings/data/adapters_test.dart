import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:studyking/features/settings/data/adapters.dart';
import 'package:studyking/features/settings/data/models/user_profile_model.dart';

late String _hivePath;

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final dir = await Directory.systemTemp.createTemp('settings_adapters_test_');
    _hivePath = dir.path;
    Hive.init(_hivePath);
  });

  tearDownAll(() async {
    await Hive.deleteFromDisk();
    await Hive.close();
    await Directory(_hivePath).delete(recursive: true);
  });

  test('registerSettingsAdapters registers every settings feature adapter', () {
    registerSettingsAdapters();
    expect(Hive.isAdapterRegistered(4), isTrue, reason: 'SettingsBox');
    expect(Hive.isAdapterRegistered(10), isTrue, reason: 'UserProfile');
    expect(Hive.isAdapterRegistered(34), isTrue,
        reason: 'retired AccessibilityPreferences in old profiles');
  });

  test('registerSettingsAdapters is idempotent', () {
    registerSettingsAdapters();
    registerSettingsAdapters();
    expect(Hive.isAdapterRegistered(4), isTrue);
    expect(Hive.isAdapterRegistered(10), isTrue);
    expect(Hive.isAdapterRegistered(34), isTrue);
  });

  test('a profile box opened after registerSettingsAdapters round-trips',
      () async {
    registerSettingsAdapters();
    final box = await Hive.openBox<UserProfile>('profile');
    final profile = UserProfile(id: 'p1', name: 'Ada');
    await box.put('p1', profile);
    await box.close();

    // Reopening reads the stored record back through the registered adapter;
    // without it Hive throws "unknown typeId: 10" here.
    final reopened = await Hive.openBox<UserProfile>('profile');
    expect(reopened.get('p1')?.name, equals('Ada'));
    await reopened.close();
  });
}
