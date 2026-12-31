import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// docs/i18n.md: Spanish addresses the student as *usted*. These words only
/// exist in the informal register, so none of them may reach a UI string.
final _informal = RegExp(
  r'(^|[^\p{L}])(tú|tu|tus|te|ti|contigo|tuy[oa]s?|puedes|quieres|tienes|has|'
  r'estás|eres|necesitas|debes|deseas|prefieres|inténtal[oa]|dime)([^\p{L}]|$)',
  caseSensitive: false,
  unicode: true,
);

/// Instructions to the model, not to the student.
const _modelPrompts = {
  'mentorSystemPrompt',
  'mentorSystemPromptScheduling',
  'lessonSystemPrompt',
  'lessonBuildPrompt',
};

List<String> informalKeys(Map<String, dynamic> arb) => [
      for (final MapEntry(:key, :value) in arb.entries)
        if (!key.startsWith('@') &&
            value is String &&
            !_modelPrompts.contains(key) &&
            _informal.hasMatch(value))
          key,
    ];

void main() {
  test('Spanish UI strings address the student as usted (#4103)', () {
    final arb = jsonDecode(File('lib/l10n/app_es.arb').readAsStringSync())
        as Map<String, dynamic>;

    expect(informalKeys(arb), isEmpty);
  });

  test('the check sees informal words and leaves lookalikes alone', () {
    expect(
      informalKeys({
        'a': '¿Finalizar tu lección?',
        'b': 'Inténtalo de nuevo.',
        'c': '¿Te fue útil?',
        'd': 'Su tutor estudia el texto hasta el final.',
        '@a': {'description': 'tu'},
      }),
      ['a', 'b', 'c'],
    );
  });
}
