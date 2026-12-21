import 'dart:async';

import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';

/// Serializes asynchronous operations into a single FIFO chain.
///
/// Every submitted action waits for the previous one to settle, so
/// overlapping read-modify-write cycles on shared state cannot interleave and
/// lose each other's fields (#2263). One shared primitive instead of one
/// private tail per repository keeps the mechanism single-sourced.
class SerialExecutor {
  static final _logger = const Logger('SerialExecutor');

  Future<void> _tail = Future<void>.value();

  /// Runs [action] after every previously submitted action has settled.
  ///
  /// The result never completes with an error: an exception thrown by
  /// [action] is logged and surfaces as a [Result] failure, so no exception
  /// crosses the public `Future<Result<T>>` boundary.
  Future<Result<T>> run<T>(Future<Result<T>> Function() action) {
    final result = Completer<Result<T>>();
    _tail = _tail.then((_) async {
      try {
        result.complete(await action());
      } catch (e, stackTrace) {
        _logger.w('Serialized operation threw unexpectedly', e);
        _logger.w('Stack trace: $stackTrace');
        result.complete(
          Result.failure('Unexpected serialized operation error: $e'),
        );
      }
    });
    return result.future;
  }

  /// Completes when every submitted action has settled.
  Future<void> get idle => _tail;
}
