import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/widgets/r99/r99_pane.dart';

const _size = Size(200, 200);
const double _turn = 1700;

Future<Uint8List> _picture(void Function(Canvas) draw) async {
  final recorder = ui.PictureRecorder();
  draw(Canvas(recorder));
  final image = recorder.endRecording().toImageSync(200, 200);
  final data = await image.toByteData();
  image.dispose();
  return data!.buffer.asUint8List();
}

/// How much of the picture is painted, and the height of its middle.
(double, double) _weigh(Uint8List pixels) {
  var all = 0.0, high = 0.0;
  for (var i = 3; i < pixels.length; i += 4) {
    all += pixels[i];
    high += pixels[i] * (i ~/ 4 ~/ 200);
  }
  return (all, all == 0 ? 0 : high / all);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late R99Pane pane;
  late ui.Image view;

  setUp(() {
    pane = R99Pane(brightness: Brightness.dark, size: _size);
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawPaint(Paint()..color = const Color(0xFFFFFFFF));
    view = recorder.endRecording().toImageSync(24, 24);
  });
  tearDown(() {
    pane.dispose();
    view.dispose();
  });

  Future<Uint8List> drops(double ms, {double strength = 1}) => _picture(
    (canvas) => pane.paintDrops(
      canvas,
      _size,
      ms: ms,
      fallen: 1,
      turn: _turn,
      view: view,
      span: 6,
      lamp: _size.center(Offset.zero),
      reach: 80,
      place: (at) => at,
      strength: strength,
    ),
  );

  Future<Uint8List> rain({double travel = 1, double speed = 0}) => _picture(
    (canvas) => pane.paintRain(
      canvas,
      _size,
      travel: travel,
      speed: speed,
      strength: 1,
      lamp: _size.center(Offset.zero),
      reach: 80,
    ),
  );

  test('the glass is dry at first, and the drops come one by one', () async {
    expect(_weigh(await drops(0)).$1, 0);
    final early = _weigh(await drops(300)).$1;
    final late = _weigh(await drops(1100)).$1;
    expect(early, greaterThan(0));
    expect(late, greaterThan(early));
  });

  test('nothing moves on the glass until time turns', () async {
    expect(await drops(1400), await drops(1650));
  });

  test('then the drops run up and leave', () async {
    final (before, _) = _weigh(await drops(1650));
    final (after, _) = _weigh(await drops(_turn + 4000));
    expect(after, lessThan(before / 4));
  });

  test('drops that are gone are not painted', () async {
    expect(_weigh(await drops(1400, strength: 0)).$1, 0);
  });

  test('rain that stops is still there, as points', () async {
    final still = _weigh(await rain()).$1;
    final falling = _weigh(await rain(speed: 1.9)).$1;
    expect(still, greaterThan(0));
    expect(falling, greaterThan(still));
  });

  test('rain goes where its way leads it', () async {
    expect(await rain(travel: 1), isNot(await rain(travel: 1.01)));
    expect(await rain(travel: 1), await rain(travel: 1));
  });
}
