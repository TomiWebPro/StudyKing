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
        Directionality(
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
      );

      expect(find.byType(FadeTransition), findsOneWidget);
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
      expect(captured!.topicId, 't1');
    });
  });
}
