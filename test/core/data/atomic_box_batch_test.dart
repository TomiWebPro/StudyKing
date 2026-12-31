import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:studyking/core/data/atomic_box_batch.dart';

class _FakeTarget implements AtomicBoxTarget {
  @override
  Future<void> flush() async {}

  _FakeTarget([Map<dynamic, dynamic>? initial])
      : data = Map<dynamic, dynamic>.of(initial ?? {});

  final Map<dynamic, dynamic> data;
  bool failWrite = false;
  bool failDelete = false;
  bool failRead = false;
  int readCalls = 0;

  @override
  Map<dynamic, dynamic> readAll() {
    readCalls++;
    if (failRead) throw StateError('injected read failure');
    return Map<dynamic, dynamic>.of(data);
  }

  @override
  Future<void> writeAll(Map<dynamic, dynamic> records) async {
    if (failWrite) throw StateError('injected write failure');
    data.addAll(records);
  }

  @override
  Future<void> deleteKeys(Iterable<dynamic> keys) async {
    if (failDelete) throw StateError('injected delete failure');
    for (final key in keys) {
      data.remove(key);
    }
  }
}

class _FakeBox implements Box<dynamic> {
  _FakeBox([Map<dynamic, dynamic>? initial])
      : data = Map<dynamic, dynamic>.of(initial ?? {});

  final Map<dynamic, dynamic> data;

  @override
  Map<dynamic, dynamic> toMap() => Map<dynamic, dynamic>.of(data);

  @override
  Future<void> putAll(Map<dynamic, dynamic> entries) async =>
      data.addAll(entries);

  @override
  Future<void> deleteAll(Iterable<dynamic> keys) async {
    for (final key in keys) {
      data.remove(key);
    }
  }

  @override
  Future<void> flush() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not supported');
}

void main() {
  group('runAtomicBoxBatch', () {
    test('runs every step and reports success', () async {
      final first = _FakeTarget({'a': 1});
      final second = _FakeTarget({'b': 2});

      final failure = await runAtomicBoxBatch([
        AtomicBoxStep('first', first, () => first.writeAll({'c': 3})),
        AtomicBoxStep('second', second, () => second.deleteKeys(['b'])),
      ]);

      expect(failure, isNull);
      expect(first.data, {'a': 1, 'c': 3});
      expect(second.data, isEmpty);
    });

    test('restores earlier boxes when a later step throws', () async {
      final first = _FakeTarget({'a': 1});
      final second = _FakeTarget({'b': 2})..failDelete = true;

      final failure = await runAtomicBoxBatch([
        AtomicBoxStep('first', first, () => first.writeAll({'c': 3})),
        AtomicBoxStep('second', second, () => second.deleteKeys(['b'])),
      ]);

      expect(failure, isNotNull);
      expect(failure!.failedBox, 'second');
      expect(failure.unrecoveredBoxes, isEmpty);
      expect(failure.message, contains('second'));
      expect(first.data, {'a': 1});
      expect(second.data, {'b': 2});
    });

    test('names a box whose rollback also fails', () async {
      final target = _FakeTarget({'a': 1})
        ..failDelete = true
        ..failWrite = true;

      final failure = await runAtomicBoxBatch([
        AtomicBoxStep('target', target, () => target.deleteKeys(['a'])),
      ]);

      expect(failure, isNotNull);
      expect(failure!.unrecoveredBoxes, ['target']);
      expect(failure.message, contains('could not recover boxes: target'));
    });

    test('snapshots a box shared by several steps only once', () async {
      final target = _FakeTarget({'a': 1});

      final failure = await runAtomicBoxBatch([
        AtomicBoxStep('target', target, () => target.writeAll({'b': 2})),
        AtomicBoxStep('target', target, () => target.deleteKeys(['a'])),
      ]);

      expect(failure, isNull);
      expect(target.readCalls, 1);
      expect(target.data, {'b': 2});
    });

    test('a throwing snapshot returns a failure naming the box', () async {
      final first = _FakeTarget({'a': 1});
      final bad = _FakeTarget({'b': 2})..failRead = true;

      final failure = await runAtomicBoxBatch([
        AtomicBoxStep('first', first, () => first.writeAll({'c': 3})),
        AtomicBoxStep('bad', bad, () => bad.writeAll({'d': 4})),
      ]);

      expect(failure, isNotNull);
      expect(failure!.failedBox, 'bad');
      expect(failure.unrecoveredBoxes, isEmpty);
      expect(failure.message, contains('bad'));
      // No step ran and nothing was rolled back or changed.
      expect(first.data, {'a': 1});
      expect(bad.data, {'b': 2});
      expect(bad.readCalls, 1);
    });
  });

  group('BoxAtomicTarget', () {
    test('readAll returns a detached copy of the box', () {
      final box = _FakeBox({'a': 1});
      final snapshot = BoxAtomicTarget(box).readAll()..['b'] = 2;

      expect(snapshot, {'a': 1, 'b': 2});
      expect(box.data, {'a': 1});
    });

    test('writeAll and deleteKeys apply to the box', () async {
      final box = _FakeBox({'a': 1});
      final target = BoxAtomicTarget(box);

      await target.writeAll({'b': 2});
      await target.deleteKeys(['a']);

      expect(box.data, {'b': 2});
    });

    test('restores the box when a later batch step throws', () async {
      final box = _FakeBox({'a': 1});
      final target = BoxAtomicTarget(box);

      final failure = await runAtomicBoxBatch([
        AtomicBoxStep('settings', target, () => target.writeAll({'b': 2})),
        AtomicBoxStep('settings', target, () async {
          await target.deleteKeys(['a']);
          throw StateError('injected batch failure');
        }),
      ]);

      expect(failure, isNotNull);
      expect(failure!.failedBox, 'settings');
      expect(failure.unrecoveredBoxes, isEmpty);
      expect(box.data, {'a': 1});
    });
  });
}
