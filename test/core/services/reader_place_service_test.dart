import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/services/reader_place_service.dart';

void main() {
  test('the place is that of the time zone', () async {
    final found = await ReaderPlaceService(
      timeZone: () async => 'Asia/Shanghai',
    ).find();
    expect(found.isSuccess, isTrue);
    expect(found.data!.longitude, closeTo(121.5, 0.2));
  });

  test('a zone without a town has no place, which is no failure', () async {
    final found = await ReaderPlaceService(timeZone: () async => 'UTC').find();
    expect(found.isSuccess, isTrue);
    expect(found.data, isNull);
  });

  test('a device that does not say its zone is a failure', () async {
    final found = await ReaderPlaceService(
      timeZone: () async => throw StateError('no zone'),
    ).find();
    expect(found.isFailure, isTrue);
  });
}
