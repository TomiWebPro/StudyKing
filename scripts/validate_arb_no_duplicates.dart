import 'dart:convert';
import 'dart:io';

/// Validates that ARB files contain no duplicate keys.
/// Returns exit code 1 if duplicates are found.
void main(List<String> args) {
  final paths = args.isNotEmpty
      ? args
      : [
          'lib/l10n/app_en.arb',
          'lib/l10n/app_es.arb',
        ];

  var hadError = false;

  for (final path in paths) {
    final file = File(path);
    if (!file.existsSync()) {
      stderr.writeln('File not found: $path');
      hadError = true;
      continue;
    }

    final keys = countTopLevelKeys(file.readAsStringSync());

    final duplicates = keys.entries.where((e) => e.value > 1).toList();
    if (duplicates.isNotEmpty) {
      stderr.writeln('ERROR: $path contains ${duplicates.length} duplicate key(s):');
      for (final dup in duplicates) {
        stderr.writeln('  "${dup.key}" appears ${dup.value} times');
      }
      hadError = true;
    } else {
      stdout.writeln(
          'OK: $path has no duplicate keys (${keys.length} top-level keys)');
    }
  }

  if (hadError) {
    stderr.writeln('\nDuplicate keys in ARB files cause silent translation '
        'degradation because JSON takes the last value.');
    exitCode = 1;
  }
}

/// Counts every key of the root JSON object in [content], reading the raw
/// text so duplicates are visible (a JSON decoder would silently keep the
/// last value).
///
/// The scan is indentation-agnostic and only counts keys at brace depth 1
/// (the root object), so nested metadata fields such as
/// `"placeholders": {"count": {"type": "int"}}` are never mistaken for ARB
/// keys (#2663). Braces inside string values (e.g. ICU `{count}` placeholders)
/// are ignored because string contents are skipped.
Map<String, int> countTopLevelKeys(String content) {
  final keyPattern = RegExp(r'^\s*"([^"]+)"\s*:');
  final keys = <String, int>{};

  var depth = 0;
  var inString = false;
  var escaped = false;

  for (final line in const LineSplitter().convert(content)) {
    final depthAtLineStart = depth;

    if (depthAtLineStart == 1) {
      final match = keyPattern.firstMatch(line);
      if (match != null) {
        final key = match.group(1)!;
        if (!key.startsWith('@')) {
          keys[key] = (keys[key] ?? 0) + 1;
        }
      }
    }

    for (var i = 0; i < line.length; i++) {
      final char = line[i];
      if (inString) {
        if (escaped) {
          escaped = false;
        } else if (char == r'\') {
          escaped = true;
        } else if (char == '"') {
          inString = false;
        }
      } else if (char == '"') {
        inString = true;
      } else if (char == '{' || char == '[') {
        depth++;
      } else if (char == '}' || char == ']') {
        depth--;
      }
    }
  }

  return keys;
}
