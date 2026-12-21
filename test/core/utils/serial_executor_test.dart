import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/serial_executor.dart';

void main() {
  group('SerialExecutor', () {
    test('runs actions one at a time in submission order', () async {
      final executor = SerialExecutor();
      final events = <String>[];
      final first = executor.run(() async {
        events.add('first-start');
        await Future<void>.delayed(const Duration(milliseconds: 20));
        events.add('first-end');
        return Result.success(1);
      });
      final second = executor.run(() async {
        events.add('second-start');
        events.add('second-end');
        return Result.success(2);
      });

      expect(await first, isA<SuccessResult<int>>());
      expect(await second, isA<SuccessResult<int>>());
      expect(events, [
        'first-start',
        'first-end',
        'second-start',
        'second-end',
      ]);
    });

    test('serializes read-modify-write cycles so no update is lost', () async {
      final executor = SerialExecutor();
      var value = 0;
      Future<Result<void>> increment() => executor.run(() async {
        final read = value;
        // Yield between read and write: without serialization both
        // cycles would read 0 and the second write would clobber the
        // first (#2263).
        await Future<void>.delayed(const Duration(milliseconds: 10));
        value = read + 1;
        return Result.success(null);
      });

      await Future.wait([increment(), increment(), increment()]);

      expect(value, 3);
    });

    test(
      'a throwing action becomes a Result failure and the queue continues',
      () async {
        final executor = SerialExecutor();
        final failed = executor.run<void>(() async => throw StateError('boom'));
        final after = executor.run(() async => Result.success('ok'));

        final failedResult = await failed;
        expect(failedResult.isFailure, isTrue);
        expect(failedResult.error, contains('boom'));
        expect(await after, isA<SuccessResult<String>>());
        expect((await after).data, 'ok');
      },
    );

    test('idle completes when every submitted action has settled', () async {
      final executor = SerialExecutor();
      var done = 0;
      final first = executor.run(() async {
        await Future<void>.delayed(const Duration(milliseconds: 10));
        done++;
        return Result.success(null);
      });
      final second = executor.run(() async {
        done++;
        return Result.success(null);
      });

      await executor.idle;
      await first;
      await second;

      expect(done, 2);
    });
  });
}
