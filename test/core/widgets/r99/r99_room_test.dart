import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/core/widgets/r99/r99_room.dart';

void main() {
  test('every tab has a plate for the night and for the day', () {
    for (final plate in R99Plate.values) {
      for (final brightness in Brightness.values) {
        final file = File(plate.asset(brightness));
        expect(file.existsSync(), isTrue, reason: file.path);
        expect(
          file.lengthSync(),
          lessThan(420 * 1024),
          reason: '${file.path} is shipped to every phone',
        );
      }
    }
  });

  group('the camera', () {
    // Where the plinth stands in a plate.
    double plinth(Rect frame) => frame.left + frame.width * 0.492;

    test('covers the whole page wherever the room is the page', () {
      for (final size in const [
        Size(960, 700),
        Size(1280, 720),
        Size(1440, 900),
        Size(2560, 1080),
      ]) {
        expect(R99Room.fills(size), isTrue, reason: '$size');
        final frame = R99Room.frameIn(size);
        expect(frame.left, lessThanOrEqualTo(0), reason: '$size');
        expect(frame.top, lessThanOrEqualTo(0), reason: '$size');
        expect(frame.right, greaterThanOrEqualTo(size.width), reason: '$size');
        expect(
          frame.bottom,
          greaterThanOrEqualTo(size.height),
          reason: '$size',
        );
      }
    });

    test('keeps the figure in the band on top of a phone', () {
      for (final size in const [
        Size(320, 568),
        Size(375, 800),
        Size(768, 1024),
      ]) {
        expect(R99Room.fills(size), isFalse, reason: '$size');
        final frame = R99Room.frameIn(size);
        expect(frame.left, lessThanOrEqualTo(0), reason: '$size');
        expect(frame.right, greaterThanOrEqualTo(size.width), reason: '$size');
        expect(
          plinth(frame),
          inInclusiveRange(size.width * 0.2, size.width * 0.8),
          reason: '$size',
        );
      }
    });

    test('turns until the figure stands beside a sheet', () {
      const rail = 132.0;
      for (final size in const [
        Size(1240, 720),
        Size(1440, 900),
        Size(1920, 1080),
      ]) {
        final aside = R99Room.asideIn(size, rail);
        expect(aside, inInclusiveRange(320, 460), reason: '$size');
        final frame = R99Room.frameIn(
          size,
          page: R99Page.sheet,
          railWidth: rail,
        );
        expect(plinth(frame), closeTo(rail + aside / 2, 1), reason: '$size');
        expect(frame.bottom, size.height, reason: '$size');
      }
    });

    test('leaves a page the measure of a form as long as it can', () {
      const rail = 132.0;
      double page(double width) =>
          width - rail - R99Room.asideIn(Size(width, 900), rail);
      for (final width in [1340.0, 1366.0, 1440.0, 1480.0]) {
        expect(page(width), ResponsiveUtils.formMaxWidth + 48, reason: '$width');
      }
      expect(page(1240), lessThan(ResponsiveUtils.formMaxWidth));
      expect(page(1920), greaterThan(ResponsiveUtils.formMaxWidth));
    });

    test('steps back until the figure stands above a sheet', () {
      const inset = 40.0;
      for (final (size, rail) in const [
        (Size(360, 640), 0.0),
        (Size(390, 844), 0.0),
        (Size(1100, 700), 132.0),
      ]) {
        final band = R99Room.bandIn(size, rail);
        expect(band, inInclusiveRange(128, 176), reason: '$size');
        final frame = R99Room.frameIn(
          size,
          page: R99Page.sheet,
          railWidth: rail,
          inset: inset,
        );
        expect(
          plinth(frame),
          inInclusiveRange(rail + 90, size.width - 90),
          reason: '$size',
        );
        // From the top of the tallest object to the edge it stands on.
        expect(
          frame.top + frame.height * 0.2,
          greaterThanOrEqualTo(inset),
          reason: '$size',
        );
        expect(
          frame.top + frame.height * 0.62,
          inInclusiveRange(inset + band - 24, inset + band),
          reason: '$size',
        );
      }
    });

    test('shows no figure where the page needs the whole screen', () {
      for (final (size, typing) in const [
        (Size(1440, 500), false),
        (Size(800, 600), false),
        (Size(390, 844), true),
      ]) {
        expect(R99Room.asideIn(size, 0), 0, reason: '$size');
        expect(R99Room.bandIn(size, 0, typing: typing), 0, reason: '$size');
        expect(
          R99Room.frameIn(size, page: R99Page.sheet, typing: typing),
          R99Room.frameIn(size),
        );
      }
      expect(R99Room.asideIn(const Size(1239, 900), 132), 0);
      expect(R99Room.bandIn(const Size(1440, 900), 132), 0);
    });
  });

  test('a glide leaves with its speed and comes to rest', () {
    for (final speed in [-1.5, 0.0, 0.6, 2.0]) {
      final glide = R99Glide(speed);
      expect(glide.transform(0), 0);
      expect(glide.transform(1), 1);
      expect(glide.transform(1e-5) / 1e-5, closeTo(speed, 1e-3));
      expect((1 - glide.transform(1 - 1e-4)) / 1e-4, closeTo(0, 1e-2));
    }
  });

  test('the two palettes are found by brightness', () {
    expect(R99Style.forBrightness(Brightness.dark), R99Style.night);
    expect(R99Style.forBrightness(Brightness.light), R99Style.paperDay);
  });
}
