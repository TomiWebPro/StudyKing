import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:hive/src/binary/binary_reader_impl.dart';
import 'package:hive/src/binary/binary_writer_impl.dart';
import 'package:hive/src/registry/type_registry_impl.dart';
import 'package:hive/src/adapters/date_time_adapter.dart';
import 'package:studyking/features/dashboard/data/adapters/badge_adapter.dart';
import 'package:studyking/features/dashboard/data/models/badge_model.dart';
import '../../../../helpers/hive_test_utils.dart';

late String _hivePath;

/// [Hive.resetAdapters] also drops Hive's internal DateTime adapters; the
/// legacy row carries a DateTime, so put them back after each reset.
void _resetAdapters() {
  Hive.resetAdapters();
  Hive.registerAdapter(DateTimeWithTimezoneAdapter());
  Hive.registerAdapter(DateTimeAdapter<DateTimeWithoutTZ>());
}

/// Writes the pre-migration layout: fields 0-7 only, no definition id field.
class _LegacyBadgeAdapter extends TypeAdapter<BadgeModel> {
  @override
  final int typeId = 8;

  @override
  BadgeModel read(BinaryReader reader) => throw UnimplementedError();

  @override
  void write(BinaryWriter writer, BadgeModel obj) {
    writer
      ..writeByte(8)
      ..writeByte(0)
      ..write(obj.id)
      ..writeByte(1)
      ..write(obj.studentId)
      ..writeByte(2)
      ..write(obj.name)
      ..writeByte(3)
      ..write(obj.description)
      ..writeByte(4)
      ..write(obj.iconName)
      ..writeByte(5)
      ..write(obj.category)
      ..writeByte(6)
      ..write(obj.unlockedAt)
      ..writeByte(7)
      ..write(obj.criteria);
  }
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final dir = await Directory.systemTemp.createTemp('badge_adapter_test_');
    _hivePath = dir.path;
    Hive.init(_hivePath);
    Hive.registerAdapter(BadgeModelAdapter());
  });

  tearDownAll(() async {
    await Hive.deleteFromDisk();
    await Hive.close();
    await Directory(_hivePath).delete(recursive: true);
  });

  group('BadgeModelAdapter', () {
    test('typeId is 8', () => expect(BadgeModelAdapter().typeId, 8));

    test('write/read round-trip', () async {
      final box = await Hive.openBox<BadgeModel>('badges_rt');
      final unlocked = DateTime(2026, 7, 23);
      final badge = BadgeModel(
        id: 'b1',
        studentId: 'stu1',
        name: 'First Step',
        description: 'Answered first question',
        iconName: 'emoji_events',
        category: 'milestone',
        unlockedAt: unlocked,
        criteria: {'totalAttempts': 1},
      );
      await box.put('b1', badge);
      final restored = box.get('b1')!;
      expect(restored.id, 'b1');
      expect(restored.name, 'First Step');
      expect(restored.category, 'milestone');
      expect(restored.unlockedAt, unlocked);
      expect(restored.criteria!['totalAttempts'], 1);
      await box.close();
    });

    test('migrates a composite-id row to an explicit definition id', () async {
      _resetAdapters();
      Hive.registerAdapter(_LegacyBadgeAdapter());
      final legacyBox = await Hive.openBox<BadgeModel>('badges_legacy');
      await legacyBox.put(
        'first_attempt_stu1',
        BadgeModel(
          id: 'first_attempt_stu1',
          studentId: 'stu1',
          name: 'First Step',
          description: 'Answered first question',
          unlockedAt: DateTime(2026, 7, 23),
        ),
      );
      await legacyBox.close();

      _resetAdapters();
      Hive.registerAdapter(BadgeModelAdapter());
      final migratedBox = await Hive.openBox<BadgeModel>('badges_legacy');
      final restored = migratedBox.get('first_attempt_stu1')!;
      expect(restored.id, 'first_attempt_stu1');
      expect(restored.definitionId, 'first_attempt');
      await migratedBox.close();
    });

    test('write/read with defaults', () async {
      final box = await Hive.openBox<BadgeModel>('badges_def');
      final badge = BadgeModel(
        id: 'b2',
        studentId: 'stu1',
        name: 'Century',
        description: '100 questions',
      );
      await box.put('b2', badge);
      final restored = box.get('b2')!;
      expect(restored.iconName, 'emoji_events');
      expect(restored.category, 'general');
      expect(restored.criteria, isNull);
      await box.close();
    });

    test('keeps valid criteria when one persisted key is not a string (#1637)',
        () {
      final registry = TypeRegistryImpl()..registerAdapter(BadgeModelAdapter());
      final writer = BinaryWriterImpl(registry);
      writer
        ..writeByte(8)
        ..writeByte(0)
        ..write('b1')
        ..writeByte(1)
        ..write('stu1')
        ..writeByte(2)
        ..write('First Step')
        ..writeByte(3)
        ..write('desc')
        ..writeByte(4)
        ..write('emoji_events')
        ..writeByte(5)
        ..write('milestone')
        ..writeByte(6)
        ..write(null)
        ..writeByte(7)
        // A legacy entry with a non-string key used to make the whole map
        // decode throw on restore.
        ..write(<dynamic, dynamic>{'totalAttempts': 1, 42: 'bad key'});

      final restored = BadgeModelAdapter()
          .read(BinaryReaderImpl(writer.toBytes(), registry));

      expect(restored.criteria, {'totalAttempts': 1});
    });

    test('malformed legacy frame decodes to a usable BadgeModel (#2740)', () {
      final cache = <int, dynamic>{};
      final writer = TestBinaryWriter(cache);
      writer.writeByte(3); // number of fields
      writer.writeByte(0);
      writer.write(42); // wrong-typed id
      writer.writeByte(2);
      writer.write(null); // missing name
      writer.writeByte(7);
      writer.write({1: 'x'}); // non-String criteria key

      final restored = BadgeModelAdapter().read(TestBinaryReader(cache));

      expect(restored.id, '');
      expect(restored.studentId, '');
      expect(restored.name, '');
      expect(restored.description, '');
      expect(restored.iconName, 'emoji_events');
      expect(restored.category, 'general');
      expect(restored.criteria, isNull);
    });

    test('non-Map persisted criteria degrades to null instead of throwing',
        () {
      // #2740/#2821: a legacy or corrupt frame may hold any value in field 7.
      // A raw cast threw TypeError and discarded the whole badge.
      for (final corrupt in <dynamic>[42, 'corrupt']) {
        final cache = <int, dynamic>{};
        final writer = TestBinaryWriter(cache);
        writer.writeByte(3); // number of fields
        writer.writeByte(0);
        writer.write('b1');
        writer.writeByte(2);
        writer.write('First Step');
        writer.writeByte(7);
        writer.write(corrupt);

        final restored = BadgeModelAdapter().read(TestBinaryReader(cache));

        expect(restored.id, 'b1',
            reason: 'corrupt criteria must not discard the badge: $corrupt');
        expect(restored.name, 'First Step');
        expect(restored.criteria, isNull,
            reason: 'non-Map criteria must degrade to null: $corrupt');
      }
    });
  });
}
