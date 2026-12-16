import 'package:flutter/widgets.dart';

/// Shared re-entrancy guard for async UI actions.
///
/// One instance can guard any number of independent actions, keyed by an
/// arbitrary [Object] (a question id, a route name, a button name, ...).
/// A run started while the same key is still in flight is dropped: nothing is
/// executed and [run] completes with `null`. The key is always released in
/// `finally`, so a failed action never wedges the guard.
///
/// This is the single mechanism behind the former per-widget
/// `bool _isLoading` flags; widgets normally use it through
/// [InFlightStateMixin].
class InFlightGuard extends ChangeNotifier {
  /// Key used when an action has no independent instances.
  static const Object singleKey = _SingleKey();

  final Set<Object> _inFlight = <Object>{};
  bool _disposed = false;

  /// Whether [key] currently has a pending run.
  bool isInFlight([Object key = singleKey]) => _inFlight.contains(key);

  /// Snapshot of every key with a pending run.
  Set<Object> get inFlightKeys => Set<Object>.unmodifiable(_inFlight);

  /// Runs [action] unless [key] is already in flight.
  ///
  /// Returns the action's value, or `null` when the run was dropped. Route
  /// launchers pass a push future as [action], so the key stays held until
  /// the pushed route is popped.
  Future<T?> run<T>(Object key, Future<T> Function() action) async {
    if (_inFlight.contains(key)) return null;
    _inFlight.add(key);
    _notify();
    try {
      return await action();
    } finally {
      _inFlight.remove(key);
      _notify();
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

class _SingleKey {
  const _SingleKey();
}

/// [State] mixin that owns an [InFlightGuard] and rebuilds when it changes.
///
/// Use [runInFlight] to start an action and [isInFlight] to disable the entry
/// points while it is pending, instead of declaring another private
/// `bool _isBusy`.
mixin InFlightStateMixin<T extends StatefulWidget> on State<T> {
  final InFlightGuard inFlight = InFlightGuard();

  @override
  void initState() {
    super.initState();
    inFlight.addListener(_handleInFlightChanged);
  }

  void _handleInFlightChanged() {
    if (mounted) setState(() {});
  }

  /// Whether [key] currently has a pending run.
  bool isInFlight([Object key = InFlightGuard.singleKey]) =>
      inFlight.isInFlight(key);

  /// Runs [action] unless [key] is already in flight; see [InFlightGuard.run].
  Future<R?> runInFlight<R>(Object key, Future<R> Function() action) =>
      inFlight.run(key, action);

  @override
  void dispose() {
    inFlight.removeListener(_handleInFlightChanged);
    inFlight.dispose();
    super.dispose();
  }
}
