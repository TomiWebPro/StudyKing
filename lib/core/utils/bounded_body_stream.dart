import 'dart:async';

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
  await for (final chunk in source.timeout(chunkTimeout)) {
    if (stopwatch.elapsed > deadline) {
      throw TimeoutException(
        'Response body did not finish within the '
        '${deadline.inMilliseconds}ms wall-clock deadline',
        deadline,
      );
    }
    yield chunk;
  }
}
