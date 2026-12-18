import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/constants/security_config.dart';

void main() {
  group('SecurityConfig', () {
    test('enforceStartupGuards validates build config', () {
      expect(
        () => SecurityConfig.enforceStartupGuards(),
        returnsNormally,
      );
    });
  });
}
