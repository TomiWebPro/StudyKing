import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/settings/data/models/user_profile_model.dart';

void main() {
  group('UserProfile', () {
    test('creates with required fields', () {
      final profile = UserProfile(id: '1', name: 'Alice');

      expect(profile.id, '1');
      expect(profile.name, 'Alice');
      expect(profile.studentId, isNull);
      expect(profile.avatarIcon, isNull);
      expect(profile.notificationsEnabled, isTrue);
      expect(profile.language, '');
    });

    test('creates with all fields', () {
      final profile = UserProfile(
        id: '2',
        name: 'Bob',
        studentId: 'STU123',
        avatarIcon: 'https://example.com/avatar.png',
        learningGoal: 'Master IB Physics',
        notificationsEnabled: false,
        language: 'es',
      );

      expect(profile.id, '2');
      expect(profile.name, 'Bob');
      expect(profile.studentId, 'STU123');
      expect(profile.avatarIcon, 'https://example.com/avatar.png');
      expect(profile.learningGoal, 'Master IB Physics');
      expect(profile.notificationsEnabled, isFalse);
      expect(profile.language, 'es');
    });

    group('toJson', () {
      test('serializes all fields', () {
        final profile = UserProfile(
          id: '1',
          name: 'Alice',
          studentId: 'STU001',
          avatarIcon: 'https://example.com/avatar.png',
          learningGoal: 'Learn Flutter',
          notificationsEnabled: false,
          language: 'en',
        );

        final json = profile.toJson();

        expect(json['id'], '1');
        expect(json['name'], 'Alice');
        expect(json['studentId'], 'STU001');
        expect(json['avatarIcon'], 'https://example.com/avatar.png');
        expect(json['learningGoal'], 'Learn Flutter');
        expect(json['notificationsEnabled'], isFalse);
        expect(json['language'], 'en');
      });

      test('serializes default values', () {
        final profile = UserProfile(id: '2', name: 'Bob');
        final json = profile.toJson();

        expect(json['notificationsEnabled'], isTrue);
        expect(json['language'], '');
      });
    });

    group('fromJson', () {
      test('deserializes with all fields', () {
        final json = {
          'id': '1',
          'name': 'Alice',
          'studentId': 'STU001',
          'avatarIcon': null,
          'learningGoal': null,
          'preferredStudyTime': null,
          'notificationsEnabled': false,
          'language': 'es',
          'accessibilityPrefs': {'highContrast': true},
        };

        final profile = UserProfile.fromJson(json);

        expect(profile.id, '1');
        expect(profile.name, 'Alice');
        expect(profile.studentId, 'STU001');
        expect(profile.avatarIcon, isNull);
        expect(profile.notificationsEnabled, isFalse);
        expect(profile.language, 'es');
      });

      test('leaves out the retired preferences of an old backup (#3953)', () {
        final json = UserProfile.fromJson({
          'id': '1',
          'name': 'Alice',
          'preferredStudyTime': 'evening',
          'accessibilityPrefs': {'highContrast': true},
        }).toJson();

        expect(json['name'], 'Alice');
        expect(json.containsKey('preferredStudyTime'), isFalse);
        expect(json.containsKey('accessibilityPrefs'), isFalse);
      });

      test('deserializes with missing fields', () {
        final json = {
          'id': '2',
          'name': 'Bob',
        };

        final profile = UserProfile.fromJson(json);

        expect(profile.id, '2');
        expect(profile.name, 'Bob');
        expect(profile.studentId, isNull);
        expect(profile.avatarIcon, isNull);
        expect(profile.notificationsEnabled, isTrue);
        expect(profile.language, '');
      });

      test('deserializes with wrong types', () {
        final json = {
          'id': 123,
          'name': 456,
          'notificationsEnabled': 'yes',
          'language': 789,
          'accessibilityPrefs': null,
        };

        final profile = UserProfile.fromJson(json);

        expect(profile.id, '');
        expect(profile.name, '');
        expect(profile.notificationsEnabled, isTrue);
        expect(profile.language, '');
      });

      test('drops non-string optional fields instead of throwing (#1700)', () {
        final json = {
          'id': '1',
          'name': 'Alice',
          'studentId': 123,
          'avatarIcon': true,
          'learningGoal': ['master physics'],
          'preferredStudyTime': {'time': 'evening'},
        };

        final profile = UserProfile.fromJson(json);

        expect(profile.id, '1');
        expect(profile.name, 'Alice');
        expect(profile.studentId, isNull);
        expect(profile.avatarIcon, isNull);
        expect(profile.learningGoal, isNull);
      });

      test('deserializes empty json', () {
        final json = <String, dynamic>{};
        final profile = UserProfile.fromJson(json);

        expect(profile.id, '');
        expect(profile.name, '');
        expect(profile.studentId, isNull);
        expect(profile.notificationsEnabled, isTrue);
        expect(profile.language, '');
      });
    });

    group('copyWith', () {
      test('creates copy with updated fields', () {
        final original = UserProfile(id: '1', name: 'Alice');
        final copy = original.copyWith(name: 'Alice Updated', language: 'es');

        expect(copy.id, '1');
        expect(copy.name, 'Alice Updated');
        expect(copy.language, 'es');
      });

      test('creates copy preserving original fields', () {
        final original = UserProfile(id: '1', name: 'Alice', studentId: 'STU001');
        final copy = original.copyWith();

        expect(copy.id, original.id);
        expect(copy.name, original.name);
        expect(copy.studentId, original.studentId);
      });

    test('preserves fields when copyWith has no arguments', () {
      final original = UserProfile(
        id: '1',
        name: 'Alice',
        studentId: 'STU001',
        avatarIcon: 'https://example.com/avatar.png',
      );
      final copy = original.copyWith();

      expect(copy.avatarIcon, 'https://example.com/avatar.png');
      expect(copy.studentId, 'STU001');
    });
    });

    group('serialization', () {
      test('toJson/fromJson round-trip preserves all fields', () {
        final original = UserProfile(
          id: 'rt-1',
          name: 'Test User',
          studentId: 'STU-RT-001',
          avatarIcon: 'avatar_icon',
          learningGoal: 'Master Physics',
          notificationsEnabled: false,
          language: 'es',
        );
        final json = original.toJson();
        final restored = UserProfile.fromJson(json);
        expect(restored.id, original.id);
        expect(restored.name, original.name);
        expect(restored.studentId, original.studentId);
        expect(restored.avatarIcon, original.avatarIcon);
        expect(restored.learningGoal, original.learningGoal);
        expect(restored.notificationsEnabled, original.notificationsEnabled);
        expect(restored.language, original.language);
      });

      test('toJson/fromJson round-trip with defaults', () {
        final original = UserProfile(id: 'rt-2', name: 'Minimal');
        final json = original.toJson();
        final restored = UserProfile.fromJson(json);
        expect(restored.notificationsEnabled, isTrue);
        expect(restored.language, '');
        expect(restored.studentId, isNull);
      });
    });
  });
}
