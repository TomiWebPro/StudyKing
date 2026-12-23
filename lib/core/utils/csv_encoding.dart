import 'dart:convert';
import 'dart:typed_data';

/// The UTF-8 byte-order mark (U+FEFF encoded as EF BB BF).
const List<int> utf8ByteOrderMark = <int>[0xEF, 0xBB, 0xBF];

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
