import 'dart:async';

/// Serializes asynchronous mutations that target the same key.
///
/// Hive rows are read-modify-written across awaits: two callers can both read
/// the same snapshot and the last write silently drops the other's change.
/// Work submitted under one key runs strictly in order; different keys stay
/// concurrent, so unrelated questions are not blocked by each other.
class SerializedWriteQueue {
  final Map<String, Future<void>> _tails = {};

  /// Runs [action] after every previously queued action for [key].
  ///
  /// A failure in [action] is delivered to its own caller and never breaks the
  /// chain: later actions queued for the same key still run.
  Future<T> run<T>(String key, Future<T> Function() action) {
    final previous = _tails[key] ?? Future<void>.value();
    final done = Completer<void>();
    _tails[key] = done.future;
    return previous.then((_) => action()).whenComplete(() {
      if (!done.isCompleted) done.complete();
      if (identical(_tails[key], done.future)) {
        _tails.removeWhere((k, _) => k == key);
      }
    });
  }

  /// Whether an action is queued or running for [key].
  bool isBusy(String key) => _tails.containsKey(key);
}
