import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/utils/keyed_async_queue.dart';

void main() {
  group('KeyedAsyncQueue', () {
    test('returns the action result', () async {
      final queue = KeyedAsyncQueue();
      final result = await queue.run('k', () async => 42);
      expect(result, 42);
    });

    test('runs same-key actions sequentially in enqueue order', () async {
      final queue = KeyedAsyncQueue();
      final order = <String>[];
      final gate = Completer<void>();

      final first = queue.run('k', () async {
        await gate.future;
        order.add('first');
        return 1;
      });
      final second = queue.run('k', () async {
        order.add('second');
        return 2;
      });

      // Give the queue a chance to (incorrectly) start the second action.
      await Future<void>.delayed(Duration.zero);
      expect(order, isEmpty);

      gate.complete();
      expect(await Future.wait([first, second]), [1, 2]);
      expect(order, ['first', 'second']);
    });

    test('different keys run independently', () async {
      final queue = KeyedAsyncQueue();
      final gate = Completer<void>();
      final order = <String>[];

      final blocked = queue.run('a', () async {
        await gate.future;
        order.add('a');
        return 'a';
      });
      final independent = queue.run('b', () async {
        order.add('b');
        return 'b';
      });

      expect(await independent, 'b');
      expect(order, ['b']);

      gate.complete();
      expect(await blocked, 'a');
      expect(order, ['b', 'a']);
    });

    test('a failing action propagates its error and does not block the queue',
        () async {
      final queue = KeyedAsyncQueue();

      final failing = queue.run<int>('k', () async {
        throw StateError('boom');
      });
      final next = queue.run('k', () async => 7);

      await expectLater(failing, throwsStateError);
      expect(await next, 7);
    });

    test('queue is reusable after draining (tail cleanup)', () async {
      final queue = KeyedAsyncQueue();
      expect(await queue.run('k', () async => 1), 1);
      expect(await queue.run('k', () async => 2), 2);
      expect(await queue.run('other', () async => 3), 3);
    });

    test('read-modify-write under one key loses no update', () async {
      final queue = KeyedAsyncQueue();
      final stored = <String>['a'];

      Future<void> addTopic(String topicId) {
        return queue.run<void>('subject-1', () async {
          // Read-modify-write across an await, as repositories do.
          final snapshot = List<String>.of(stored);
          await Future<void>.delayed(Duration.zero);
          stored
            ..clear()
            ..addAll([...snapshot, topicId]);
        });
      }

      await Future.wait([addTopic('b'), addTopic('c'), addTopic('d')]);
      expect(stored, ['a', 'b', 'c', 'd']);
    });
  });
}
