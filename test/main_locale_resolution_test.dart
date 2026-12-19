import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/features/settings/data/models/user_profile_model.dart';
import 'package:studyking/features/settings/data/repositories/settings_repository.dart';
import 'package:studyking/main.dart'
    show persistDetectedLanguage, resolveInitialLanguageCode;

/// Settings repository stub returning a controlled [saveProfileData]
/// result and recording the profile it was asked to persist.
class _FakeSettingsRepository extends SettingsRepository {
  _FakeSettingsRepository(this.saveResult);

  final Result<void> saveResult;
  UserProfile? savedProfile;

  @override
  Future<Result<void>> saveProfileData(UserProfile profile) async {
    savedProfile = profile;
    return saveResult;
  }
}

/// Runs [body] while capturing everything the app's [Logger] emits through
/// [debugPrint], so tests can assert on the log level prefix and message.
Future<List<String>> _logsOf(Future<void> Function() body) async {
  final logs = <String>[];
  final original = debugPrint;
  debugPrint = (String? message, {int? wrapWidth}) {
    if (message != null) logs.add(message);
  };
  try {
    await body();
  } finally {
    debugPrint = original;
  }
  return logs;
}

void main() {
  group('resolveInitialLanguageCode (#764)', () {
    test('returning user keeps saved Spanish language', () {
      expect(resolveInitialLanguageCode('es', const Locale('en')), 'es');
    });

    test('returning user keeps saved English language', () {
      expect(resolveInitialLanguageCode('en', const Locale('es')), 'en');
    });

    test('fresh install with unset language detects Spanish device locale', () {
      expect(resolveInitialLanguageCode('', const Locale('es')), 'es');
    });

    test('fresh install with no profile detects Spanish device locale', () {
      expect(resolveInitialLanguageCode(null, const Locale('es')), 'es');
    });

    test('fresh install on English device detects English', () {
      expect(resolveInitialLanguageCode('', const Locale('en')), 'en');
    });

    test('unsupported device locale falls back to English', () {
      expect(resolveInitialLanguageCode('', const Locale('fr')), 'en');
    });

    test('saved language is normalized', () {
      expect(resolveInitialLanguageCode('  ES ', const Locale('en')), 'es');
    });

    test('unsupported saved language falls back to English (#1921)', () {
      expect(resolveInitialLanguageCode('fr', const Locale('es')), 'en');
      expect(resolveInitialLanguageCode('zz', const Locale('es')), 'en');
    });

    test('region variant saved language resolves to its base language (#1921)',
        () {
      expect(resolveInitialLanguageCode('es-MX', const Locale('en')), 'es');
      expect(resolveInitialLanguageCode('es_MX', const Locale('en')), 'es');
      expect(resolveInitialLanguageCode('en-US', const Locale('es')), 'en');
    });
  });

  group('persistDetectedLanguage (#1434)', () {
    test('a successful save is logged at info level', () async {
      final repository = _FakeSettingsRepository(Result<void>.success(null));

      final logs = await _logsOf(
        () => persistDetectedLanguage(
          repository,
          UserProfile(id: 'p1', name: 'Student'),
          'es',
        ),
      );

      expect(repository.savedProfile?.language, 'es');
      expect(
        logs.any((l) => l.contains('[I][App] Auto-saved detected language: es')),
        isTrue,
        reason: 'a successful save must be logged at info level, got $logs',
      );
      expect(logs.any((l) => l.contains('Failed to auto-save')), isFalse);
    });

    test('a failed save logs the error and never claims success', () async {
      final repository = _FakeSettingsRepository(
        Result<void>.failure('disk full'),
      );

      final logs = await _logsOf(
        () => persistDetectedLanguage(
          repository,
          UserProfile(id: 'p1', name: 'Student'),
          'es',
        ),
      );

      expect(
        logs.any(
          (l) => l.contains(
            '[W][App] Failed to auto-save detected language: disk full',
          ),
        ),
        isTrue,
        reason: 'the failure must be logged with its error, got $logs',
      );
      expect(
        logs.any((l) => l.contains('Auto-saved detected language')),
        isFalse,
        reason: 'a failed write must not be announced as saved, got $logs',
      );
    });
  });
}
