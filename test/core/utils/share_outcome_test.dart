import 'package:flutter_test/flutter_test.dart';
import 'package:share_plus_platform_interface/share_plus_platform_interface.dart';
import 'package:studyking/core/utils/share_outcome.dart';

void main() {
  group('ShareResult.outcome', () {
    test('maps success to shared', () {
      expect(
        const ShareResult('shared', ShareResultStatus.success).outcome,
        ShareOutcome.shared,
      );
    });

    test('maps dismissed to dismissed', () {
      expect(
        const ShareResult('', ShareResultStatus.dismissed).outcome,
        ShareOutcome.dismissed,
      );
    });

    test('maps unavailable to unavailable', () {
      expect(
        ShareResult.unavailable.outcome,
        ShareOutcome.unavailable,
      );
    });
  });
}
