import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/adapters/datetime_codec.dart';

void main() {
  group('DateTimeCodec', () {
    test('UTC value round-trips with isUtc and equality intact (#2416)', () {
      final value = DateTime.utc(2025, 6, 15, 10, 30, 45, 123);

      final restored = DateTimeCodec.decode(
        DateTimeCodec.encode(value),
        isUtc: DateTimeCodec.encodeIsUtc(value),
      );

      expect(restored, value);
      expect(restored.isUtc, isTrue);
      expect(restored.toIso8601String(), value.toIso8601String());
    });

    test('local value round-trips unchanged (#2416)', () {
      final value = DateTime(2025, 6, 15, 10, 30, 45, 123);

      final restored = DateTimeCodec.decode(
        DateTimeCodec.encode(value),
        isUtc: DateTimeCodec.encodeIsUtc(value),
      );

      expect(restored, value);
      expect(restored.isUtc, isFalse);
      expect(restored.millisecondsSinceEpoch, value.millisecondsSinceEpoch);
    });

    test('a UTC value encodes the same instant as its local view', () {
      final utc = DateTime.utc(2025, 6, 15, 10, 30);

      expect(DateTimeCodec.encode(utc), utc.millisecondsSinceEpoch);
      expect(DateTimeCodec.encode(utc.toLocal()), utc.millisecondsSinceEpoch);
    });

    test('legacy frames without a flag decode as local time', () {
      final epoch = DateTime.utc(2025, 6, 15, 10, 30).millisecondsSinceEpoch;

      final restored = DateTimeCodec.decode(epoch);

      expect(restored.isUtc, isFalse);
      expect(restored.millisecondsSinceEpoch, epoch);
    });
  });
}
