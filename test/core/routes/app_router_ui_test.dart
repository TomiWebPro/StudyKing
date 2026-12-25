import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/routes/app_router.dart';
import 'package:studyking/core/widgets/not_found_screen.dart';
import 'package:studyking/features/teaching/presentation/tutor_screen.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

void main() {
  group('_materialPageRoute (tested indirectly via onGenerateRoute)', () {
    testWidgets('transitionsBuilder produces FadeTransition widget',
        (tester) async {
      final route = onGenerateRoute(const RouteSettings(
        name: AppRoutes.settings,
      )) as PageRouteBuilder;

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(),
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Builder(
              builder: (context) {
                final animation = AnimationController(
                  vsync: tester,
                  value: 1,
                );
                final secondaryAnimation = AnimationController(
                  vsync: tester,
                  value: 1,
                );
                return route.transitionsBuilder(
                  context,
                  animation,
                  secondaryAnimation,
                  const Text('child'),
                );
              },
            ),
          ),
        ),
      );

      expect(find.byType(FadeTransition), findsOneWidget);
    });

    testWidgets(
        'transitionsBuilder returns child directly when animations are disabled',
        (tester) async {
      final route = onGenerateRoute(const RouteSettings(
        name: AppRoutes.settings,
      )) as PageRouteBuilder;

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData().copyWith(disableAnimations: true),
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Builder(
              builder: (context) {
                final animation = AnimationController(
                  vsync: tester,
                  value: 0,
                );
                final secondaryAnimation = AnimationController(
                  vsync: tester,
                  value: 1,
                );
                return route.transitionsBuilder(
                  context,
                  animation,
                  secondaryAnimation,
                  const Text('child'),
                );
              },
            ),
          ),
        ),
      );

      expect(find.text('child'), findsOneWidget);
      expect(find.byType(FadeTransition), findsNothing);
    });

    testWidgets('error route transitionsBuilder honors reduce-motion',
        (tester) async {
      final route = onGenerateRoute(const RouteSettings(
        name: AppRoutes.subjectDetail,
      )) as PageRouteBuilder;

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData().copyWith(disableAnimations: true),
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Builder(
              builder: (context) {
                final animation = AnimationController(
                  vsync: tester,
                  value: 0,
                );
                return route.transitionsBuilder(
                  context,
                  animation,
                  animation,
                  const Text('error-child'),
                );
              },
            ),
          ),
        ),
      );

      expect(find.text('error-child'), findsOneWidget);
      expect(find.byType(FadeTransition), findsNothing);
    });

    testWidgets(
        'pushing a route under disableAnimations shows the page at full opacity on the first pump',
        (tester) async {
      await tester.pumpWidget(_appWithDisabledAnimations());
      // MaterialApp's own page-transition theme contributes FadeTransitions
      // at opacity 1.0 for the home route; the pushed route must add none
      // (with animations enabled it would add one at opacity 0.0).
      final baselineFades = find.byType(FadeTransition).evaluate().length;

      await tester.tap(find.text('push'));
      // The Navigator needs one frame to install the route and the next
      // to build its page; on that first built frame the page must
      // already be at full opacity, with no fade-in widget added.
      await tester.pump();
      await tester.pump();

      expect(find.byType(NotFoundScreen), findsOneWidget);
      final fades = tester.widgetList<FadeTransition>(
        find.byType(FadeTransition),
      );
      expect(fades.length, baselineFades);
      expect(fades.every((f) => f.opacity.value == 1.0), isTrue);
    });

    testWidgets(
        'pushing the error route under disableAnimations shows the page at full opacity on the first pump',
        (tester) async {
      await tester.pumpWidget(_appWithDisabledAnimations());
      final baselineFades = find.byType(FadeTransition).evaluate().length;

      await tester.tap(find.text('push-error'));
      await tester.pump();
      await tester.pump();

      expect(find.byType(NotFoundScreen), findsOneWidget);
      final fades = tester.widgetList<FadeTransition>(
        find.byType(FadeTransition),
      );
      expect(fades.length, baselineFades);
      expect(fades.every((f) => f.opacity.value == 1.0), isTrue);
    });

    testWidgets('error route pageBuilder produces NotFoundScreen',
        (tester) async {
      final route = onGenerateRoute(const RouteSettings(
        name: AppRoutes.subjectDetail,
      )) as PageRouteBuilder;

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) {
              final animation = AnimationController(
                vsync: tester,
                value: 0,
              );
              return route.pageBuilder(context, animation, animation);
            },
          ),
        ),
      );

      expect(find.byType(NotFoundScreen), findsOneWidget);
    });

    testWidgets(
        'tutor route forwards contextQuestionId to TutorScreen (#2073)',
        (tester) async {
      final route = onGenerateRoute(
        const RouteSettings(
          name: AppRoutes.tutor,
          arguments: TutorArgs(
            topicId: 't1',
            topicTitle: 'Algebra',
            subjectId: 's1',
            initialPrompt: 'I am stuck on this question',
            contextQuestionId: 'q42',
            lessonId: 'l9',
          ),
        ),
      ) as PageRouteBuilder;

      TutorScreen? captured;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              final animation = AnimationController(vsync: tester);
              addTearDown(animation.dispose);
              final page = route.pageBuilder(context, animation, animation);
              // Capture only: mounting TutorScreen would run its init.
              captured = page as TutorScreen;
              return const SizedBox();
            },
          ),
        ),
      );

      expect(captured, isNotNull);
      expect(captured!.contextQuestionId, 'q42');
      expect(captured!.initialPrompt, 'I am stuck on this question');
      expect(captured!.lessonId, 'l9');
      expect(captured!.topicId, 't1');
    });
  });

  group('malformed string arguments fall back to NotFoundScreen (#1552)', () {
    final routes = <String>[
      AppRoutes.contentLibrary,
      AppRoutes.sourceDetail,
      AppRoutes.questionBank,
      AppRoutes.flashcards,
    ];
    final malformed = <Object>[
      42,
      <String, dynamic>{'id': 'x'},
    ];

    for (final routeName in routes) {
      for (final argument in malformed) {
        testWidgets("$routeName with ${argument.runtimeType}", (tester) async {
          final route = onGenerateRoute(RouteSettings(
            name: routeName,
            arguments: argument,
          )) as PageRouteBuilder;

          await tester.pumpWidget(
            MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Builder(
                builder: (context) {
                  final animation = AnimationController(vsync: tester);
                  addTearDown(animation.dispose);
                  return route.pageBuilder(context, animation, animation);
                },
              ),
            ),
          );

          expect(find.byType(NotFoundScreen), findsOneWidget);
        });
      }
    }
  });
}

Widget _appWithDisabledAnimations() {
  return MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: true),
      child: child!,
    ),
    onGenerateRoute: onGenerateRoute,
    home: Builder(
      builder: (context) => Column(
        children: [
          TextButton(
            onPressed: () =>
                Navigator.of(context).pushNamed('/unknown-route-1074'),
            child: const Text('push'),
          ),
          TextButton(
            onPressed: () =>
                Navigator.of(context).pushNamed(AppRoutes.subjectDetail),
            child: const Text('push-error'),
          ),
        ],
      ),
    ),
  );
}
