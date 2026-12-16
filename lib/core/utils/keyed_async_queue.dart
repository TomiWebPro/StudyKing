import 'dart:async';

import 'package:studyking/core/utils/logger.dart';

/// Serializes asynchronous actions per key.
///
/// Actions enqueued under the same key run one at a time, in enqueue
/// order, so a read-modify-write sequence cannot interleave with another
/// mutation for the same key. Actions under different keys run
/// independently. A failed action propagates its error to its own caller
/// (logged) but never blocks later actions for the same key.
class KeyedAsyncQueue {
  static final Logger _logger = const Logger('KeyedAsyncQueue');

  final Map<String, Future<void>> _tails = {};

  /// Enqueues [action] to run after every previously enqueued action for
  /// [key] has finished. Returns the action's result (or error).
  Future<T> run<T>(String key, Future<T> Function() action) {
    final previous = _tails[key] ?? Future<void>.value();
    final completer = Completer<T>();
    late final Future<void> tail;
    tail = () async {
      try {
        await previous;
      } catch (e, stackTrace) {
        _logger.w(
          'Previous queued task for key $key failed; continuing queue',
          e,
          stackTrace,
        );
      }
      try {
        completer.complete(await action());
      } catch (e, stackTrace) {
        _logger.w('Queued task for key $key failed', e, stackTrace);
        completer.completeError(e, stackTrace);
      } finally {
        if (identical(_tails[key], tail)) {
          _tails.remove(key);
        }
      }
    }();
    _tails[key] = tail;
    return completer.future;
  }
}
