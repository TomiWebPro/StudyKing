import 'package:flutter/material.dart';
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/widgets/r99/r99_cover.dart';
import 'package:studyking/core/widgets/r99/r99_dusk.dart';

import 'app_router.dart';
import '../widgets/not_found_screen.dart';

class TabNavigator extends StatefulWidget {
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
  State<TabNavigator> createState() => _TabNavigatorState();
}

class _TabNavigatorState extends State<TabNavigator> {
  final HeroController _heroes = MaterialApp.createMaterialHeroController();

  @override
  void dispose() {
    _heroes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final navigatorKey = widget.navigatorKey;
    final observers = widget.observers;
    // Only the 1999 interface has things that go along to the next page.
    final flies =
        R99Style.maybeOf(context) != null &&
        !MediaQuery.disableAnimationsOf(context);
    // Let system back pop a route pushed inside this tab instead of
    // exiting the app (#2074): the root Navigator only holds the tab
    // shell, so without this the back event never reaches the tab stack.
    // At a tab root `NavigatorPopHandler` lets the pop propagate, so
    // system back still exits the app there.
    return NavigatorPopHandler<Object?>(
      onPopWithResult: (result) => navigatorKey.currentState?.maybePop(result),
      child: _heroScope(
        flies: flies,
        child: Navigator(
          key: navigatorKey,
          initialRoute: '/',
          onGenerateRoute: (settings) {
            if (settings.name == '/') {
              return MaterialPageRoute(
                builder: (context) => widget.rootScreen,
                settings: const RouteSettings(name: '/'),
              );
            }
            final generator = widget.customOnGenerateRoute ?? onGenerateRoute;
            // Navigator.onGenerateRoute requires a non-null route: a
            // generator that declines (returns null) must render the
            // NotFoundScreen instead of crashing the push (#1286).
            return generator(settings) ??
                MaterialPageRoute(
                  builder: (_) => const NotFoundScreen(),
                  settings: settings,
                );
          },
          observers: [
            ...?observers,
            ?R99Dusk.observerOf(context),
            ?R99Cover.tabOf(context)?.observer,
          ],
        ),
      ),
    );
  }

  Widget _heroScope({required bool flies, required Widget child}) => flies
      ? HeroControllerScope(controller: _heroes, child: child)
      : HeroControllerScope.none(child: child);
}
