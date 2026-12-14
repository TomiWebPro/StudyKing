import 'package:flutter_test/flutter_test.dart';

// THROWAWAY: verifies Codecov uploads run even when tests fail. Do not merge.
void main() {
  test('intentional failure for Codecov failcheck', () {
    expect(1 + 1, 3, reason: 'deliberate failure: Codecov uploads must still run');
  });
}
