import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/enum_codec.dart';
import 'package:studyking/core/data/enums.dart';

void main() {
  group('generatedByFromRaw', () {
    test('reads an index or a name', () {
      for (final value in GeneratedBy.values) {
        expect(generatedByFromRaw(value.index), value);
        expect(generatedByFromRaw(value.name), value);
      }
    });

    test('falls back to manual for missing or unknown values', () {
      for (final raw in [null, -1, GeneratedBy.values.length, 'nonsense']) {
        expect(generatedByFromRaw(raw), GeneratedBy.manual, reason: '$raw');
      }
    });
  });

  group('validationStatusFromRaw', () {
    test('reads an index or a name', () {
      for (final value in ValidationStatus.values) {
        expect(validationStatusFromRaw(value.index), value);
        expect(validationStatusFromRaw(value.name), value);
      }
    });

    test('never trusts a record without a readable status', () {
      for (final raw in [null, -1, ValidationStatus.values.length, 'x']) {
        expect(
          validationStatusFromRaw(raw),
          ValidationStatus.pending,
          reason: '$raw',
        );
      }
    });
  });
}
