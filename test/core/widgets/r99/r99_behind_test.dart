import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/widgets/r99/r99_behind.dart';
import 'package:studyking/core/widgets/r99/r99_room.dart';

/// Has no pictures at all.
class _EmptyBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async =>
      throw FlutterError('There is no $key');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final width = R99Behind.part.width.toInt();
  final height = R99Behind.part.height.toInt();

  Future<ui.Image> plateOf(Brightness brightness) async {
    final data = await rootBundle.load(R99Plate.home.asset(brightness));
    final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
    final image = (await codec.getNextFrame()).image;
    codec.dispose();
    return image;
  }

  Future<Uint8List> pixels(ui.Image image) async =>
      (await image.toByteData())!.buffer.asUint8List();

  for (final brightness in Brightness.values) {
    test(
      'object and room make up the plate again (${brightness.name})',
      () async {
        final behind = (await R99Behind.open(
          rootBundle,
          R99Plate.home,
          brightness,
        ))!;
        final plate = await plateOf(brightness);
        final object = behind.cut(plate);
        expect((behind.room.width, behind.room.height), (width, height));
        expect((object.width, object.height), (width, height));

        final recorder = ui.PictureRecorder();
        Canvas(recorder).drawImage(plate, -R99Behind.part.topLeft, Paint());
        final whole = recorder.endRecording().toImageSync(width, height);
        final all = await pixels(whole);
        final room = await pixels(behind.room), thing = await pixels(object);
        var apart = 0.0, wall = 0, solid = 0;
        for (var i = 0; i < all.length; i += 4) {
          if (thing[i + 3] == 255) {
            solid++;
            // It is the plate itself.
            expect((thing[i] - all[i]).abs(), lessThanOrEqualTo(2));
          } else if (thing[i + 3] == 0) {
            wall++;
            for (var k = 0; k < 3; k++) {
              apart += (room[i + k] - all[i + k]).abs() / 3;
            }
          }
        }
        expect(solid, greaterThan(all.length / 4 * 0.4));
        expect(wall, greaterThan(all.length / 4 * 0.2));
        expect(apart / wall, lessThan(2.5), reason: 'the same wall');

        for (final image in [plate, object, whole]) {
          image.dispose();
        }
        behind.dispose();
      },
    );
  }

  test('without its pictures there is nothing behind the object', () async {
    expect(
      await R99Behind.open(_EmptyBundle(), R99Plate.home, Brightness.dark),
      isNull,
    );
  });
}
