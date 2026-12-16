import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/features/onboarding/services/onboarding_storage.dart';

void main() {
  late InMemoryOnboardingStorage storage;

  setUp(() {
    storage = InMemoryOnboardingStorage();
  });

  group('InMemoryOnboardingStorage', () {
    group('getBool', () {
      test('returns defaultValue when key does not exist', () async {
        expect((await storage.getBool('missing')).data, isFalse);
      });

      test('returns custom defaultValue when key does not exist', () async {
        expect((await storage.getBool('missing', defaultValue: true)).data, isTrue);
      });

      test('returns stored value after setBool', () async {
        await storage.setBool('onboarded', true);
        expect((await storage.getBool('onboarded')).data, isTrue);
      });

      test('returns false after setting false', () async {
        await storage.setBool('onboarded', true);
        await storage.setBool('onboarded', false);
        expect((await storage.getBool('onboarded')).data, isFalse);
      });

      test('returns true for multiple keys independently', () async {
        await storage.setBool('a', true);
        await storage.setBool('b', false);
        expect((await storage.getBool('a')).data, isTrue);
        expect((await storage.getBool('b')).data, isFalse);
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
        expect((await storage.getBool('z', defaultValue: false)).data, isFalse);
      });
    });

    group('error handling', () {
      test('getBool with non-boolean stored value returns defaultValue', () async {
        storage.store['corrupt'] = 'not_a_bool';
        expect((await storage.getBool('corrupt')).data, isFalse);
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
}
