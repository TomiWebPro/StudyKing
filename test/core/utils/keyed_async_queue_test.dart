import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/utils/keyed_async_queue.dart';

void main() {
  group('KeyedAsyncQueue', () {
    test('runs actions under the same key serially in submission order', () async {
      final queue = KeyedAsyncQueue();
      final events = <String>[];

      final first = queue.run('settings', () async {
        events.add('first-start');
        await Future<void>.delayed(Duration.zero);
        events.add('first-end');
      });
      final second = queue.run('settings', () async {
        events.add('second-start');
        await Future<void>.delayed(Duration.zero);
        events.add('second-end');
      });

      await Future.wait([first, second]);
      expect(events, ['first-start', 'first-end', 'second-start', 'second-end']);
    });

    test('runs actions under different keys concurrently', () async {
      final queue = KeyedAsyncQueue();
      final events = <String>[];

      final first = queue.run('a', () async {
        events.add('a-start');
        await Future<void>.delayed(Duration.zero);
        events.add('a-end');
      });
      final second = queue.run('b', () async {
        events.add('b-start');
        await Future<void>.delayed(Duration.zero);
        events.add('b-end');
      });

      await Future.wait([first, second]);
      expect(events, ['a-start', 'b-start', 'a-end', 'b-end']);
    });

    test('returns the action result', () async {
      final queue = KeyedAsyncQueue();
      final result = await queue.run('key', () async => 42);
      expect(result, 42);
    });

    test('a failing action does not block later actions under the same key', () async {
      final queue = KeyedAsyncQueue();
      final failing = queue.run('key', () async => throw StateError('boom'));
      await expectLater(failing, throwsStateError);

      final recovered = await queue.run('key', () async => 'recovered');
      expect(recovered, 'recovered');
    });

    test('propagates errors to the caller while keeping the queue usable', () async {
      final queue = KeyedAsyncQueue();
      final results = <String>[];

      final failing = queue.run('key', () async {
        results.add('failing');
        throw StateError('boom');
      });
      final next = queue.run('key', () async {
        results.add('next');
        return 'next-result';
      });

      await expectLater(failing, throwsStateError);
      expect(await next, 'next-result');
      expect(results, ['failing', 'next']);
    });
  });
}
