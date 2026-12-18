import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/utils/serialized_write_queue.dart';

void main() {
  group('SerializedWriteQueue', () {
    test('runs actions for the same key strictly in order', () async {
      final queue = SerializedWriteQueue();
      final events = <String>[];

      final first = queue.run('k', () async {
        events.add('first-start');
        await Future<void>.delayed(const Duration(milliseconds: 20));
        events.add('first-end');
      });
      final second = queue.run('k', () async {
        events.add('second-start');
        events.add('second-end');
      });

      await Future.wait([first, second]);

      expect(events, [
        'first-start',
        'first-end',
        'second-start',
        'second-end',
      ]);
    });

    test('does not serialize actions for different keys', () async {
      final queue = SerializedWriteQueue();
      final events = <String>[];

      final first = queue.run('a', () async {
        events.add('a-start');
        await Future<void>.delayed(const Duration(milliseconds: 20));
        events.add('a-end');
      });
      final second = queue.run('b', () async {
        events.add('b-start');
        await Future<void>.delayed(const Duration(milliseconds: 5));
        events.add('b-end');
      });

      await Future.wait([first, second]);

      expect(events.indexOf('b-start'), lessThan(events.indexOf('a-end')));
    });

    test(
      'a failing action reaches its caller but does not break the chain',
      () async {
        final queue = SerializedWriteQueue();

        final failing = queue.run('k', () async => throw StateError('boom'));
        await expectLater(failing, throwsStateError);

        final result = await queue.run('k', () async => 42);
        expect(result, 42);
      },
    );

    test('returns the action value and reports busy state', () async {
      final queue = SerializedWriteQueue();
      expect(queue.isBusy('k'), isFalse);

      final pending = queue.run('k', () async {
        await Future<void>.delayed(const Duration(milliseconds: 10));
        return 'done';
      });
      expect(queue.isBusy('k'), isTrue);

      expect(await pending, 'done');
      expect(queue.isBusy('k'), isFalse);
    });
  });
}
