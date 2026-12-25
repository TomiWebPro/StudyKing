import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

void main() {
  test('Spanish answer key labels identify the option (#3424)', () {
    final es = lookupAppLocalizations(const Locale('es'));
    expect(es.markOptionCorrect(2), 'Marcar la opción 2 como correcta');
  });
}
