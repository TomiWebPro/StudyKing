import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Module-level `Logger` declarations that may stay outside a class, keyed by
/// `lib/relative/path.dart:variableName`, with the reason no class owns them.
///
/// AGENTS.md requires `static final` at class level. A module-level logger is
/// allowed only when its uses are top-level functions/providers (or several
/// top-level entry points) and no single class owns it. This map is a ratchet:
/// a new module-level Logger fails the guard until it is either moved into its
/// owning class or added here with a documented reason. (#1086)
const Map<String, String> allowedModuleLoggers = <String, String>{
  'lib/main.dart:_mainLogger': 'shared by bootstrap and app State classes',
  'lib/core/providers/study_progress_provider.dart:_studyProgressLogger':
      'used by a top-level provider callback only',
  'lib/core/providers/app_providers.dart:_appProvidersLogger':
      'used by top-level provider callbacks only',
  'lib/core/providers/shared_providers.dart:_sharedProvidersLogger':
      'used by top-level provider callbacks only',
  'lib/core/providers/shared_providers.dart:_localeLogger':
      'used by top-level locale resolution',
  'lib/core/utils/csv_utils.dart:_logger':
      'top-level CSV cell helpers; no class owns them',
  'lib/core/data/atomic_box_batch.dart:_logger':
      'used by top-level batch helpers',
  'lib/core/utils/element_wise_decode.dart:_logger':
      'fallback logger for the top-level element-wise decode helpers',
  'lib/core/services/llm_answer_evaluator.dart:_gradingParserLogger':
      'used by the top-level grading response parser',
  'lib/features/focus_mode/providers/focus_mode_providers.dart:_focusModeLogger':
      'used by top-level provider callbacks only',
  'lib/features/subjects/providers/topic_repository_provider.dart:_logger':
      'used by top-level provider callbacks only',
  'lib/features/subjects/providers/subjects_list_provider.dart:_subjectListLogger':
      'used by top-level provider callbacks only',
  'lib/features/planner/providers/adherence_providers.dart:_logger':
      'used by top-level provider callbacks only',
  'lib/features/planner/providers/planner_providers.dart:_logger':
      'used by top-level provider callbacks only',
  'lib/features/planner/providers/syllabus_providers.dart:_logger':
      'used by top-level provider callbacks only',
  'lib/features/dashboard/providers/dashboard_data_providers.dart:_dashboardLogger':
      'used by top-level provider callbacks only',
  'lib/features/teaching/providers/lesson_feedback_providers.dart:_lessonFeedbackLogger':
      'used by top-level provider callbacks only',
};

/// A module-level `Logger` declaration found by [findModuleLoggers].
class ModuleLogger {
  const ModuleLogger(this.line, this.name);

  /// 1-based line number of the declaration.
  final int line;

  /// Declared variable name.
  final String name;

  @override
  String toString() => '$name (line $line)';
}

bool _isIdentifierChar(String char) => RegExp(r'[A-Za-z0-9_$]').hasMatch(char);

/// Blank out comments and string literals while keeping every line break, so
/// brace counting and line numbers stay accurate. Handles nested block
/// comments, raw strings, escaped quotes and multi-line strings.
String codeOnly(String source) {
  final out = StringBuffer();
  var i = 0;
  var blockDepth = 0;
  while (i < source.length) {
    final char = source[i];
    final next = i + 1 < source.length ? source[i + 1] : '';
    if (blockDepth > 0) {
      if (char == '/' && next == '*') {
        blockDepth++;
        out.write('  ');
        i += 2;
      } else if (char == '*' && next == '/') {
        blockDepth--;
        out.write('  ');
        i += 2;
      } else {
        out.write(char == '\n' ? '\n' : ' ');
        i++;
      }
      continue;
    }
    if (char == '/' && next == '/') {
      while (i < source.length && source[i] != '\n') {
        out.write(' ');
        i++;
      }
      continue;
    }
    if (char == '/' && next == '*') {
      blockDepth = 1;
      out.write('  ');
      i += 2;
      continue;
    }
    if (char == "'" || char == '"') {
      final isRaw =
          i > 0 &&
          (source[i - 1] == 'r' || source[i - 1] == 'R') &&
          (i < 2 || !_isIdentifierChar(source[i - 2]));
      final triple = source.startsWith(char * 3, i);
      final quote = triple ? char * 3 : char;
      out.write(' ' * quote.length);
      i += quote.length;
      while (i < source.length) {
        if (!isRaw && source[i] == r'\') {
          out.write(' ');
          if (i + 1 < source.length) {
            out.write(source[i + 1] == '\n' ? '\n' : ' ');
            i += 2;
          } else {
            i++;
          }
          continue;
        }
        if (source.startsWith(quote, i)) {
          out.write(' ' * quote.length);
          i += quote.length;
          break;
        }
        out.write(source[i] == '\n' ? '\n' : ' ');
        i++;
      }
      continue;
    }
    out.write(char);
    i++;
  }
  return out.toString();
}

final RegExp _loggerDeclaration = RegExp(
  r'^\s*(?:(?:final|const|late|var)\s+)?(?:Logger\s+)?(\w+)\s*=\s*'
  r'(?:const\s+)?Logger\s*\(',
);

/// Every `Logger` declaration at brace depth 0 (module level) in [source].
List<ModuleLogger> findModuleLoggers(String source) {
  final found = <ModuleLogger>[];
  var depth = 0;
  final lines = codeOnly(source).split('\n');
  for (var index = 0; index < lines.length; index++) {
    final line = lines[index];
    if (depth == 0) {
      final match = _loggerDeclaration.firstMatch(line);
      if (match != null) {
        found.add(ModuleLogger(index + 1, match.group(1)!));
      }
    }
    for (final unit in line.codeUnits) {
      if (unit == 0x7B) {
        depth++;
      } else if (unit == 0x7D) {
        depth--;
      }
    }
  }
  return found;
}

final RegExp _loggerConstruction = RegExp(r'\bLogger\s*\(');

/// Lines (1-based) of every `Logger(` construction in [source] that is not a
/// declaration: inside a class or function only a `static` field may build
/// one; at module level a declaration is judged by the allowlist above. A
/// declaration may continue over several lines. (#4138)
List<int> findInlineLoggers(String source) {
  final code = codeOnly(source);
  final found = <int>[];
  for (final match in _loggerConstruction.allMatches(code)) {
    final before = code.substring(0, match.start);
    final start = before.lastIndexOf(RegExp(r'[;{}]')) + 1;
    final statement = before.substring(start);
    final depth =
        '{'.allMatches(before).length - '}'.allMatches(before).length;
    final declaration = RegExp(r'=\s*(?:const\s+)?$').hasMatch(statement);
    final isStatic = RegExp(r'\bstatic\b').hasMatch(statement);
    // The class's own constructor, in logger.dart.
    final constructor = RegExp(r'^\s*const\s+$').hasMatch(statement) &&
        code.substring(match.end).trimLeft().startsWith('this.');
    if (constructor || (declaration && (depth == 0 || isStatic))) continue;
    found.add('\n'.allMatches(before).length + 1);
  }
  return found;
}

// Source fixtures for the scanner tests, kept outside the test blocks: the
// fixtures contain brace lines on purpose, which would otherwise end the
// vacuous-gate's heuristic block scan before the test's expect().
//
// Line lists rather than multiline literals: a bare `}` line is exactly what
// the scanner must see.
const _scannerSourceWithNestedHolder =
    "// final _commented = const Logger('Commented');\n"
    "final _top = const Logger('Top');\n"
    'class Holder {\n'
    "  static final _inner = const Logger('Holder');\n"
    '  void run() {\n'
    "    final _local = const Logger('Local');\n"
    "    _local.w('x');\n"
    '  }\n'
    '}\n'
    "final _after = Logger('After');\n";

const _scannerSourceWithBracesInStrings =
    "const _text = '} class Fake {';\n"
    '// }\n'
    "final _top = const Logger('Top');\n"
    'class Real {\n'
    "  static final _inner = const Logger('Real');\n"
    '}\n';

const _scannerSourceWithInlineLoggers =
    'class Holder {\n'
    '  static final Logger _inner =\n'
    "      const Logger('Holder');\n"
    '  void run() {\n'
    "    const Logger('Inline').w('x');\n"
    "    final local = const Logger('Local');\n"
    '  }\n'
    '}\n';

void main() {
  group('module-level Logger guard (#1086)', () {
    test('lib/ has no module-level Logger outside the documented allowlist', () {
      final occurrences = <String, List<int>>{};
      for (final entity in Directory('lib').listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        // Allowlist keys use forward slashes; Windows lists backslashes.
        final path = entity.path.replaceAll(r'\', '/');
        for (final logger in findModuleLoggers(entity.readAsStringSync())) {
          occurrences
              .putIfAbsent('$path:${logger.name}', () => <int>[])
              .add(logger.line);
        }
      }

      final unexpected =
          occurrences.keys
              .where((key) => !allowedModuleLoggers.containsKey(key))
              .toList()
            ..sort();
      expect(
        unexpected,
        isEmpty,
        reason:
            'A module-level Logger is a convention violation (#1086). '
            'Move it into the class that owns it as `static final`, or - only '
            'when top-level code owns it - add an allowlist entry with its '
            'reason. Found: $unexpected',
      );

      final stale =
          allowedModuleLoggers.keys
              .where((key) => !occurrences.containsKey(key))
              .toList()
            ..sort();
      expect(
        stale,
        isEmpty,
        reason:
            'These allowlist entries no longer match a declaration; '
            'prune them so the ratchet stays honest: $stale',
      );
    });

    test('lib/ builds no Logger outside a declaration (#4138)', () {
      final inline = <String>[];
      for (final entity in Directory('lib').listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        final path = entity.path.replaceAll(r'\', '/');
        for (final line in findInlineLoggers(entity.readAsStringSync())) {
          inline.add('$path:$line');
        }
      }
      expect(
        inline,
        isEmpty,
        reason: 'Declare a `static final Logger` on the owning type.',
      );
    });

    test('the scanner flags inline and non-static loggers', () {
      expect(findInlineLoggers(_scannerSourceWithInlineLoggers), [5, 6]);
    });

    test('the scanner flags module-level declarations only', () {
      expect(
        findModuleLoggers(
          _scannerSourceWithNestedHolder,
        ).map((logger) => logger.name),
        <String>['_top', '_after'],
      );
    });

    test('braces inside strings and comments do not hide a declaration', () {
      expect(
        findModuleLoggers(
          _scannerSourceWithBracesInStrings,
        ).map((logger) => logger.name),
        <String>['_top'],
      );
    });
  });
}
