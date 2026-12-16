import 'dart:async';

/// Serializes asynchronous actions per key.
///
/// Actions submitted under the same key run one after another in submission
/// order; actions under different keys run independently. This is the shared
/// primitive for read-modify-write sequences over a single storage key, so
/// overlapping writers cannot silently discard each other's changes.
///
/// Usage:
/// ```dart
/// final queue = KeyedAsyncQueue();
/// await queue.run('settings', () => repository.updateSettings(update));
/// ```
class KeyedAsyncQueue {
  final Map<Object, Future<void>> _tails = {};

  /// Runs [action] after every previously queued action for [key] finished.
  ///
  /// The returned future completes with [action]'s result. A failing action
  /// does not block later actions queued under the same key.
  Future<T> run<T>(Object key, Future<T> Function() action) {
    final previous = _tails[key] ?? Future<void>.value();
    final tail = Completer<void>();
    _tails[key] = tail.future;
    return previous.then((_) => action()).whenComplete(() {
      tail.complete();
      if (identical(_tails[key], tail.future)) {
        _tails.remove(key);
      }
    });
  }
}
