import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:studyking/core/data/box_rewrite.dart';

class _FailingBox implements Box<dynamic> {
  final Map<dynamic, dynamic> storage = {'a': 1, 'b': 2};
  bool failPuts = false;

  @override
  Iterable<dynamic> get keys => storage.keys;

  @override
  Future<void> put(dynamic key, dynamic value) async {
    if (failPuts) throw StateError('disk full');
    storage[key] = value;
  }

  @override
  Future<void> delete(dynamic key) async {
    storage.remove(key);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('replaces the contents, dropping keys that are gone', () async {
    final box = _FailingBox();

    await rewriteBox(box, {'b': 3, 'c': 4});

    expect(box.storage, {'b': 3, 'c': 4});
  });

  test('keeps the old rows when writing fails', () async {
    final box = _FailingBox()..failPuts = true;

    await expectLater(rewriteBox(box, {'c': 4}), throwsStateError);

    expect(box.storage, {'a': 1, 'b': 2});
  });
}