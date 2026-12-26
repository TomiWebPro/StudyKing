import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:studyking/core/errors/result.dart';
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

  group('readBoundedBody', () {
    test('returns the decoded body when under the cap', () async {
      final result = await readBoundedBody(
        http.StreamedResponse(
          Stream.fromIterable([
            utf8.encode('¡Hola'),
            utf8.encode(', señor!'),
          ]),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        ),
        maxBytes: 1024,
        chunkTimeout: const Duration(seconds: 1),
        deadline: const Duration(seconds: 5),
      );

      expect(result.isSuccess, isTrue);
      expect(result.data, '¡Hola, señor!');
    });

    test('rejects a declared content-length over the cap up front', () async {
      var cancelled = false;
      final source = StreamController<List<int>>(
        onCancel: () => cancelled = true,
      );
      addTearDown(source.close);

      final result = await readBoundedBody(
        http.StreamedResponse(source.stream, 200, contentLength: 100),
        maxBytes: 10,
        chunkTimeout: const Duration(seconds: 1),
        deadline: const Duration(seconds: 5),
      );

      expect(result.isFailure, isTrue);
      expect(result.errorKind, ResultErrorKind.responseTooLarge);
      expect(cancelled, isTrue);
    });

    test('counts streamed bytes when content-length is absent', () async {
      // A precheck-only implementation would read this body to the end and
      // succeed: there is no content-length to reject in advance.
      var cancelled = false;
      final source = StreamController<List<int>>(
        onCancel: () => cancelled = true,
      );
      addTearDown(source.close);

      final read = readBoundedBody(
        http.StreamedResponse(source.stream, 200),
        maxBytes: 10,
        chunkTimeout: const Duration(seconds: 1),
        deadline: const Duration(seconds: 5),
      );
      source.add(List.filled(6, 1));
      source.add(List.filled(6, 1));

      final result = await read;

      expect(result.isFailure, isTrue);
      expect(result.errorKind, ResultErrorKind.responseTooLarge);
      expect(cancelled, isTrue);
    });

    test('does not pull more chunks after the cap', () async {
      var delivered = 0;
      final source = StreamController<List<int>>();
      addTearDown(source.close);
      final counted = source.stream.map((chunk) {
        delivered++;
        return chunk;
      });
      final read = readBoundedBody(
        http.StreamedResponse(counted, 200),
        maxBytes: 4,
        chunkTimeout: const Duration(seconds: 1),
        deadline: const Duration(seconds: 5),
      );
      source.add([1, 1]);
      await Future<void>.delayed(Duration.zero);
      source.add([2, 2, 2]); // breaches the cap

      final result = await read;

      expect(result.errorKind, ResultErrorKind.responseTooLarge);
      expect(delivered, 2);
    });

    test('returns a typed timeout failure for a never-completing body',
        () async {
      final source = StreamController<List<int>>();
      addTearDown(source.close);

      final result = await readBoundedBody(
        http.StreamedResponse(source.stream, 200),
        maxBytes: 1024,
        chunkTimeout: const Duration(milliseconds: 20),
        deadline: const Duration(seconds: 5),
      );

      expect(result.isFailure, isTrue);
      expect(result.errorKind, ResultErrorKind.timeout);
    });

    test('propagates source errors as failures', () async {
      final result = await readBoundedBody(
        http.StreamedResponse(
          Stream<List<int>>.error(StateError('boom')),
          200,
        ),
        maxBytes: 1024,
        chunkTimeout: const Duration(seconds: 1),
        deadline: const Duration(seconds: 5),
      );

      expect(result.isFailure, isTrue);
      expect(result.error, contains('boom'));
    });
  });
}
