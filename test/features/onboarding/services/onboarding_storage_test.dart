import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/hive_initializer.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/features/onboarding/services/onboarding_storage.dart';

void main() {
  late InMemoryOnboardingStorage storage;

  setUp(() {
    storage = InMemoryOnboardingStorage();
  });

  group('InMemoryOnboardingStorage', () {
    group('getBool', () {
      test('returns success with defaultValue when key does not exist',
          () async {
        final result = await storage.getBool('missing');
        expect(result.isSuccess, isTrue);
        expect(result.data, isFalse);
      });

      test('returns success with custom defaultValue when key does not exist',
          () async {
        final result =
            await storage.getBool('missing', defaultValue: true);
        expect(result.isSuccess, isTrue);
        expect(result.data, isTrue);
      });

      test('returns stored value after setBool', () async {
        final setResult = await storage.setBool('onboarded', true);
        expect(setResult.isSuccess, isTrue);
        final result = await storage.getBool('onboarded');
        expect(result.isSuccess, isTrue);
        expect(result.data, isTrue);
      });

      test('returns false after setting false', () async {
        await storage.setBool('onboarded', true);
        await storage.setBool('onboarded', false);
        final result = await storage.getBool('onboarded');
        expect(result.isSuccess, isTrue);
        expect(result.data, isFalse);
      });

      test('returns true for multiple keys independently', () async {
        await storage.setBool('a', true);
        await storage.setBool('b', false);
        expect((await storage.getBool('a')).data, isTrue);
        expect((await storage.getBool('b')).data, isFalse);
      });

      test('setBool result carries no error on success', () async {
        final result = await storage.setBool('k', true);
        expect(result.isSuccess, isTrue);
        expect(result.error, isNull);
      });
    });

    group('setBool', () {
      test('returns success after writing', () async {
        final result = await storage.setBool('flag', true);
        expect(result.isSuccess, isTrue);
        expect(result, isA<Result<void>>());
      });

      test('overwrites existing value', () async {
        await storage.setBool('flag', true);
        await storage.setBool('flag', false);
        expect((await storage.getBool('flag')).data, isFalse);
      });

      test('does not affect other keys', () async {
        await storage.setBool('x', true);
        await storage.setBool('y', true);
        expect((await storage.getBool('x')).data, isTrue);
        expect((await storage.getBool('z', defaultValue: false)).data,
            isFalse);
      });

      test('returns Result.success(null) payload', () async {
        final result = await storage.setBool('x', true);
        expect(result.isSuccess, isTrue);
        expect(result.error, isNull);
      });
    });

    group('error handling', () {
      test('getBool with non-boolean stored value returns defaultValue',
          () async {
        storage.store['corrupt'] = 'not_a_bool';
        final result = await storage.getBool('corrupt');
        // Corrupt values degrade to the default but stay a success payload;
        // only unexpected I/O failures become Result.failure.
        expect(result.isSuccess, isTrue);
        expect(result.data, isFalse);
      });

      test('setBool then getBool roundtrip for false value', () async {
        await storage.setBool('feature_flag', false);
        expect((await storage.getBool('feature_flag')).data, isFalse);
      });

      test('multiple false values work correctly', () async {
        await storage.setBool('a', false);
        await storage.setBool('b', false);
        expect((await storage.getBool('a')).data, isFalse);
        expect((await storage.getBool('b')).data, isFalse);
      });
    });
  });

  group('HiveOnboardingStorage', () {
    late Directory tempDir;
    late HiveOnboardingStorage hiveStorage;

    setUpAll(() async {
      tempDir = await Directory.systemTemp.createTemp('sk_onboarding_hive_');
      Hive.init(tempDir.path);
      await HiveInitializer.initialize();
    });

    tearDownAll(() async {
      await Hive.close();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    setUp(() {
      hiveStorage = HiveOnboardingStorage();
    });

    test('setBool then getBool round-trips through the settings box',
        () async {
      final setResult = await hiveStorage.setBool('hive_flag', true);
      expect(setResult.isSuccess, isTrue);
      final getResult = await hiveStorage.getBool('hive_flag');
      expect(getResult.isSuccess, isTrue);
      expect(getResult.data, isTrue);
    });

    test('getBool returns defaultValue for a missing key', () async {
      final result =
          await hiveStorage.getBool('hive_missing', defaultValue: true);
      expect(result.isSuccess, isTrue);
      expect(result.data, isTrue);
    });

    test('getBool returns defaultValue for a non-boolean stored value',
        () async {
      final box = await HiveInitializer.box<dynamic>(HiveBoxNames.settings);
      await box.put('hive_corrupt', 'not_a_bool');
      final result = await hiveStorage.getBool('hive_corrupt');
      expect(result.isSuccess, isTrue);
      expect(result.data, isFalse);
    });
  });
}
