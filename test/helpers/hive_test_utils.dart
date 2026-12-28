import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:hive/hive.dart';
import 'package:studyking/core/utils/logger.dart';

class TestBinaryWriter implements BinaryWriter {
  final Map<int, dynamic> _cache;
  int _position = 0;

  TestBinaryWriter(this._cache);

  @override
  void writeByte(int byte) {
    _cache[_position++] = byte;
  }

  @override
  void write<T>(T value, {bool writeTypeId = true}) {
    _cache[_position++] = value;
  }

  @override
  void writeBool(bool value) => _cache[_position++] = value;

  @override
  void writeBoolList(List<bool> list, {bool writeLength = true}) {
    if (writeLength) _cache[_position++] = list.length;
    _cache[_position++] = list;
  }

  @override
  void writeByteList(List<int> bytes, {bool writeLength = true}) {
    if (writeLength) _cache[_position++] = bytes.length;
    _cache[_position++] = bytes;
  }

  @override
  void writeDouble(double value) => _cache[_position++] = value;

  @override
  void writeDoubleList(List<double> list, {bool writeLength = true}) {
    if (writeLength) _cache[_position++] = list.length;
    _cache[_position++] = list;
  }

  @override
  // ignore: experimental_member_use
  void writeHiveList(HiveList list, {bool writeLength = true}) {
    if (writeLength) _cache[_position++] = list.length;
    _cache[_position++] = list;
  }

  @override
  void writeInt(int value) => _cache[_position++] = value;

  @override
  void writeInt32(int value) => _cache[_position++] = value;

  @override
  void writeIntList(List<int> list, {bool writeLength = true}) {
    if (writeLength) _cache[_position++] = list.length;
    _cache[_position++] = list;
  }

  @override
  void writeList(List list, {bool writeLength = true}) {
    if (writeLength) _cache[_position++] = list.length;
    _cache[_position++] = list;
  }

  @override
  void writeMap(Map map, {bool writeLength = true}) {
    if (writeLength) _cache[_position++] = map.length;
    _cache[_position++] = map;
  }

  @override
  void writeString(
    String value, {
    bool writeByteCount = true,
    Converter<String, List<int>> encoder = BinaryWriter.utf8Encoder,
  }) {
    if (writeByteCount) _cache[_position++] = value.length;
    _cache[_position++] = value;
  }

  @override
  void writeStringList(
    List<String> list, {
    bool writeLength = true,
    Converter<String, List<int>> encoder = BinaryWriter.utf8Encoder,
  }) {
    if (writeLength) _cache[_position++] = list.length;
    _cache[_position++] = list;
  }

  @override
  void writeUint32(int value) => _cache[_position++] = value;

  @override
  void writeWord(int value) => _cache[_position++] = value;
}

class TestBinaryReader implements BinaryReader {
  final Map<int, dynamic> _cache;
  int _position = 0;

  TestBinaryReader(this._cache);

  @override
  int get availableBytes => _cache.length - _position;

  @override
  int get usedBytes => _position;

  @override
  int readByte() => _cache[_position++] as int? ?? 0;

  @override
  dynamic read([int? typeId]) => _cache[_position++];

  @override
  void skip(int bytes) => _position += bytes;

  @override
  Uint8List viewBytes(int bytes) {
    final result = _cache[_position] as Uint8List? ?? Uint8List(0);
    _position += bytes;
    return result;
  }

  @override
  Uint8List peekBytes(int bytes) => _cache[_position] as Uint8List? ?? Uint8List(0);

  @override
  int readWord() => _cache[_position++] as int? ?? 0;

  @override
  int readInt32() => _cache[_position++] as int? ?? 0;

  @override
  int readUint32() => _cache[_position++] as int? ?? 0;

  @override
  int readInt() => _cache[_position++] as int? ?? 0;

  @override
  double readDouble() => _cache[_position++] as double? ?? 0.0;

  @override
  bool readBool() => _cache[_position++] as bool? ?? false;

  @override
  String readString([
    int? byteCount,
    Converter<List<int>, String> decoder = BinaryReader.utf8Decoder,
  ]) {
    byteCount ??= _cache[_position++] as int? ?? 0;
    return _cache[_position++] as String? ?? '';
  }

  @override
  Uint8List readByteList([int? length]) {
    length ??= _cache[_position++] as int? ?? 0;
    return _cache[_position++] as Uint8List? ?? Uint8List(0);
  }

  @override
  List<int> readIntList([int? length]) {
    length ??= _cache[_position++] as int? ?? 0;
    return _cache[_position++] as List<int>? ?? [];
  }

  @override
  List<double> readDoubleList([int? length]) {
    length ??= _cache[_position++] as int? ?? 0;
    return _cache[_position++] as List<double>? ?? [];
  }

  @override
  List<bool> readBoolList([int? length]) {
    length ??= _cache[_position++] as int? ?? 0;
    return _cache[_position++] as List<bool>? ?? [];
  }

  @override
  List<String> readStringList([
    int? length,
    Converter<List<int>, String> decoder = BinaryReader.utf8Decoder,
  ]) {
    length ??= _cache[_position++] as int? ?? 0;
    return _cache[_position++] as List<String>? ?? [];
  }

  @override
  List readList([int? length]) {
    length ??= _cache[_position++] as int? ?? 0;
    return _cache[_position++] as List? ?? [];
  }

  @override
  Map readMap([int? length]) {
    length ??= _cache[_position++] as int? ?? 0;
    return _cache[_position++] as Map? ?? {};
  }

  @override
  // ignore: experimental_member_use
  HiveList readHiveList([int? length]) {
    length ??= _cache[_position++] as int? ?? 0;
    throw UnimplementedError('HiveList not supported in test fakes');
  }
}

/// Overwrites the persisted value of [fieldIndex] in a [TestBinaryWriter]
/// cache, so an adapter can be exercised with a corrupt frame.
///
/// Adapter frames written by the hand-written adapters are laid out as
/// `[fieldCount, key0, value0, key1, value1, ...]`, so field `n` sits at
/// positions `1 + 2n` (key) and `2 + 2n` (value). Throws when the layout no
/// longer matches, which keeps the corruption tests honest.
void corruptAdapterField(
  Map<int, dynamic> cache,
  int fieldIndex,
  Object? value,
) {
  final keyPosition = 1 + 2 * fieldIndex;
  if (cache[keyPosition] != fieldIndex) {
    throw StateError(
      'Adapter frame layout changed: expected field $fieldIndex at '
      'position $keyPosition but found ${cache[keyPosition]}.',
    );
  }
  cache[2 + 2 * fieldIndex] = value;
}

/// Reusable Hive test lifecycle helpers.
///
/// Usage in `setUpAll`:
/// ```dart
/// setUpAll(() async {
///   hivePath = await HiveTestHelper.initHive();
/// });
/// ```
///
/// Usage in `tearDownAll`:
/// ```dart
/// tearDownAll(() async {
///   await HiveTestHelper.cleanHive(hivePath);
/// });
/// ```
class HiveTestHelper {
  static final Logger _logger = Logger('HiveTestHelper');
  static final Map<String, Box<dynamic>> _trackedBoxes = <String, Box<dynamic>>{};
  static final List<String> _trackedTempDirs = <String>[];

  /// Initialises Hive with a temporary directory, remembers it and returns
  /// the path.
  ///
  /// Call from `setUpAll` or `setUp`; [tearDownHive] deletes the directory.
  static Future<String> setUpHive() async {
    final path = Directory.systemTemp.createTempSync('hive_test_').path;
    Hive.init(path);
    _trackedTempDirs.add(path);
    return path;
  }

  /// Opens [name] and remembers it so [tearDownHive] closes it.
  static Future<Box<E>> openTrackedBox<E>(String name) async {
    final box = await Hive.openBox<E>(name);
    _trackedBoxes[name] = box;
    return box;
  }

  /// Remembers an already-open [box] so [tearDownHive] closes it.
  static void trackBox(Box<dynamic> box) => _trackedBoxes[box.name] = box;

  /// Closes every tracked box, any remaining open box, and deletes the
  /// temporary directories created by [setUpHive].
  ///
  /// Call from `tearDown` or `tearDownAll`.
  static Future<void> tearDownHive() async {
    for (final box in _trackedBoxes.values.toList()) {
      try {
        await box.close();
      } catch (e, st) {
        _logger.w(
          'Failed to close Hive box "${box.name}" during test teardown',
          e,
          st,
        );
      }
    }
    _trackedBoxes.clear();
    // Boxes opened directly (e.g. by HiveInitializer.initialize()) are not
    // tracked; Hive.close() closes those too.
    try {
      await Hive.close();
    } catch (e, st) {
      _logger.w('Failed to close Hive during test teardown', e, st);
    }
    for (final path in _trackedTempDirs.toList()) {
      try {
        await Directory(path).delete(recursive: true);
      } on PathNotFoundException {
        // Already deleted by the test.
      } catch (e, st) {
        _logger.w(
          'Failed to delete Hive temp dir "$path" during test teardown',
          e,
          st,
        );
      }
    }
    _trackedTempDirs.clear();
  }

  /// Initialises Hive with a temporary directory and returns the path.
  ///
  /// Call from `setUpAll` or `setUp`.
  static Future<String> initHive() async {
    final path = Directory.systemTemp.createTempSync('hive_test_').path;
    Hive.init(path);
    return path;
  }

  /// Closes all open Hive boxes and deletes the directory at [path].
  ///
  /// Call from `tearDownAll` or `tearDown`.
  static Future<void> cleanHive(String path) async {
    try {
      await Hive.close();
    } catch (e, st) {
      _logger.w('Failed to close Hive during test cleanup', e, st);
    }
    try {
      await Directory(path).delete(recursive: true);
    } on PathNotFoundException {
      // Nothing to delete.
    } catch (e, st) {
      _logger.w('Failed to delete Hive test dir "$path"', e, st);
    }
  }

  /// Opens or reuses the settings box and sets [key] to [value].
  ///
  /// This is useful for tests that rely on Hive settings (e.g. daily cap).
  static Future<void> setSetting(String key, dynamic value) async {
    final box = await Hive.openBox('settings');
    await box.put(key, value);
  }
}
