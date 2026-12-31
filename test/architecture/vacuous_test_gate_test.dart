import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'logger_convention_guard_test.dart' show codeOnly;

/// Vacuous-test gate: a test that cannot fail for the behaviour in its name
/// silently rots into false coverage. This gate counts the mechanically
/// detectable vacuous patterns per file and compares them against a
/// shrink-only baseline: a file may never carry MORE of a pattern than its
/// baseline entry, while shrinking is always allowed (lower the baseline in
/// the same PR that removes occurrences).
///
/// Counted patterns:
/// - `assertionFreeBlocks`: a `test`/`testWidgets` body with no `expect`,
///   `expectLater`, `fail` or `throwsA` at all.
/// - `guardedAsserts`: an `if` guard on a finder's `evaluate().isNotEmpty` -
///   the assert inside can silently never run (e.g. a Back button that only
///   exists when the screen is pushed).
///
/// Additionally forbidden outright (no baseline): a discarded
/// `tester.takeException();` statement, which hides render/async exceptions.
///
/// The baseline lives in `test/architecture/vacuous_test_baseline.json` and
/// can be regenerated with
/// `UPDATE_BASELINE=1 flutter test test/architecture/vacuous_test_gate_test.dart`.
///
/// Weaker subclasses (assertions that cannot fail, e.g. `isNotNull`-only
/// blocks) are tracked separately (#1718, #1585, #904).
void main() {
  group('vacuous test gate', () {
    final projectRoot = Directory.current.path.replaceAll(r'\', '/');
    final testDir = Directory('$projectRoot/test');
    final baselineFile =
        File('$projectRoot/test/architecture/vacuous_test_baseline.json');

    test('no file adds vacuous test patterns', () {
      final actual = countVacuousPatterns(testDir);

      if (Platform.environment['UPDATE_BASELINE'] == '1') {
        baselineFile.writeAsStringSync(
          '${const JsonEncoder.withIndent('  ').convert(actual.toJson())}\n',
        );
        return;
      }

      final baseline = VacuousCounts.fromJson(
        jsonDecode(baselineFile.readAsStringSync()) as Map<String, dynamic>,
      );

      final violations = <String>[];
      for (final category in VacuousCounts.categories) {
        final expected = baseline.counts[category]!;
        final found = actual.counts[category]!;
        for (final entry in found.entries) {
          final allowed = expected[entry.key] ?? 0;
          if (entry.value > allowed) {
            violations.add(
              '[$category] ${entry.key}: ${entry.value} occurrences '
              '(baseline allows $allowed)',
            );
          }
        }
      }

      final shrunk = <String>[];
      for (final category in VacuousCounts.categories) {
        final expected = baseline.counts[category]!;
        final found = actual.counts[category]!;
        for (final entry in expected.entries) {
          if ((found[entry.key] ?? 0) < entry.value) {
            shrunk.add(
              '[$category] ${entry.key}: baseline ${entry.value} -> '
              '${found[entry.key] ?? 0} (lower the baseline)',
            );
          }
        }
      }

      expect(
        violations,
        isEmpty,
        reason: 'Vacuous tests cannot fail for their names. Give each block '
            'the assertion its name promises, or delete it when the '
            'behaviour is already covered elsewhere. Never raise the '
            'baseline to silence this gate.\n${violations.join('\n')}',
      );
      if (shrunk.isNotEmpty) {
        // Shrinking is allowed (one-way ratchet), but the slack left behind
        // would hide the next new vacuous test, so nag the ratchet down.
        // ignore: avoid_print
        print('Vacuous-test baseline is stale, please lower it:\n'
            '${shrunk.join('\n')}');
      }
    });

    test('a brace line inside a string does not end a block (#4142)', () {
      const source = "  test('a', () {\n"
          "    const json = '''\n"
          '  }\n'
          "''';\n"
          '    expect(json, isNotEmpty);\n'
          '  });\n'
          "  test('b', () {\n"
          "    print('expect(1, 1)');\n"
          '  });\n';
      expect(countAssertionFreeBlocks(source), 1);
    });

    test('no test discards a caught exception', () {
      final offenders = <String>[];
      for (final file in _testFiles(testDir)) {
        final lines = file.readAsLinesSync();
        for (var i = 0; i < lines.length; i++) {
          if (_discardedTakeException.hasMatch(lines[i])) {
            offenders.add('${_relative(file.path)}:${i + 1}: '
                '${lines[i].trim()} - assert it with expect(..., isNull)');
          }
        }
      }
      expect(offenders, isEmpty,
          reason: 'A discarded tester.takeException() hides render and async '
              'errors instead of failing the test.\n${offenders.join('\n')}');
    });
  });
}

/// Per-category occurrence counts, keyed by project-relative file path.
class VacuousCounts {
  static const assertionFreeBlocks = 'assertionFreeBlocks';
  static const guardedAsserts = 'guardedAsserts';
  static const categories = [assertionFreeBlocks, guardedAsserts];

  final Map<String, Map<String, int>> counts;

  VacuousCounts(this.counts);

  Map<String, int> operator [](String category) => counts[category]!;

  Map<String, dynamic> toJson() => {
        for (final category in categories)
          category: Map.fromEntries(
            counts[category]!.entries.toList()
              ..sort((a, b) => a.key.compareTo(b.key)),
          ),
      };

  factory VacuousCounts.fromJson(Map<String, dynamic> json) => VacuousCounts({
        for (final category in categories)
          category: ((json[category] as Map<String, dynamic>?) ?? {})
              .map((key, value) => MapEntry(key, value as int)),
      });
}

// Any test-prefixed call opens a block. Spelled without the literal
// widget-test call the convention script greps for, which would otherwise
// flag this file as mixing unit and widget tests.
final _testStart = RegExp(r'^(\s*)(test\w*)\(');
final _assertion = RegExp(r'\b(expect|expectLater|fail)\s*\(|\bthrowsA\b');
final _guardedAssert = RegExp(r'if\s*\([^{};]*evaluate\(\)\.isNotEmpty');
final _discardedTakeException =
    RegExp(r'^\s*(await\s+)?tester\.takeException\(\);\s*$');

/// Counts the vacuous patterns in every `*_test.dart` under [testDir].
VacuousCounts countVacuousPatterns(Directory testDir) {
  final assertionFree = <String, int>{};
  final guarded = <String, int>{};

  for (final file in _testFiles(testDir)) {
    final relative = _relative(file.path);
    final content = file.readAsStringSync();
    final vacuousBlocks = countAssertionFreeBlocks(content);
    if (vacuousBlocks > 0) assertionFree[relative] = vacuousBlocks;

    final guardedCount = _guardedAssert.allMatches(content).length;
    if (guardedCount > 0) guarded[relative] = guardedCount;
  }

  return VacuousCounts({
    VacuousCounts.assertionFreeBlocks: assertionFree,
    VacuousCounts.guardedAsserts: guarded,
  });
}

/// Test blocks in [content] that assert nothing. Block boundaries and
/// assertions are read from comment- and string-blanked code, so a fixture
/// inside a string neither closes a block nor counts as an assertion (#4142).
int countAssertionFreeBlocks(String content) {
  final raw = content.split('\n');
  final code = codeOnly(content).split('\n');
  var vacuous = 0;
  var index = 0;
  while (index < code.length) {
    final start = _testStart.firstMatch(code[index]);
    if (start == null) {
      index++;
      continue;
    }
    final end = _blockEnd(raw, code, index, start.group(1)!.length);
    final body = code.sublist(index, end + 1).join('\n');
    if (!_assertion.hasMatch(body)) vacuous++;
    index = end + 1;
  }
  return vacuous;
}

List<File> _testFiles(Directory testDir) => testDir
    .listSync(recursive: true)
    .whereType<File>()
    .where((file) => file.path.endsWith('_test.dart'))
    .toList()
  ..sort((a, b) => a.path.compareTo(b.path));

String _relative(String path) => path
    .replaceAll(r'\', '/')
    .replaceFirst(Directory.current.path.replaceAll(r'\', '/'), '')
    .replaceFirst(RegExp(r'^/'), '');

/// Index of the line that closes the block opened at [start].
///
/// A one-line block closes on its own line. Otherwise the callback body is
/// indented deeper than the test/testWidgets line, so the first later
/// line at the same or shallower indentation that starts with `}` (inline
/// callback) or `);` (multi-line invocation) is the close.
int _blockEnd(List<String> raw, List<String> code, int start, int indent) {
  if (code[start].trimRight().endsWith(');')) return start;
  bool closes(String content) =>
      content.startsWith('}') || content.startsWith(');');
  for (var index = start + 1; index < code.length; index++) {
    final line = raw[index];
    final lineIndent = line.length - line.trimLeft().length;
    // Both views must agree, so a brace inside a string never closes.
    if (lineIndent <= indent &&
        closes(line.trimLeft()) &&
        closes(code[index].trimLeft())) {
      return index;
    }
  }
  return start;
}
