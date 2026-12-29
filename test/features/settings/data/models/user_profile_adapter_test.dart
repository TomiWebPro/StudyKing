import 'package:flutter_test/flutter_test.dart';
import 'package:hive/src/binary/binary_reader_impl.dart';
import 'package:hive/src/binary/binary_writer_impl.dart';
import 'package:hive/src/registry/type_registry_impl.dart';
import 'package:studyking/core/data/adapters/adapter_decode_utils.dart';
import 'package:studyking/features/settings/data/models/user_profile_model.dart';

void main() {
  final registry = TypeRegistryImpl();

  BinaryReaderImpl readerFor(void Function(BinaryWriterImpl writer) write) {
    final writer = BinaryWriterImpl(registry);
    write(writer);
    return BinaryReaderImpl(writer.toBytes(), registry);
  }

  group('UserProfileAdapter (#2267)', () {
    test('round-trips a current record', () {
      final adapter = UserProfileAdapter();
      final writer = BinaryWriterImpl(registry);
      adapter.write(writer, UserProfile(
        id: 'p1',
        name: 'Ada',
        studentId: 's1',
        notificationsEnabled: false,
        language: 'es',
      ));
      final restored = adapter.read(BinaryReaderImpl(writer.toBytes(), registry));

      expect(restored.id, 'p1');
      expect(restored.name, 'Ada');
      expect(restored.studentId, 's1');
      expect(restored.notificationsEnabled, isFalse);
      expect(restored.language, 'es');
    });

    test('an old-format record decodes with the documented defaults', () {
      final adapter = UserProfileAdapter();
      // Record written before notificationsEnabled (6) and language (7)
      // existed: only fields 0..5 are present.
      final reader = readerFor((w) {
        w.writeByte(6);
        w.writeByte(0);
        w.write('old-1');
        w.writeByte(1);
        w.write('Old Name');
        w.writeByte(2);
        w.write(null);
        w.writeByte(3);
        w.write(null);
        w.writeByte(4);
        w.write(null);
        w.writeByte(5);
        w.write(null);
      });

      final restored = adapter.read(reader);

      expect(restored.id, 'old-1');
      expect(restored.name, 'Old Name');
      expect(restored.notificationsEnabled, isTrue,
          reason: 'documented model default');
      expect(restored.language, '',
          reason: 'documented model default: no language chosen yet');
    });

    test('an old-format record round-trips after re-encoding (migration)',
        () {
      final adapter = UserProfileAdapter();
      final legacy = adapter.read(readerFor((w) {
        w.writeByte(6);
        w.writeByte(0);
        w.write('old-2');
        w.writeByte(1);
        w.write('Legacy');
        w.writeByte(2);
        w.write('student-9');
        w.writeByte(3);
        w.write(null);
        w.writeByte(4);
        w.write(null);
        w.writeByte(5);
        w.write(null);
      }));

      // The versioned backfill re-saves the decoded record, which writes
      // every current field.
      final writer = BinaryWriterImpl(registry);
      adapter.write(writer, legacy);
      final restored = adapter.read(BinaryReaderImpl(writer.toBytes(), registry));

      expect(restored.id, 'old-2');
      expect(restored.studentId, 'student-9');
      expect(restored.notificationsEnabled, isTrue);
      expect(restored.language, '');
    });

    test('a corrupt required field throws instead of producing a profile',
        () {
      final adapter = UserProfileAdapter();
      // id written as an int: no legitimate-looking default may hide it.
      final reader = readerFor((w) {
        w.writeByte(2);
        w.writeByte(0);
        w.write(42);
        w.writeByte(1);
        w.write('Name');
      });

      expect(
        () => adapter.read(reader),
        throwsA(isA<AdapterDecodeException>()),
      );
    });

    test('a corrupt migrated field throws instead of silently defaulting',
        () {
      final adapter = UserProfileAdapter();
      final reader = readerFor((w) {
        w.writeByte(3);
        w.writeByte(0);
        w.write('id');
        w.writeByte(1);
        w.write('Name');
        w.writeByte(6);
        w.write('not-a-bool');
      });

      expect(
        () => adapter.read(reader),
        throwsA(isA<AdapterDecodeException>()),
      );
    });
  });
}
