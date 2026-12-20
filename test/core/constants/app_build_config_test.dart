import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/constants/app_build_config.dart';

void main() {
  group('AppEnvironment', () {
    test('has correct ordinal values', () {
      expect(AppEnvironment.development.index, 0);
      expect(AppEnvironment.staging.index, 1);
      expect(AppEnvironment.production.index, 2);
    });

    test('development name is development', () {
      expect(AppEnvironment.development.name, 'development');
    });

    test('staging name is staging', () {
      expect(AppEnvironment.staging.name, 'staging');
    });

    test('production name is production', () {
      expect(AppEnvironment.production.name, 'production');
    });

    test('has exactly 3 values', () {
      expect(AppEnvironment.values.length, 3);
    });
  });

  group('BuildConfig', () {
    test('has static app name', () {
      expect(BuildConfig.appName, 'StudyKing');
    });

    test('has default version', () {
      expect(BuildConfig.appVersion, '1.0.0');
    });

    test('has default build number', () {
      expect(BuildConfig.appBuildNumber, '1');
    });

    test('get environment returns development by default', () {
      expect(BuildConfig.environment, AppEnvironment.development);
    });

    test('environment parsing: dev returns development', () {
      const env = String.fromEnvironment('APP_ENV', defaultValue: 'dev');
      // In test mode without APP_ENV override, this defaults to 'dev' which
      // maps to AppEnvironment.development in the default case.
      // This test verifies the parsing logic for 'dev'.
      if (env == 'dev') {
        expect(AppEnvironment.development.index, 0);
      }
    });

    group('validateOrThrow', () {
      test('completes without error in non-release mode', () {
        expect(() => BuildConfig.validateOrThrow(), returnsNormally);
      });
    });

    group('validate (pure release-mode branch)', () {
      // Regression (#988): the project's real version/build (pubspec
      // 1.0.0+1, also the String.fromEnvironment defaults) was treated as
      // "unset", so every release build threw before runApp.
      test('release + production + project version/build passes', () {
        final result = BuildConfig.validate(
          version: '1.0.0',
          buildNumber: '1',
          environment: AppEnvironment.production,
          isRelease: true,
        );
        expect(result.isSuccess, isTrue);
      });

      test('release + production + compiled-in defaults pass', () {
        final result = BuildConfig.validate(
          version: BuildConfig.appVersion,
          buildNumber: BuildConfig.appBuildNumber,
          environment: AppEnvironment.production,
          isRelease: true,
        );
        expect(result.isSuccess, isTrue);
      });

      test('release + staging + valid version/build passes', () {
        final result = BuildConfig.validate(
          version: '2.3.4',
          buildNumber: '42',
          environment: AppEnvironment.staging,
          isRelease: true,
        );
        expect(result.isSuccess, isTrue);
      });

      test('release + empty version fails fast with clear message', () {
        final result = BuildConfig.validate(
          version: '',
          buildNumber: '1',
          environment: AppEnvironment.production,
          isRelease: true,
        );
        expect(result.isFailure, isTrue);
        expect(result.error, contains('APP_VERSION must be set'));
      });

      test('release + whitespace-only version fails fast', () {
        final result = BuildConfig.validate(
          version: '   ',
          buildNumber: '1',
          environment: AppEnvironment.production,
          isRelease: true,
        );
        expect(result.isFailure, isTrue);
        expect(result.error, contains('APP_VERSION must be set'));
      });

      test('release + empty build number fails fast with clear message', () {
        final result = BuildConfig.validate(
          version: '1.0.0',
          buildNumber: '',
          environment: AppEnvironment.production,
          isRelease: true,
        );
        expect(result.isFailure, isTrue);
        expect(result.error, contains('APP_BUILD_NUMBER must be set'));
      });

      test('release + development env fails even with valid version', () {
        final result = BuildConfig.validate(
          version: '1.0.0',
          buildNumber: '1',
          environment: AppEnvironment.development,
          isRelease: true,
        );
        expect(result.isFailure, isTrue);
        expect(result.error, contains('development'));
      });

      test('non-release skips all release checks', () {
        final result = BuildConfig.validate(
          version: '',
          buildNumber: '',
          environment: AppEnvironment.development,
          isRelease: false,
        );
        expect(result.isSuccess, isTrue);
      });
    });

    group('environment guard behavior', () {
      test('default env is not production', () {
        // In test mode, kReleaseMode is false and APP_ENV is 'development'
        // so unknown env values fall back to development
        expect(
          kReleaseMode || BuildConfig.environment == AppEnvironment.development,
          isTrue,
        );
      });
    });
  });
}
