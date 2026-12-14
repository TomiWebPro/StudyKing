import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/settings/data/repositories/settings_repository.dart';

void main() {
  group('SettingsRepository null-safety (uninitialized box)', () {
    test('getSettings returns failure instead of throwing', () async {
      final repo = SettingsRepository();
      final result = await repo.getSettings();
      expect(result.isFailure, isTrue);
      expect(result.error, isNotEmpty);
    });

    test('getProvider returns failure instead of throwing', () async {
      final repo = SettingsRepository();
      final result = await repo.getProvider();
      expect(result.isFailure, isTrue);
    });

    test('updateStats returns failure instead of throwing', () async {
      final repo = SettingsRepository();
      final result = await repo.updateStats(sessionCount: 1);
      expect(result.isFailure, isTrue);
    });
  });
}
