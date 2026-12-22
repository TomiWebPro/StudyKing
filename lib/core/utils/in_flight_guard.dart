import 'dart:async';

import 'package:flutter/widgets.dart';

/// One shared re-entrancy guard for work that must not overlap per key.
///
/// This is the single helper behind both layers of an in-flight guard:
///
/// * [run] dedupes concurrent async callers. While an action for [key] is
///   running, later callers await the same future instead of starting a
///   duplicate side effect (double submit, overlapping retry, a second
///   entry path). The service layer uses this as the authoritative guard.
/// * [tryEnter]/[leave]/[isInFlight] back a synchronous guard such as a
///   disabled button. The caller must call [leave] in a `finally`.
///
/// A UI guard is defense-in-depth only: the service-side idempotency is
/// what keeps the invariant when another entry path reaches the service.
class InFlightGuard {
  // `dynamic` keeps [run] usable for any T (including `void`): the stored
  // future is returned to every concurrent caller unchanged.
  final Map<String, Future<dynamic>> _running = {};
  final Set<String> _entered = {};

  /// Whether [run] or [tryEnter] currently holds [key].
  bool isInFlight(String key) =>
      _running.containsKey(key) || _entered.contains(key);

  /// Runs [action] once for [key]; concurrent callers share its future.
  ///
  /// The key is released when the action completes or fails, so a later
  /// call runs again.
  Future<T> run<T>(String key, Future<T> Function() action) {
    final existing = _running[key];
    if (existing != null) return existing as Future<T>;
    final future = action();
    _running[key] = future;
    unawaited(future.then<void>(
      (_) => _release(key, future),
      onError: (Object _, StackTrace __) => _release(key, future),
    ));
    return future;
  }

  /// Marks [key] busy for a synchronous guard. Returns false when it is
  /// already held, so the caller can bail out without doing the work.
  bool tryEnter(String key) {
    if (isInFlight(key)) return false;
    _entered.add(key);
    return true;
  }

  /// Releases a [tryEnter] hold. Always call it from a `finally`.
  void leave(String key) => _entered.remove(key);

  void _release(String key, Future<dynamic> future) {
    if (identical(_running[key], future)) {
      _running.removeWhere((k, _) => k == key);
    }
  }
}

/// [State] mixin that owns an [InFlightGuard] for UI entry points.
///
/// Use [runInFlight] to start an action and [isInFlight] to disable the entry
/// points while it is pending, instead of declaring another private
/// `bool _isBusy`. The mixin rebuilds the widget when a run starts or ends.
mixin InFlightStateMixin<T extends StatefulWidget> on State<T> {
  final InFlightGuard inFlight = InFlightGuard();

  /// Whether [key] currently has a pending run.
  bool isInFlight(String key) => inFlight.isInFlight(key);

  /// Runs [action] unless [key] is already in flight.
  ///
  /// Returns the action's value, or `null` when the run was dropped.
  Future<R?> runInFlight<R>(String key, Future<R> Function() action) async {
    if (!inFlight.tryEnter(key)) return null;
    setState(() {});
    try {
      return await action();
    } finally {
      inFlight.leave(key);
      if (mounted) setState(() {});
    }
  }
}
