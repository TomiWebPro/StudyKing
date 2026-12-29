import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../features/popup_golden_test.dart' show pages, popupWidgets;
import '../features/responsive_golden_test.dart' show responsiveScreens;

void main() {
  test('every feature screen has responsive visual coverage', () {
    final missing = Directory('lib/features')
        .listSync(recursive: true)
        .whereType<File>()
        .where((file) => file.path.endsWith('_screen.dart'))
        .where((file) {
          final stem = file.uri.pathSegments.last.replaceFirst('.dart', '');
          return !responsiveScreens.containsKey(stem);
        })
        .map((file) => file.path);
    expect(
      missing,
      isEmpty,
      reason:
          'Add a builder and review its phone, landscape and tablet goldens.',
    );
  });

  test('core screens have full-page phone and landscape captures', () {
    final core = Directory('lib/core/widgets')
        .listSync(recursive: true)
        .whereType<File>()
        .where((file) => file.path.endsWith('_screen.dart'))
        .map(
          (file) => file.uri.pathSegments.last.replaceFirst('_screen.dart', ''),
        );
    expect(pages.keys, containsAll([...core, 'startup_error']));
  });

  test('named dialogs and sheets have a foreground golden', () {
    // Match widget declarations, including private dialog implementations.
    // The alternate-theme primitives are containers shared by many screens.
    final names = RegExp(
      r'class\s+(\w+(?:Dialog|Sheet|Notice))\s+extends\s+'
      r'(?:Consumer)?(?:Stateful|Stateless)?Widget\b',
    );
    final covered = {'OnboardingDialog', ...popupWidgets.values};
    final missing = <String>[];
    for (final file in Directory(
      'lib',
    ).listSync(recursive: true).whereType<File>()) {
      if (!file.path.endsWith('.dart')) continue;
      for (final match in names.allMatches(file.readAsStringSync())) {
        final name = match[1]!;
        if (const {'N77Sheet', 'R99Sheet', 'R99Notice'}.contains(name)) {
          continue;
        }
        if (!covered.contains(name)) missing.add('${file.path} ($name)');
      }
    }
    expect(
      missing,
      isEmpty,
      reason:
          'Open the popup in popup_golden_test.dart and register its widget.',
    );
  });
}
