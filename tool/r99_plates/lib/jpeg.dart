// A JPEG writer for films: about a sixth smaller than the one of the `image`
// package at the same quality, because every frame gets Huffman codes of its
// own, and calmer, because the mean light of a block is kept more exactly.
// Baseline, 4:2:0, so anything can read it.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// The tables of annex K of the standard, at quality 50.
const List<int> _luma = [
  16, 11, 10, 16, 24, 40, 51, 61, //
  12, 12, 14, 19, 26, 58, 60, 55, //
  14, 13, 16, 24, 40, 57, 69, 56, //
  14, 17, 22, 29, 51, 87, 80, 62, //
  18, 22, 37, 56, 68, 109, 103, 77, //
  24, 35, 55, 64, 81, 104, 113, 92, //
  49, 64, 78, 87, 103, 121, 120, 101, //
  72, 92, 95, 98, 112, 100, 103, 99, //
];
const List<int> _chroma = [
  17, 18, 24, 47, 99, 99, 99, 99, //
  18, 21, 26, 66, 99, 99, 99, 99, //
  24, 26, 56, 99, 99, 99, 99, 99, //
  47, 66, 99, 99, 99, 99, 99, 99, //
  99, 99, 99, 99, 99, 99, 99, 99, //
  99, 99, 99, 99, 99, 99, 99, 99, //
  99, 99, 99, 99, 99, 99, 99, 99, //
  99, 99, 99, 99, 99, 99, 99, 99, //
];

/// Place in a block of the n-th number in a file.
final List<int> _zigzag = () {
  final all = [for (var i = 0; i < 64; i++) i];
  int key(int i) {
    final x = i % 8, y = i ~/ 8, d = x + y;
    return d * 8 + (d.isEven ? x : y);
  }

  return all..sort((a, b) => key(a).compareTo(key(b)));
}();

final Float64List _cosines = Float64List.fromList([
  for (var u = 0; u < 8; u++)
    for (var x = 0; x < 8; x++)
      (u == 0 ? math.sqrt(1 / 8) : 0.5) *
          math.cos((2 * x + 1) * u * math.pi / 16),
]);

/// The largest step in which the mean of a block may be stored. A step is
/// eight times as fine as it says, so this is one level of light. With more,
/// the squares of a plain wall jump from frame to frame.
const int _meanStep = 8;

/// A picture taken apart into waves. Taking it apart is the slow part, and
/// from here on it can be written in any quality.
class JpegPicture {
  JpegPicture(img.Image picture)
    : width = picture.width,
      height = picture.height {
    final across = (width + 15) ~/ 16, down = (height + 15) ~/ 16;
    final w = across * 16, h = down * 16;
    final planes = List.generate(3, (_) => Float32List(w * h));
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final p = picture.getPixel(
          math.min(x, width - 1),
          math.min(y, height - 1),
        );
        final r = p.r, g = p.g, b = p.b, i = y * w + x;
        planes[0][i] = 0.299 * r + 0.587 * g + 0.114 * b - 128;
        planes[1][i] = -0.168736 * r - 0.331264 * g + 0.5 * b;
        planes[2][i] = 0.5 * r - 0.418688 * g - 0.081312 * b;
      }
    }
    final half = [
      for (final plane in planes.skip(1))
        Float32List.fromList([
          for (var y = 0; y < h; y += 2)
            for (var x = 0; x < w; x += 2)
              (plane[y * w + x] +
                      plane[y * w + x + 1] +
                      plane[(y + 1) * w + x] +
                      plane[(y + 1) * w + x + 1]) /
                  4,
        ]),
    ];
    for (var my = 0; my < down; my++) {
      for (var mx = 0; mx < across; mx++) {
        for (var k = 0; k < 4; k++) {
          _add(0, planes[0], w, mx * 16 + k % 2 * 8, my * 16 + k ~/ 2 * 8);
        }
        _add(1, half[0], w ~/ 2, mx * 8, my * 8);
        _add(2, half[1], w ~/ 2, mx * 8, my * 8);
      }
    }
  }

  final int width, height;

  /// The blocks in the order of the file, and the plane each belongs to.
  final List<Float32List> _blocks = [];
  final List<int> _planes = [];

  void _add(int plane, Float32List from, int stride, int left, int top) {
    final rows = Float64List(64), out = Float32List(64);
    for (var y = 0; y < 8; y++) {
      final at = (top + y) * stride + left;
      for (var u = 0; u < 8; u++) {
        var sum = 0.0;
        for (var x = 0; x < 8; x++) {
          sum += from[at + x] * _cosines[u * 8 + x];
        }
        rows[y * 8 + u] = sum;
      }
    }
    for (var v = 0; v < 8; v++) {
      for (var u = 0; u < 8; u++) {
        var sum = 0.0;
        for (var y = 0; y < 8; y++) {
          sum += rows[y * 8 + u] * _cosines[v * 8 + y];
        }
        out[v * 8 + u] = sum;
      }
    }
    _blocks.add(out);
    _planes.add(plane);
  }

  static List<int> _steps(List<int> table, int quality) {
    final scale = quality < 50 ? 5000 ~/ quality : 200 - quality * 2;
    return [
      for (final (i, v) in table.indexed)
        math.min(
          ((v * scale + 50) ~/ 100).clamp(1, 255),
          i == 0 ? _meanStep : 255,
        ),
    ];
  }

  Uint8List encode(int quality) {
    final steps = [_steps(_luma, quality), _steps(_chroma, quality)];
    // First what is to be written, as pairs of a symbol and its extra bits,
    // and how often each symbol comes; then the codes; then the file.
    final symbols = <int>[], extras = <int>[], tables = <int>[];
    final counts = List.generate(4, (_) => List.filled(257, 0));
    void put(int table, int symbol, int extra) {
      counts[table][symbol]++;
      tables.add(table);
      symbols.add(symbol);
      extras.add(extra);
    }

    final last = [0, 0, 0];
    final q = Int32List(64);
    for (final (n, block) in _blocks.indexed) {
      final plane = _planes[n], kind = plane == 0 ? 0 : 1, step = steps[kind];
      for (var i = 0; i < 64; i++) {
        final k = _zigzag[i];
        // A fine wave that is hardly there is more often noise than not, and
        // costs as much as one that shows.
        final v = block[k] / step[k];
        q[i] =
            v.abs() <
                (i > 9
                    ? 0.64
                    : i > 2
                    ? 0.56
                    : 0.5)
            ? 0
            : v.round();
      }
      final d = q[0] - last[plane];
      last[plane] = q[0];
      final size = d.abs().bitLength;
      put(kind, size, d < 0 ? d + (1 << size) - 1 : d);
      var zeros = 0;
      for (var i = 1; i < 64; i++) {
        final v = q[i];
        if (v == 0) {
          zeros++;
          continue;
        }
        for (; zeros > 15; zeros -= 16) {
          put(2 + kind, 0xF0, 0);
        }
        final size = v.abs().bitLength;
        put(2 + kind, zeros << 4 | size, v < 0 ? v + (1 << size) - 1 : v);
        zeros = 0;
      }
      if (zeros > 0) put(2 + kind, 0, 0);
    }

    final out = BytesBuilder();
    void part(int marker, List<int> bytes) => out.add([
      0xFF,
      marker,
      (bytes.length + 2) >> 8,
      (bytes.length + 2) & 0xFF,
      ...bytes,
    ]);
    out.add(const [0xFF, 0xD8]);
    part(0xE0, const [0x4A, 0x46, 0x49, 0x46, 0, 1, 1, 0, 0, 1, 0, 1, 0, 0]);
    for (final (i, step) in steps.indexed) {
      part(0xDB, [i, for (final k in _zigzag) step[k]]);
    }
    part(0xC0, [
      8, height >> 8, height & 0xFF, width >> 8, width & 0xFF, 3, //
      1, 0x22, 0, 2, 0x11, 1, 3, 0x11, 1, //
    ]);
    final codes = <List<(int, int)?>>[];
    for (var t = 0; t < 4; t++) {
      final (lengths, order) = _lengthsOf(counts[t]);
      part(0xC4, [(t ~/ 2) << 4 | t % 2, ...lengths, ...order]);
      final code = List<(int, int)?>.filled(256, null);
      var next = 0, at = 0;
      for (var length = 1; length <= 16; length++) {
        for (var i = 0; i < lengths[length - 1]; i++) {
          code[order[at++]] = (next++, length);
        }
        next <<= 1;
      }
      codes.add(code);
    }
    part(0xDA, const [3, 1, 0x00, 2, 0x11, 3, 0x11, 0, 63, 0]);

    var bits = 0, held = 0;
    void write(int value, int length) {
      bits = bits << length | value;
      held += length;
      while (held >= 8) {
        final byte = bits >> (held - 8) & 0xFF;
        out.addByte(byte);
        if (byte == 0xFF) out.addByte(0);
        held -= 8;
      }
      bits &= (1 << held) - 1;
    }

    for (var i = 0; i < symbols.length; i++) {
      final (code, length) = codes[tables[i]][symbols[i]]!;
      write(code, length);
      final size = symbols[i] & 15;
      if (size > 0) write(extras[i], size);
    }
    if (held > 0) write((1 << (8 - held)) - 1, 8 - held);
    out.add(const [0xFF, 0xD9]);
    return out.takeBytes();
  }

  /// How many codes there are of each length up to 16, and the symbols in the
  /// order of their codes: annex K.2 of the standard. [counts] has one place
  /// more than there are symbols, so that no code is all ones.
  static (List<int>, List<int>) _lengthsOf(List<int> counts) {
    final many = [...counts]..[256] = 1;
    final length = List.filled(257, 0), next = List.filled(257, -1);
    while (true) {
      var a = -1, b = -1;
      for (var i = 0; i <= 256; i++) {
        if (many[i] > 0 && (a < 0 || many[i] <= many[a])) a = i;
      }
      for (var i = 0; i <= 256; i++) {
        if (many[i] > 0 && i != a && (b < 0 || many[i] <= many[b])) b = i;
      }
      if (b < 0) break;
      many[a] += many[b];
      many[b] = 0;
      length[a]++;
      while (next[a] >= 0) {
        a = next[a];
        length[a]++;
      }
      next[a] = b;
      length[b]++;
      while (next[b] >= 0) {
        b = next[b];
        length[b]++;
      }
    }
    final of = List.filled(258, 0);
    for (final l in length) {
      if (l > 0) of[l]++;
    }
    for (var i = 257; i > 16; i--) {
      while (of[i] > 0) {
        var j = i - 2;
        while (of[j] == 0) {
          j--;
        }
        of[i] -= 2;
        of[i - 1]++;
        of[j + 1] += 2;
        of[j]--;
      }
    }
    var longest = 16;
    while (of[longest] == 0) {
      longest--;
    }
    of[longest]--;
    return (
      of.sublist(1, 17),
      [
        for (var l = 1; l <= 257; l++)
          for (var i = 0; i < 256; i++)
            if (length[i] == l) i,
      ],
    );
  }
}
