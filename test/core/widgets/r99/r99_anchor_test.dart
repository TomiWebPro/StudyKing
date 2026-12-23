import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/widgets/r99/r99_anchor.dart';

void main() {
  /// The numbers of `NAME = vec3(…)` or `NAME = 1.0` in the shader of the town.
  List<double> read(String name) {
    final shader = File('shaders/r99_outside.frag').readAsStringSync();
    final found = RegExp(
      '$name\\s*=\\s*(?:vec\\d\\()?([-\\d., ]+)',
    ).firstMatch(shader);
    expect(found, isNotNull, reason: '$name is not in the shader');
    return [
      for (final number in found!.group(1)!.split(','))
        double.parse(number.trim()),
    ];
  }

  test('the clock is where the shader has it, inside of the window', () {
    // In metres on the wall. The end of its `look` says where that is on the
    // plate.
    final [x, y, radius] = read('DIAL');
    final [left, up] = read('CAMERA');
    final [eye] = read('EYE');
    final near = (eye - 1) / eye;
    const high = 3.9, wide = high * 16 / 9;
    expect(R99Anchor.clock.dx, closeTo((x - left) * near / wide + 0.5, 1e-4));
    expect(
      R99Anchor.clock.dy,
      closeTo(0.5 - (up + (y - up) * near - 1.25) / high, 1e-4),
    );
    expect(R99Anchor.clockRadius, closeTo(radius * near / wide, 1e-4));
    expect(R99Anchor.window.contains(R99Anchor.clock), isTrue);
  });

  test('the bars are in the window, one below the other', () {
    var last = R99Anchor.window.top;
    for (final (from, to) in R99Anchor.bars) {
      expect(from, greaterThan(last));
      expect(to, greaterThan(from));
      last = to;
    }
    expect(last, lessThan(R99Anchor.window.bottom));
    final (left, right) = R99Anchor.mullion;
    expect((left + right) / 2, closeTo(R99Anchor.window.center.dx, 0.002));
    expect(R99Anchor.pane.across, hasLength(R99Anchor.bars.length));
  });
}
