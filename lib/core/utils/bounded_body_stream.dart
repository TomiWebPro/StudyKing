import 'dart:async';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../errors/result.dart';
import 'http_body_decoding.dart';

/// Default byte ceiling for a provider/third-party HTTP body (#3764).
///
/// Matches the image-download ceiling in `LlmChatService`: large enough for
/// a verbose Whisper transcript or a full chat completion, small enough that
/// a hostile endpoint cannot exhaust memory.
const int defaultMaxResponseBodyBytes = 10 * 1024 * 1024;

/// Streams [source] under two independent bounds: a per-chunk idle
/// [chunkTimeout] and a total wall-clock [deadline].
///
/// A per-event timeout alone restarts on every chunk, so a slow-drip server
/// that sends one byte just under the timeout can hold a body read open
/// indefinitely (#3478 - the same failure #1642 fixed for `WebScraper`).
/// The deadline is checked on every chunk: once it has elapsed the returned
/// stream emits a [TimeoutException] and cancels the source subscription.
/// Cancelling the returned subscription stops the read too, but - like any
/// `async*` generator - only once the pending event (or [chunkTimeout])
/// resolves.
Stream<List<int>> boundedBodyStream(
  Stream<List<int>> source, {
  required Duration chunkTimeout,
  required Duration deadline,
}) async* {
  final stopwatch = Stopwatch()..start();
  final iterator = StreamIterator(source);
  var finished = false;
  try {
    while (await iterator.moveNext().timeout(chunkTimeout)) {
      if (stopwatch.elapsed > deadline) {
        throw TimeoutException(
          'Response body did not finish within the '
          '${deadline.inMilliseconds}ms wall-clock deadline',
          deadline,
        );
      }
      yield iterator.current;
    }
    finished = true;
  } finally {
    // Early exit only (deadline, consumer cancel): release the source. After
    // a normal completion the subscription is already done, and cancelling
    // it again is both pointless and, on some streams, never completes.
    if (!finished) {
      await iterator.cancel();
    }
  }
}

/// Reads [response]'s body under a byte ceiling plus the two time bounds of
/// [boundedBodyStream], and decodes it to text.
///
/// Unlike `response.body` (or `http.Response.fromStream`), the body is never
/// materialised past [maxBytes]: a declared `content-length` over the ceiling
/// is rejected up front, and every streamed chunk is counted as well, so an
/// endpoint that lies about - or omits - its length is still cut off and its
/// subscription cancelled. Decoding follows [decodeHttpResponseBody]: a
/// declared charset is honoured, otherwise the bytes are read as UTF-8
/// instead of `package:http`'s latin1 fallback (#2149).
///
/// Failures are typed: [ResultErrorKind.responseTooLarge] for a size breach,
/// [ResultErrorKind.timeout] for either time bound, and
/// [ResultErrorKind.malformedResponse] when the bytes cannot be decoded with
/// the declared charset.
Future<Result<String>> readBoundedBody(
  http.StreamedResponse response, {
  int maxBytes = defaultMaxResponseBodyBytes,
  required Duration chunkTimeout,
  required Duration deadline,
}) async {
  final declared = response.contentLength;
  if (declared != null && declared > maxBytes) {
    await response.stream.listen(null).cancel();
    return Result.failure(
      'Response body exceeds the $maxBytes-byte limit '
      '(content-length: $declared)',
      errorKind: ResultErrorKind.responseTooLarge,
    );
  }

  final bytes = BytesBuilder(copy: false);
  try {
    await for (final chunk in boundedBodyStream(
      response.stream,
      chunkTimeout: chunkTimeout,
      deadline: deadline,
    )) {
      if (bytes.length + chunk.length > maxBytes) {
        // Returning from the loop cancels the subscription, so the rest of
        // the body is never pulled into memory.
        return Result.failure(
          'Response body exceeds the $maxBytes-byte limit '
          '(streamed past ${bytes.length + chunk.length} bytes)',
          errorKind: ResultErrorKind.responseTooLarge,
        );
      }
      bytes.add(chunk);
    }
  } on TimeoutException catch (e) {
    return Result.failure(
      'Response body timed out: ${e.message}',
      errorKind: ResultErrorKind.timeout,
    );
  } catch (e) {
    return Result.failure(e.toString(), errorKind: classifyResultError(e));
  }

  try {
    final decoded = http.Response.bytes(
      bytes.takeBytes(),
      response.statusCode,
      headers: response.headers,
    );
    return Result.success(decodeHttpResponseBody(decoded));
  } catch (e) {
    return Result.failure(
      'Response body could not be decoded: $e',
      errorKind: ResultErrorKind.malformedResponse,
    );
  }
}
