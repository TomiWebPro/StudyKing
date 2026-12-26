import 'dart:ui' show Brightness;

import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/utils/sun.dart';
import 'package:studyking/core/widgets/n77/n77_hour.dart';

double _bright(N77Tone tone) =>
    0.2126 * tone.$1 + 0.7152 * tone.$2 + 0.0722 * tone.$3;

void main() {
  Sun at(double height, {bool rising = true}) =>
      Sun(height: height, rising: rising);

  const heights = [-60.0, -18.0, -9.0, -3.0, 2.0, 5.0, 16.0, 40.0, 80.0];

  test('night is dark and day is white, wherever the sun is', () {
    for (final height in heights) {
      for (final rising in [true, false]) {
        final sun = at(height, rising: rising);
        final night = N77Hour.of(Brightness.dark, sun);
        final day = N77Hour.of(Brightness.light, sun);
        final reason = 'at $height, rising: $rising';
        expect(night.day, 0, reason: reason);
        expect(day.day, 1, reason: reason);
        expect(_bright(night.top), lessThan(0.1), reason: reason);
        expect(_bright(day.top), greaterThan(0.45), reason: reason);
        expect(_bright(night.even), 0, reason: reason);
        expect(day.lamps, lessThan(night.lamps), reason: reason);
      }
    }
  });

  test('without a place it is late in the evening, or in the morning', () {
    expect(
      N77Hour.of(Brightness.dark),
      N77Hour.of(
        Brightness.dark,
        const Sun(height: -13, rising: false, turn: 38),
      ),
    );
    expect(
      N77Hour.of(Brightness.light),
      N77Hour.of(Brightness.light, const Sun(height: 34, turn: 38)),
    );
  });

  test('the sun comes from the left in the morning and goes to the right', () {
    final (left, high, away) = N77Hour.way(20, -60);
    expect(left, lessThan(0));
    expect(away, lessThan(0), reason: 'it is out there, not in the room');
    expect(left * left + high * high + away * away, closeTo(1, 1e-9));
    expect(N77Hour.way(20, 60).$1, closeTo(-left, 1e-9));
    expect(N77Hour.way(50, 0).$2, greaterThan(high), reason: 'higher at noon');
    expect(N77Hour.way(50, 0).$1, closeTo(0, 1e-9));
    expect(
      N77Hour.way(-10, 60),
      N77Hour.way(0, 60),
      reason: 'never so low that its light goes through the whole room',
    );
  });

  test('light can come from somewhere else, and more of it', () {
    final hour = N77Hour.of(Brightness.light);
    final other = hour.facing((0, 1, 0), window: 2);
    expect(other.from, (0.0, 1.0, 0.0));
    expect(other.window.$1, closeTo(hour.window.$1 * 2, 1e-9));
    expect(other.sun, hour.sun);
    expect(other, isNot(hour));
    expect(hour.facing(hour.from), hour);
  });

  test('the sun goes down in another colour than it came up in', () {
    for (final brightness in Brightness.values) {
      final rising = N77Hour.of(brightness, at(2));
      final setting = N77Hour.of(brightness, at(2, rising: false));
      expect(
        setting.low.$1 / setting.low.$3,
        greaterThan(rising.low.$1 / rising.low.$3),
        reason: 'more red in the evening',
      );
    }
  });

  test('the light never jumps', () {
    for (final brightness in Brightness.values) {
      for (final rising in [true, false]) {
        var before = N77Hour.of(brightness, at(-20, rising: rising));
        for (var height = -19.9; height < 60; height += 0.1) {
          final now = N77Hour.of(brightness, at(height, rising: rising));
          expect(
            (_bright(now.window) - _bright(before.window)).abs(),
            lessThan(0.06),
            reason: 'at $height',
          );
          before = now;
        }
      }
    }
  });

  test('half of the way lies between the two', () {
    final a = N77Hour.of(Brightness.dark), b = N77Hour.of(Brightness.light);
    expect(N77Hour.lerp(a, b, 0), a);
    expect(N77Hour.lerp(a, b, 1), b);
    final half = N77Hour.lerp(a, b, 0.5);
    expect(half.day, 0.5);
    expect(half.low.$2, closeTo((a.low.$2 + b.low.$2) / 2, 1e-9));
    expect(half, isNot(a));
  });
}
