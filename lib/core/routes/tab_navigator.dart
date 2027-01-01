import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/theme/room_behind.dart';
import 'package:studyking/core/widgets/r99/r99_cover.dart';
import 'package:studyking/core/widgets/r99/r99_dusk.dart';

import 'app_router.dart';
import '../widgets/not_found_screen.dart';

class TabNavigator extends StatefulWidget {
  final Widget rootScreen;
  final GlobalKey<NavigatorState> navigatorKey;
  final Route<dynamic>? Function(RouteSettings)? customOnGenerateRoute;
  final List<NavigatorObserver>? observers;

  /// Whether this tab is the one the student currently sees.
  ///
  /// Only the active tab may consume a system back press (#3366): every
  /// mounted tab navigator registers a [NavigatorPopHandler], and one back
  /// press is delivered to all of them, so an unguarded hidden tab would
  /// pop its own stack (or block the pop and keep the app from exiting).
  /// Hidden tabs therefore neither block the pop nor act on it; their
  /// stacks stay intact.
  final bool isActive;

  const TabNavigator({
    super.key,
    required this.rootScreen,
    required this.navigatorKey,
    this.customOnGenerateRoute,
    this.observers,
    this.isActive = true,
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
    // Only where there is a room do things go along to the next page.
    final flies =
        hasRoomBehind(context) &&
        !MediaQuery.disableAnimationsOf(context);
    // Let system back pop a route pushed inside this tab instead of
    // exiting the app (#2074): the root Navigator only holds the tab
    // shell, so without this the back event never reaches the tab stack.
    // At a tab root `NavigatorPopHandler` lets the pop propagate, so
    // system back still exits the app there.
    return NavigatorPopHandler<Object?>(
      // `enabled: false` keeps a hidden tab from blocking the pop, but the
      // callback is still invoked when another handler blocks it, so the
      // action itself must be guarded too (#3366).
      enabled: widget.isActive,
      onPopWithResult: (result) {
        if (!widget.isActive) return;
        navigatorKey.currentState?.maybePop(result);
      },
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
