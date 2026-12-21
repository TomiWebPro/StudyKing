import 'package:flutter/material.dart';

import 'app_router.dart';
import '../widgets/not_found_screen.dart';

class TabNavigator extends StatelessWidget {
  final Widget rootScreen;
  final GlobalKey<NavigatorState> navigatorKey;
  final Route<dynamic>? Function(RouteSettings)? customOnGenerateRoute;
  final List<NavigatorObserver>? observers;

  const TabNavigator({
    super.key,
    required this.rootScreen,
    required this.navigatorKey,
    this.customOnGenerateRoute,
    this.observers,
  });

  @override
  Widget build(BuildContext context) {
    // Let system back pop a route pushed inside this tab instead of
    // exiting the app (#2074): the root Navigator only holds the tab
    // shell, so without this the back event never reaches the tab stack.
    // At a tab root `NavigatorPopHandler` lets the pop propagate, so
    // system back still exits the app there.
    return NavigatorPopHandler<Object?>(
      onPopWithResult: (result) =>
          navigatorKey.currentState?.maybePop(result),
      child: Navigator(
        key: navigatorKey,
        initialRoute: '/',
        onGenerateRoute: (settings) {
          if (settings.name == '/') {
            return MaterialPageRoute(
              builder: (context) => rootScreen,
              settings: const RouteSettings(name: '/'),
            );
          }
          final generator = customOnGenerateRoute ?? onGenerateRoute;
          // Navigator.onGenerateRoute requires a non-null route: a
          // generator that declines (returns null) must render the
          // NotFoundScreen instead of crashing the push (#1286).
          return generator(settings) ??
              MaterialPageRoute(
                builder: (_) => const NotFoundScreen(),
                settings: settings,
              );
        },
        observers: observers ?? [],
      ),
    );
  }
}
