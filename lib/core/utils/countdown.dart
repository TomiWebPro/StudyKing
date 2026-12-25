import 'package:flutter/foundation.dart';

/// Time that runs out, for everything that shows how much of it is left.
///
/// Its value is what is left, or null while nothing runs.
class Countdown extends ChangeNotifier implements ValueListenable<Duration?> {
  Duration? _left;
  Duration _whole = Duration.zero;
  bool _resting = false;

  @override
  Duration? get value => _left;

  /// Whether the clock stands still, as in a pause.
  bool get resting => _resting;

  /// What is left, from 1 for all of it to 0.
  double get share {
    final left = _left;
    if (left == null || _whole <= Duration.zero) return 0;
    return (left.inMilliseconds / _whole.inMilliseconds).clamp(0.0, 1.0);
  }

  /// Tells that [left] of [whole] is left.
  void run(Duration left, {required Duration whole, bool resting = false}) {
    if (left < Duration.zero) left = Duration.zero;
    if (left == _left && whole == _whole && resting == _resting) return;
    _left = left;
    _whole = whole;
    _resting = resting;
    notifyListeners();
  }

  /// Tells that nothing runs any more.
  void stop() {
    if (_left == null) return;
    _left = null;
    _resting = false;
    notifyListeners();
  }
}
