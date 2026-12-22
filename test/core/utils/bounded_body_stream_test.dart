import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/utils/bounded_body_stream.dart';

void main() {
  group('boundedBodyStream', () {
    test('passes chunks through within the deadline', () async {
      final chunks = await boundedBodyStream(
        Stream.fromIterable([
          [1],
          [2, 3],
        ]),
        chunkTimeout: const Duration(seconds: 1),
        deadline: const Duration(seconds: 5),
      ).toList();

      expect(chunks, [
        [1],
        [2, 3],
      ]);
    });

    test('aborts a slow-drip body at the wall-clock deadline', () async {
      // One chunk every 10ms: every gap is far below the per-chunk timeout,
      // so only the wall-clock deadline can stop the read.
      final source = Stream.periodic(
        const Duration(milliseconds: 10),
        (i) => <int>[i],
      ).take(1000);
      final stopwatch = Stopwatch()..start();

      await expectLater(
        boundedBodyStream(
          source,
          chunkTimeout: const Duration(seconds: 1),
          deadline: const Duration(milliseconds: 80),
        ).toList(),
        throwsA(isA<TimeoutException>()),
      );
      stopwatch.stop();

      // Proves the read was cut short instead of consuming the whole body
      // (1000 chunks would take ~10s).
      expect(stopwatch.elapsed, lessThan(const Duration(milliseconds: 800)));
    });

    test('per-chunk idle timeout fires when the body stalls', () async {
      final controller = StreamController<List<int>>();
      addTearDown(controller.close);

      await expectLater(
        boundedBodyStream(
          controller.stream,
          chunkTimeout: const Duration(milliseconds: 20),
          deadline: const Duration(seconds: 5),
        ).toList(),
        throwsA(isA<TimeoutException>()),
      );
    });

    test('propagates source errors unchanged', () async {
      final error = StateError('boom');
      await expectLater(
        boundedBodyStream(
          Stream<List<int>>.error(error),
          chunkTimeout: const Duration(seconds: 1),
          deadline: const Duration(seconds: 5),
        ).toList(),
        throwsA(same(error)),
      );
    });

    test('deadline expiry cancels the source subscription', () async {
      var cancelled = false;
      final source = StreamController<List<int>>(
        onCancel: () => cancelled = true,
      );
      addTearDown(source.close);
      final read = boundedBodyStream(
        source.stream,
        chunkTimeout: const Duration(seconds: 1),
        deadline: const Duration(milliseconds: 50),
      ).toList();
      final dripper = Timer.periodic(
        const Duration(milliseconds: 5),
        (_) => source.add([1]),
      );

      await expectLater(read, throwsA(isA<TimeoutException>()));
      dripper.cancel();
      await Future<void>.delayed(const Duration(milliseconds: 10));

      expect(cancelled, isTrue);
    });
  });
}
