import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/hive_type_ids.dart';

class _AdapterWithId extends TypeAdapter<Object> {
  _AdapterWithId(this.typeId);

  @override
  final int typeId;

  @override
  Object read(BinaryReader reader) => throw UnimplementedError();

  @override
  void write(BinaryWriter writer, Object obj) => throw UnimplementedError();
}

void main() {
  group('validateHiveTypeIds', () {
    test('accepts the adapters the app registers', () {
      expect(validateHiveTypeIds, returnsNormally);
    });

    test('the registered adapters have unique, non-negative ids', () {
      final ids = <int>[];
      visitHiveAdapters(<T>(TypeAdapter<T> adapter) => ids.add(adapter.typeId));

      expect(ids, isNotEmpty);
      expect(ids, everyElement(isNonNegative));
      expect(ids.toSet(), hasLength(ids.length));
    });
  });

  group('checkHiveTypeIds', () {
    test('accepts distinct ids', () {
      expect(
        () => checkHiveTypeIds([for (final id in [0, 1, 2]) _AdapterWithId(id)]),
        returnsNormally,
      );
    });

    test('throws on a seeded duplicate and names the id', () {
      expect(
        () => checkHiveTypeIds([for (final id in [1, 2, 2]) _AdapterWithId(id)]),
        throwsA(isA<StateError>()
            .having((e) => e.message, 'message', contains('Duplicate Hive ID 2'))),
      );
    });

    test('throws on a negative id', () {
      expect(
        () => checkHiveTypeIds([_AdapterWithId(-1)]),
        throwsA(isA<StateError>()
            .having((e) => e.message, 'message', contains('Negative Hive ID -1'))),
      );
    });
  });
}
