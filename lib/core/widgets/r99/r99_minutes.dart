import 'dart:async';

import 'package:flutter/widgets.dart';

/// Builds anew whenever a minute is over on the clock of the device, for
/// everything that shows what time it is.
class R99Minutes extends StatefulWidget {
  const R99Minutes({
    super.key,
    this.clock = DateTime.now,
    required this.builder,
  });

  final DateTime Function() clock;
  final Widget Function(BuildContext context, DateTime now) builder;

  @override
  State<R99Minutes> createState() => _R99MinutesState();
}

class _R99MinutesState extends State<R99Minutes> with WidgetsBindingObserver {
  late DateTime _now = widget.clock();
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _wait();
  }

  /// Until the next minute begins.
  void _wait() => _timer = Timer(
    const Duration(minutes: 1) -
        Duration(seconds: _now.second, milliseconds: _now.millisecond),
    _look,
  );

  void _look() {
    _timer?.cancel();
    setState(() => _now = widget.clock());
    _wait();
  }

  /// A timer does not count while the device sleeps.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _look();
  }

  @override
  void didUpdateWidget(R99Minutes oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Whoever builds this again wants to know what time it is now.
    _now = widget.clock();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _now);
}
