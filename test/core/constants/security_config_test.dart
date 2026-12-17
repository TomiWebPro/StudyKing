import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/constants/security_config.dart';
import 'package:studyking/core/errors/exceptions.dart';

void main() {
  group('SecurityConfig', () {
    test('enforceStartupGuards validates build config', () {
      expect(
        () => SecurityConfig.enforceStartupGuards(),
        returnsNormally,
      );
    });

    test('encryptionKeyOrThrow throws for empty key', () {
      expect(
        () => SecurityConfig.encryptionKeyOrThrow(),
        throwsA(isA<AppException>()),
      );
    });
  });
}
