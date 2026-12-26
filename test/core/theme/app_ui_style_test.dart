import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/theme/app_ui_style.dart';

void main() {
  test('every style is read back from the key it stores', () {
    for (final style in AppUiStyle.values) {
      expect(AppUiStyle.fromStorage(style.storageKey), style);
    }
  });

  test('stored keys are stable', () {
    expect(AppUiStyle.standard.storageKey, 'standard');
    expect(AppUiStyle.archive1999.storageKey, '1999');
    expect(AppUiStyle.city2077.storageKey, '2077');
  });

  test('unknown, missing and wrongly typed values mean the standard style', () {
    for (final value in <Object?>['neon-2077', '', null, 1999, 2077, true]) {
      expect(AppUiStyle.fromStorage(value), AppUiStyle.standard);
    }
  });
}
