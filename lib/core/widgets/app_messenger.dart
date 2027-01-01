import 'package:material_ui/material_ui.dart' hide LoadingIndicator;

/// Shows the messages of the app, one at a time and never for long.
///
/// Flutter keeps a [SnackBar] with a button until somebody uses it. It then
/// covers the page below for minutes and holds back every message after it.
/// Here such a bar goes like any other one, and a newer message takes the
/// place of an older one. Messages shown in one go still follow each other.
class AppMessenger extends ScaffoldMessenger {
  const AppMessenger({super.key, required super.child});

  @override
  ScaffoldMessengerState createState() => _AppMessengerState();
}

class _AppMessengerState extends ScaffoldMessengerState {
  /// Whether the last message was shown since the last frame.
  bool _justShown = false;

  @override
  ScaffoldFeatureController<SnackBar, SnackBarClosedReason> showSnackBar(
    SnackBar snackBar, {
    AnimationStyle? snackBarAnimationStyle,
  }) {
    if (!_justShown) clearSnackBars();
    _justShown = true;
    WidgetsBinding.instance.addPostFrameCallback((_) => _justShown = false);
    return super.showSnackBar(
      _passing(snackBar),
      snackBarAnimationStyle: snackBarAnimationStyle,
    );
  }

  SnackBar _passing(SnackBar bar) {
    // With a screen reader or a switch the button takes longer to reach.
    if (!bar.persist || MediaQuery.accessibleNavigationOf(context)) return bar;
    return SnackBar(
      key: bar.key,
      content: bar.content,
      backgroundColor: bar.backgroundColor,
      elevation: bar.elevation,
      margin: bar.margin,
      padding: bar.padding,
      width: bar.width,
      shape: bar.shape,
      hitTestBehavior: bar.hitTestBehavior,
      behavior: bar.behavior,
      action: bar.action,
      actionOverflowThreshold: bar.actionOverflowThreshold,
      // Room for one more button; on a phone the bar is swiped away.
      showCloseIcon:
          bar.showCloseIcon ?? MediaQuery.sizeOf(context).width >= 600,
      closeIconColor: bar.closeIconColor,
      duration: bar.duration,
      persist: false,
      onVisible: bar.onVisible,
      dismissDirection: bar.dismissDirection,
      clipBehavior: bar.clipBehavior,
    );
  }
}
