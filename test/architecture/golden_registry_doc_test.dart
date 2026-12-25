import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Guards that `docs/development/visual-testing.md` describes the screen
/// golden registry exactly as it exists in
/// `test/features/screen_golden_matrix_test.dart` (#3760).
///
/// The doc used to claim 22 registry entries and listed a `review_answers`
/// screen that exists nowhere in `lib/` or `test/`, overstating the visual
/// safety net (vision_next_term.md §1.1). Both files are parsed as text, so
/// the guard also fails when the registry grows without a doc update, or the
/// doc describes an entry that was removed.
void main() {
  group('Screen golden registry documentation (#3760)', () {
    final projectRoot = Directory.current.path.replaceAll(r'\', '/');
    final registrySource = File(
      '$projectRoot/test/features/screen_golden_matrix_test.dart',
    ).readAsStringSync();
    final doc = File(
      '$projectRoot/docs/development/visual-testing.md',
    ).readAsStringSync();

    // The registry list is `screenGoldenEntries`: one `ScreenGoldenEntry(`
    // per entry, each with a `name:` on its own line.
    final entryNames = RegExp(
      r"^    name: '([^']+)',$",
      multiLine: true,
    ).allMatches(registrySource).map((match) => match.group(1)!).toList();
    final entryCount = RegExp(
      r'^  ScreenGoldenEntry\($',
      multiLine: true,
    ).allMatches(registrySource).length;

    // The doc table row `| N top-level screens (registry) |` and the
    // backticked name list in the paragraph that follows it.
    final documentedCount = RegExp(
      r'\| (\d+) top-level screens \(registry\) \|',
    ).firstMatch(doc)?.group(1);
    final registryParagraph = RegExp(
      r'The registry matrix covers every top-level screen[\s\S]*?(?=\n\n)',
    ).firstMatch(doc)?.group(0);
    final documentedNames = registryParagraph == null
        ? const <String>[]
        : RegExp(r'`([^`]+)`')
              .allMatches(registryParagraph)
              .map((match) => match.group(1)!)
              .toList();

    test('registry entries are uniquely named', () {
      expect(entryNames, isNotEmpty);
      expect(entryNames.toSet(), hasLength(entryNames.length));
      expect(
        entryCount,
        entryNames.length,
        reason: 'every ScreenGoldenEntry must carry a name',
      );
    });

    test('the doc table count matches the registry', () {
      expect(
        documentedCount,
        isNotNull,
        reason: 'the registry row is missing from the doc table',
      );
      expect(int.parse(documentedCount!), entryNames.length);
    });

    test('the documented screen list equals the registry names', () {
      expect(registryParagraph, isNotNull);
      expect(documentedNames, hasLength(entryNames.length));
      expect(documentedNames.toSet(), entryNames.toSet());
    });
  });
}
