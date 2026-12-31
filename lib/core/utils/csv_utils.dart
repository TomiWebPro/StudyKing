import 'dart:convert';

import 'logger.dart';

final _logger = const Logger('CsvUtils');

/// Splits CSV text into records. A newline inside a quoted cell belongs to the
/// cell (RFC 4180), which is how [csvCell] writes multi-line values.
///
/// A quote left open would swallow the rest of the file, so from that record
/// on every line is returned on its own.
List<String> splitCsvRecords(String content) {
  final records = <String>[];
  var start = 0;
  var quoted = false;
  for (var i = 0; i < content.length; i++) {
    final c = content[i];
    if (quoted) {
      if (c != '"') continue;
      if (i + 1 < content.length && content[i + 1] == '"') {
        i++; // Escaped quote.
      } else {
        quoted = false;
      }
    } else if (c == '"' && (i == start || content[i - 1] == ',')) {
      quoted = true; // Only a quote that opens a cell starts quoting.
    } else if (c == '\n' || c == '\r') {
      records.add(content.substring(start, i));
      if (c == '\r' && i + 1 < content.length && content[i + 1] == '\n') i++;
      start = i + 1;
    }
  }
  if (start < content.length) {
    final rest = content.substring(start);
    records.addAll(quoted ? const LineSplitter().convert(rest) : [rest]);
  }
  return records;
}

/// Shared CSV cell encoder for all CSV exports (CWE-1236 mitigation).
///
/// Every value written to a `.csv` file must go through [csvCell]:
///  1. Neutralize spreadsheet formula injection by prefixing a single quote
///     when the first character is `=`, `+`, `-`, `@`, tab or CR.
///  2. Apply RFC-4180 quoting (wrap in `"..."`, double embedded quotes)
///     when the value contains `,`, `"`, `\n` or `\r`.
///
/// CSV is data, not display: callers must keep invariant English formatting
/// (AGENTS.md i18n convention) and pass already-formatted strings in.
String csvCell(Object? value) {
  var s = value?.toString() ?? '';
  // Apostrophes before the trigger count too, so that [csvUncell] is an exact
  // inverse.
  if (_neutralizable.hasMatch(s)) {
    s = "'$s";
  }
  if (s.contains(RegExp(r'[",\n\r]'))) {
    s = '"${s.replaceAll('"', '""')}"';
  }
  return s;
}

final RegExp _neutralizable = RegExp(r"^'*[=+\-@\t\r]");

/// Removes the apostrophe [csvCell] added to neutralize a formula. For reading
/// back StudyKing's own exports.
String csvUncell(String value) =>
    value.startsWith("'") && _neutralizable.hasMatch(value)
        ? value.substring(1)
        : value;

/// Joins a list into one cell. Falls back to a JSON array when an item
/// contains [separator] (or the text would read as JSON).
String joinCsvList(List<String> items, String separator) =>
    items.any((i) => i.contains(separator) || i.startsWith('['))
        ? jsonEncode(items)
        : items.join(separator);

/// Reads a cell written by [joinCsvList].
List<String> splitCsvList(String cell, String separator) {
  if (cell.startsWith('[')) {
    try {
      final decoded = jsonDecode(cell);
      if (decoded is List && decoded.every((e) => e is String)) {
        return decoded.cast<String>();
      }
    } on FormatException catch (e) {
      _logger.w('CSV list cell is not JSON, splitting it on "$separator"', e);
    }
  }
  return cell.split(separator).where((s) => s.isNotEmpty).toList();
}
