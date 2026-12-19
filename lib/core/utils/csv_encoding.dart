import 'dart:convert';
import 'dart:typed_data';

/// The UTF-8 byte-order mark (U+FEFF encoded as EF BB BF).
const List<int> utf8ByteOrderMark = <int>[0xEF, 0xBB, 0xBF];

/// Escapes one field for RFC 4180 CSV.
///
/// Quotes the field (doubling embedded quotes) only when it contains a
/// separator, quote or line break, so values such as ids round-trip
/// verbatim instead of shifting columns (#590). Every CSV exporter must use
/// this one encoder - private copies are free to disagree on `\r` and on
/// which cells get quoted.
String csvCell(Object? value) {
  final text = value?.toString() ?? '';
  if (text.contains(',') ||
      text.contains('"') ||
      text.contains('\n') ||
      text.contains('\r')) {
    return csvQuote(text);
  }
  return text;
}

/// Always-quoted RFC 4180 field with embedded quotes doubled.
String csvQuote(Object? value) =>
    '"${(value?.toString() ?? '').replaceAll('"', '""')}"';

/// Encodes [csv] as UTF-8 with exactly one leading byte-order mark.
///
/// Spreadsheet applications (Excel in particular) decode a BOM-less CSV with
/// the ANSI code page, so every non-ASCII character becomes mojibake. The BOM
/// makes them detect UTF-8 instead (#2406). A BOM already present at the
/// start of [csv] is not doubled.
Uint8List csvBytes(String csv) {
  final content = csv.startsWith('\uFEFF') ? csv.substring(1) : csv;
  return Uint8List.fromList(<int>[
    ...utf8ByteOrderMark,
    ...utf8.encode(content),
  ]);
}
