import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/theme/app_ui_style.dart';
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'package:studyking/features/settings/data/models/settings_update.dart';

void main() {
  test('experimental mode is off by default', () {
    final settings = SettingsBox();

    expect(settings.experimentalModeEnabled, isFalse);
    expect(settings.uiStyleEnum, AppUiStyle.standard);
    expect(settings.effectiveUiStyle, AppUiStyle.standard);
  });

  test('a chosen style only takes effect while experimental mode is on', () {
    final settings = SettingsBox(
      uiStyle: AppUiStyle.archive1999.storageKey,
    );
    expect(settings.uiStyleEnum, AppUiStyle.archive1999);
    expect(settings.effectiveUiStyle, AppUiStyle.standard);

    settings.experimentalModeEnabled = true;
    expect(settings.effectiveUiStyle, AppUiStyle.archive1999);
  });

  test('both fields survive the json round trip and copyWith', () {
    final settings = SettingsBox(
      experimentalModeEnabled: true,
      uiStyle: AppUiStyle.archive1999.storageKey,
    );

    final restored = SettingsBox.fromJson(settings.toJson());
    expect(restored.effectiveUiStyle, AppUiStyle.archive1999);

    final copy = restored.copyWith(fontSize: 20);
    expect(copy.effectiveUiStyle, AppUiStyle.archive1999);
    expect(
      copy.copyWith(experimentalModeEnabled: false).effectiveUiStyle,
      AppUiStyle.standard,
    );
  });

  test('json written before the fields existed loads the standard style', () {
    final json = SettingsBox().toJson()
      ..remove('experimentalModeEnabled')
      ..remove('uiStyle');

    final restored = SettingsBox.fromJson(json);
    expect(restored.experimentalModeEnabled, isFalse);
    expect(restored.effectiveUiStyle, AppUiStyle.standard);
  });

  test('an unknown stored style falls back to the standard one', () {
    final json = SettingsBox(experimentalModeEnabled: true).toJson()
      ..['uiStyle'] = 'removed-in-a-later-build';

    expect(
      SettingsBox.fromJson(json).effectiveUiStyle,
      AppUiStyle.standard,
    );
  });

  test('an update carries only the fields that were set', () {
    final update = SettingsUpdate(uiStyle: AppUiStyle.archive1999);

    expect(update.uiStyle, AppUiStyle.archive1999);
    expect(update.experimentalModeEnabled, isNull);
    expect(update.toJson()['uiStyle'], '1999');
  });
}
