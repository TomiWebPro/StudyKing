// Cuts a TrueType font down to the characters of a text file and keeps its
// weight axis.
//
//   dart run bin/cut.dart <font.ttf> <characters.txt> <out.ttf>
//
// What stays: the outlines, their variation data, the axis and the names. What
// goes: every table that only serves glyphs that are gone, vertical setting or
// layout rules, none of which the interface uses. Without HVAR the widths of
// other weights come from the variation data of the glyphs themselves.
import 'dart:io';
import 'dart:typed_data';

class Out {
  final BytesBuilder _b = BytesBuilder();
  void u16(int v) => _b.add([v >> 8 & 255, v & 255]);
  void u32(int v) => _b.add([v >> 24 & 255, v >> 16 & 255, v >> 8 & 255, v & 255]);
  void all(List<int> v) => _b.add(v);
  void pad(int to) {
    while (_b.length % to != 0) {
      _b.addByte(0);
    }
  }

  int get length => _b.length;
  Uint8List done() => _b.toBytes();
}

void main(List<String> args) {
  final [source, characters, target] = args;
  final file = File(source).readAsBytesSync();
  final d = ByteData.sublistView(file);
  final tables = <String, Uint8List>{
    for (var i = 0; i < d.getUint16(4); i++)
      String.fromCharCodes(file.sublist(12 + i * 16, 16 + i * 16)):
          Uint8List.sublistView(
            file,
            d.getUint32(20 + i * 16),
            d.getUint32(20 + i * 16) + d.getUint32(24 + i * 16),
          ),
  };
  ByteData data(String tag) => ByteData.sublistView(tables[tag]!);

  final glyphOf = _characterMap(data('cmap'));
  final wanted =
      File(characters)
          .readAsStringSync()
          .runes
          .where((c) => c > 32 && glyphOf.containsKey(c))
          .toSet()
          .toList()
        ..sort();

  // The outlines, with the parts a composed glyph is made of.
  final loca = data('loca'), long = data('head').getInt16(50) == 1;
  int at(int glyph) =>
      long ? loca.getUint32(glyph * 4) : loca.getUint16(glyph * 2) * 2;
  Uint8List outline(int glyph) =>
      Uint8List.sublistView(tables['glyf']!, at(glyph), at(glyph + 1));
  final glyphs = <int>[0, for (final c in wanted) glyphOf[c]!].toSet().toList();
  for (var i = 0; i < glyphs.length; i++) {
    _parts(outline(glyphs[i]), (part, _) {
      if (!glyphs.contains(part)) glyphs.add(part);
    });
  }
  final place = {for (final (i, g) in glyphs.indexed) g: i};

  final glyf = Out(), newLoca = Out(), hmtx = Out();
  final wide = data('hhea').getUint16(34), metrics = data('hmtx');
  for (final g in glyphs) {
    newLoca.u32(glyf.length);
    final shape = Uint8List.fromList(outline(g));
    _parts(shape, (part, offset) {
      ByteData.sublistView(shape).setUint16(offset, place[part]!);
    });
    glyf
      ..all(shape)
      ..pad(4);
    hmtx
      ..u16(metrics.getUint16((g < wide ? g : wide - 1) * 4))
      ..u16(
        g < wide
            ? metrics.getUint16(g * 4 + 2)
            : metrics.getUint16(wide * 4 + (g - wide) * 2),
      );
  }
  newLoca.u32(glyf.length);

  tables
    ..removeWhere(
      (tag, _) => !const {
        'OS/2', 'avar', 'cmap', 'fvar', 'gasp', 'glyf', 'gvar', 'head', //
        'hhea', 'hmtx', 'loca', 'maxp', 'name', 'post',
      }.contains(tag),
    )
    ..['glyf'] = glyf.done()
    ..['loca'] = newLoca.done()
    ..['hmtx'] = hmtx.done()
    ..['cmap'] = _writeCharacterMap({
      for (final c in wanted) c: place[glyphOf[c]!]!,
    })
    ..['gvar'] = _variations(tables['gvar']!, glyphs)
    ..['head'] = _with('head', tables, (t) => t..setInt16(50, 1)..setUint32(8, 0))
    ..['hhea'] = _with('hhea', tables, (t) => t..setUint16(34, glyphs.length))
    ..['maxp'] = _with('maxp', tables, (t) => t..setUint16(4, glyphs.length));

  final font = _join(tables);
  File(target).writeAsBytesSync(font);
  stdout.writeln(
    '${wanted.length} characters, ${glyphs.length} glyphs, '
    '${font.length ~/ 1024} KB',
  );
}

Uint8List _with(
  String tag,
  Map<String, Uint8List> tables,
  void Function(ByteData) change,
) {
  final copy = Uint8List.fromList(tables[tag]!);
  change(ByteData.sublistView(copy));
  return copy;
}

/// Calls [use] with the number of every glyph [shape] is made of, and where
/// in [shape] that number stands.
void _parts(Uint8List shape, void Function(int glyph, int offset) use) {
  if (shape.isEmpty) return;
  final d = ByteData.sublistView(shape);
  if (d.getInt16(0) >= 0) return;
  for (var o = 10; ; ) {
    final flags = d.getUint16(o);
    use(d.getUint16(o + 2), o + 2);
    o += 4 + (flags & 1 != 0 ? 4 : 2);
    if (flags & 0x8 != 0) o += 2;
    if (flags & 0x40 != 0) o += 4;
    if (flags & 0x80 != 0) o += 8;
    if (flags & 0x20 == 0) return;
  }
}

Map<int, int> _characterMap(ByteData d) {
  final out = <int, int>{};
  for (var i = 0; i < d.getUint16(2); i++) {
    final s = d.getUint32(8 + i * 8);
    if (d.getUint16(s) != 12) continue;
    for (var k = 0; k < d.getUint32(s + 12); k++) {
      final g = s + 16 + k * 12, first = d.getUint32(g);
      for (var c = first; c <= d.getUint32(g + 4); c++) {
        out[c] = d.getUint32(g + 8) + c - first;
      }
    }
  }
  if (out.isEmpty) throw const FormatException('no full character map');
  return out;
}

Uint8List _writeCharacterMap(Map<int, int> map) {
  final groups = <(int, int, int)>[];
  for (final c in map.keys.toList()..sort()) {
    final g = map[c]!;
    if (groups.isNotEmpty) {
      final (first, last, start) = groups.last;
      if (c == last + 1 && g == start + c - first) {
        groups.last = (first, c, start);
        continue;
      }
    }
    groups.add((c, c, g));
  }
  final out = Out()
    ..u16(0)
    ..u16(2)
    // Unicode and Windows, both pointing at the one table.
    ..u16(0)
    ..u16(4)
    ..u32(20)
    ..u16(3)
    ..u16(10)
    ..u32(20)
    ..u16(12)
    ..u16(0)
    ..u32(16 + groups.length * 12)
    ..u32(0)
    ..u32(groups.length);
  for (final (first, last, start) in groups) {
    out
      ..u32(first)
      ..u32(last)
      ..u32(start);
  }
  return out.done();
}

Uint8List _variations(Uint8List table, List<int> glyphs) {
  final d = ByteData.sublistView(table);
  final axes = d.getUint16(4), shared = d.getUint16(6);
  final sharedAt = d.getUint32(8), base = d.getUint32(16);
  final long = d.getUint16(14) & 1 == 1;
  int at(int g) => long ? d.getUint32(20 + g * 4) : d.getUint16(20 + g * 2) * 2;

  final body = Out(), offsets = Out();
  for (final g in glyphs) {
    offsets.u32(body.length);
    body
      ..all(Uint8List.sublistView(table, base + at(g), base + at(g + 1)))
      ..pad(4);
  }
  offsets.u32(body.length);
  final tuples = shared * axes * 2, start = 20 + offsets.length;
  return (Out()
        ..u32(0x10000)
        ..u16(axes)
        ..u16(shared)
        ..u32(start)
        ..u16(glyphs.length)
        ..u16(1)
        ..u32(start + tuples)
        ..all(offsets.done())
        ..all(Uint8List.sublistView(table, sharedAt, sharedAt + tuples))
        ..all(body.done()))
      .done();
}

int _sum(Uint8List bytes) {
  final padded = Uint8List((bytes.length + 3) & ~3)..setAll(0, bytes);
  final d = ByteData.sublistView(padded);
  var s = 0;
  for (var i = 0; i < padded.length; i += 4) {
    s = (s + d.getUint32(i)) & 0xffffffff;
  }
  return s;
}

Uint8List _join(Map<String, Uint8List> tables) {
  final tags = tables.keys.toList()..sort();
  var power = 1, steps = 0;
  while (power * 2 <= tags.length) {
    power *= 2;
    steps++;
  }
  final head = Out()
    ..u32(0x10000)
    ..u16(tags.length)
    ..u16(power * 16)
    ..u16(steps)
    ..u16((tags.length - power) * 16);
  final body = Out(), start = 12 + tags.length * 16;
  var headAt = 0;
  for (final tag in tags) {
    if (tag == 'head') headAt = start + body.length;
    head
      ..all(tag.codeUnits)
      ..u32(_sum(tables[tag]!))
      ..u32(start + body.length)
      ..u32(tables[tag]!.length);
    body
      ..all(tables[tag]!)
      ..pad(4);
  }
  final font = (Out()
        ..all(head.done())
        ..all(body.done()))
      .done();
  ByteData.sublistView(
    font,
  ).setUint32(headAt + 8, (0xB1B0AFBA - _sum(font)) & 0xffffffff);
  return font;
}
