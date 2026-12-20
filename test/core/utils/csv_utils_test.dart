import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/utils/csv_utils.dart';

/// Minimal RFC-4180 single-row parser (test helper only): splits a CSV row
/// into raw cell strings, honoring `"..."` quoting with `""` escapes.
List<String> parseCsvRow(String row) {
  final cells = <String>[];
  final current = StringBuffer();
  var i = 0;
  while (true) {
    if (i < row.length && row[i] == '"') {
      i++;
      while (i < row.length) {
        if (row[i] == '"') {
          if (i + 1 < row.length && row[i + 1] == '"') {
            current.write('"');
            i += 2;
          } else {
            i++;
            break;
          }
        } else {
          current.write(row[i]);
          i++;
        }
      }
      // Skip to the next delimiter.
      while (i < row.length && row[i] != ',') {
        i++;
      }
    } else {
      while (i < row.length && row[i] != ',') {
        current.write(row[i]);
        i++;
      }
    }
    cells.add(current.toString());
    current.clear();
    if (i >= row.length) break;
    i++; // Skip ','.
  }
  return cells;
}

/// Parses the first CSV record from [text], honoring `"..."` quoting with
/// `""` escapes, including newlines embedded inside quoted cells. Returns
/// the cells and the index just past the record-terminating newline (or the
/// end of [text]).
({List<String> cells, int end}) parseFirstCsvRecord(String text) {
  final cells = <String>[];
  final current = StringBuffer();
  var i = 0;
  while (true) {
    if (i < text.length && text[i] == '"') {
      i++;
      var closed = false;
      while (i < text.length) {
        if (text[i] == '"') {
          if (i + 1 < text.length && text[i + 1] == '"') {
            current.write('"');
            i += 2;
          } else {
            i++;
            closed = true;
            break;
          }
        } else {
          current.write(text[i]);
          i++;
        }
      }
      if (!closed) break;
      if (i < text.length && text[i] == ',') {
        i++;
      }
    } else {
      while (i < text.length && text[i] != ',' && text[i] != '\n') {
        current.write(text[i]);
        i++;
      }
      if (i < text.length && text[i] == ',') {
        i++;
      }
    }
    if (i < text.length && text[i] == '\n') {
      cells.add(current.toString());
      current.clear();
      i++;
      break;
    }
    if (i >= text.length) {
      cells.add(current.toString());
      break;
    }
    cells.add(current.toString());
    current.clear();
  }
  return (cells: cells, end: i);
}

void main() {
  group('csvCell', () {
    test('leaves plain values untouched', () {
      expect(csvCell('hello'), 'hello');
      expect(csvCell(''), '');
      expect(csvCell(null), '');
      expect(csvCell(42), '42');
    });

    test('neutralizes formula prefixes with a single quote', () {
      for (final prefix in ['=', '+', '-', '@']) {
        final value = '${prefix}HYPERLINK("http://evil","x")';
        final cell = csvCell(value);
        // The raw cell must never begin with a formula trigger: the
        // leading quote sits inside (or forms) the cell start.
        expect(RegExp(r"^[=+\-@\t\r]").hasMatch(cell), isFalse,
            reason: 'prefix $prefix');
        // Round-trips to the original text with the leading quote only.
        final parsed = parseCsvRow(cell).single;
        expect(parsed, "'$value");
      }
    });

    test('neutralizes tab and CR prefixes', () {
      expect(RegExp(r'^[\t\r]').hasMatch(csvCell('\tcmd')), isFalse);
      expect(parseCsvRow(csvCell('\tcmd')).single, "'\tcmd");
      final record = parseFirstCsvRecord(csvCell('\r\ncmd'));
      expect(record.cells.single, "'\r\ncmd");
    });

    test('does not prefix safe leading characters', () {
      expect(csvCell('What is 2+2?'), 'What is 2+2?');
      expect(csvCell('  =spaced'), '  =spaced');
      expect(csvCell("'already quoted"), "'already quoted");
    });

    test('doubles embedded quotes and quotes the cell (RFC-4180)', () {
      expect(csvCell('Math "Advanced"'), '"Math ""Advanced"""');
      expect(parseCsvRow(csvCell('Math "Advanced"')).single,
          'Math "Advanced"');
    });

    test('quotes cells containing commas and newlines', () {
      expect(csvCell('a,b'), '"a,b"');
      expect(csvCell('line1\nline2'), '"line1\nline2"');
      expect(parseCsvRow(csvCell('a,b')).single, 'a,b');
    });

    test('neutralized formula with quotes round-trips exactly', () {
      const value = '=cmd|\'/C calc\'!A0';
      final parsed = parseCsvRow(csvCell(value)).single;
      expect(parsed, "'$value");
    });
  });
}
