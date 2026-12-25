import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/utils/date_utils.dart';
import 'package:studyking/features/planner/data/models/pending_action_model.dart';
import 'package:studyking/features/planner/presentation/widgets/pending_action_card.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

void main() {
  Widget buildApp(Widget widget) {
    return MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('en'),
      home: Scaffold(body: widget),
    );
  }

  group('PendingActionCard', () {
    testWidgets('a proposed booking shows its time and duration (#3980)',
        (tester) async {
      await tester.pumpWidget(buildApp(
        PendingActionCard(
          action: PendingActionModel(
            id: 'a0',
            studentId: 's1',
            actionType: 'schedule',
            topicTitle: 'Algebra',
            payload: {
              'scheduledTime': DateTime(2027, 3, 4, 15, 30).toIso8601String(),
              'durationMinutes': 45,
            },
          ),
          onAccept: () {},
          onDismiss: () {},
        ),
      ));

      expect(find.text('Algebra'), findsOneWidget);
      expect(find.textContaining('45'), findsOneWidget);
      expect(find.textContaining('2027'), findsOneWidget);
    });

    testWidgets('renders schedule action type with event icon', (tester) async {
      await tester.pumpWidget(buildApp(
        PendingActionCard(
          action: PendingActionModel(
            id: 'a1',
            studentId: 's1',
            actionType: 'schedule',
          ),
          onAccept: () {},
          onDismiss: () {},
        ),
      ));

      expect(find.text('Schedule a lesson'), findsOneWidget);
      expect(find.byIcon(Icons.event), findsOneWidget);
    });

    testWidgets('renders reschedule action type with event_busy icon', (tester) async {
      await tester.pumpWidget(buildApp(
        PendingActionCard(
          action: PendingActionModel(
            id: 'a2',
            studentId: 's1',
            actionType: 'reschedule',
          ),
          onAccept: () {},
          onDismiss: () {},
        ),
      ));

      expect(find.text('Reschedule lesson'), findsOneWidget);
      expect(find.byIcon(Icons.event_busy), findsOneWidget);
    });

    testWidgets('renders planAdjustment action type with tune icon', (tester) async {
      await tester.pumpWidget(buildApp(
        PendingActionCard(
          action: PendingActionModel(
            id: 'a3',
            studentId: 's1',
            actionType: 'planAdjustment',
          ),
          onAccept: () {},
          onDismiss: () {},
        ),
      ));

      expect(find.text('Plan adjustment suggested'), findsOneWidget);
      expect(find.byIcon(Icons.tune), findsOneWidget);
    });

    testWidgets('renders createPlan action with course and duration',
        (tester) async {
      await tester.pumpWidget(buildApp(
        PendingActionCard(
          action: PendingActionModel(
            id: 'a11',
            studentId: 's1',
            actionType: 'createPlan',
            topicTitle: 'Mathematics',
            payload: {
              'args': {
                'course': 'Mathematics',
                'daysValue': 7,
                'hoursValue': 2,
                'replaceExisting': false,
              },
              'expectedActivePlanId': '',
            },
          ),
          onAccept: () {},
          onDismiss: () {},
        ),
      ));

      expect(find.text('Create study plan'), findsOneWidget);
      expect(find.text('A 7-day plan for Mathematics'), findsOneWidget);
      expect(find.byIcon(Icons.playlist_add), findsOneWidget);
    });

    testWidgets('createPlan falls back to topic title on malformed payload',
        (tester) async {
      await tester.pumpWidget(buildApp(
        PendingActionCard(
          action: PendingActionModel(
            id: 'a12',
            studentId: 's1',
            actionType: 'createPlan',
            topicTitle: 'Chemistry',
            payload: const {'args': 'not-a-map'},
          ),
          onAccept: () {},
          onDismiss: () {},
        ),
      ));

      expect(find.text('Create study plan'), findsOneWidget);
      expect(find.text('Chemistry'), findsOneWidget);
    });

    testWidgets('renders unknown action type with fallback', (tester) async {
      await tester.pumpWidget(buildApp(
        PendingActionCard(
          action: PendingActionModel(
            id: 'a4',
            studentId: 's1',
            actionType: 'unknown_type',
          ),
          onAccept: () {},
          onDismiss: () {},
        ),
      ));

      expect(find.text('Action needed'), findsOneWidget);
      expect(find.byIcon(Icons.notifications), findsOneWidget);
    });

    testWidgets('shows topic title when provided', (tester) async {
      await tester.pumpWidget(buildApp(
        PendingActionCard(
          action: PendingActionModel(
            id: 'a5',
            studentId: 's1',
            actionType: 'schedule',
            topicTitle: 'Algebra Basics',
          ),
          onAccept: () {},
          onDismiss: () {},
        ),
      ));

      expect(find.text('Algebra Basics'), findsOneWidget);
    });

    testWidgets('hides topic title when empty', (tester) async {
      await tester.pumpWidget(buildApp(
        PendingActionCard(
          action: PendingActionModel(
            id: 'a6',
            studentId: 's1',
            actionType: 'schedule',
            topicTitle: '',
          ),
          onAccept: () {},
          onDismiss: () {},
        ),
      ));

      expect(find.byType(Column), findsWidgets);
    });

    testWidgets('calls onAccept when accept button tapped', (tester) async {
      bool accepted = false;
      await tester.pumpWidget(buildApp(
        PendingActionCard(
          action: PendingActionModel(
            id: 'a7',
            studentId: 's1',
            actionType: 'schedule',
          ),
          onAccept: () => accepted = true,
          onDismiss: () {},
        ),
      ));

      await tester.tap(find.byIcon(Icons.check_circle));
      expect(accepted, isTrue);
    });

    testWidgets('calls onDismiss when dismiss button tapped', (tester) async {
      bool dismissed = false;
      await tester.pumpWidget(buildApp(
        PendingActionCard(
          action: PendingActionModel(
            id: 'a8',
            studentId: 's1',
            actionType: 'schedule',
          ),
          onAccept: () {},
          onDismiss: () => dismissed = true,
        ),
      ));

      await tester.tap(find.byIcon(Icons.cancel_outlined));
      expect(dismissed, isTrue);
    });

    testWidgets('disables accept and dismiss while accepting',
        (tester) async {
      bool accepted = false;
      bool dismissed = false;
      await tester.pumpWidget(buildApp(
        PendingActionCard(
          action: PendingActionModel(
            id: 'a10',
            studentId: 's1',
            actionType: 'schedule',
          ),
          isAccepting: true,
          onAccept: () => accepted = true,
          onDismiss: () => dismissed = true,
        ),
      ));

      final acceptButton = tester.widget<IconButton>(
        find.ancestor(
          of: find.byTooltip('Accept'),
          matching: find.byType(IconButton),
        ),
      );
      final dismissButton = tester.widget<IconButton>(
          find.widgetWithIcon(IconButton, Icons.cancel_outlined));
      expect(acceptButton.onPressed, isNull);
      expect(dismissButton.onPressed, isNull);

      await tester.tap(find.byTooltip('Accept'), warnIfMissed: false);
      await tester.pump();
      expect(accepted, isFalse);
      expect(dismissed, isFalse);
    });

    testWidgets('renders dismiss and accept tooltips', (tester) async {
      await tester.pumpWidget(buildApp(
        PendingActionCard(
          action: PendingActionModel(
            id: 'a9',
            studentId: 's1',
            actionType: 'schedule',
          ),
          onAccept: () {},
          onDismiss: () {},
        ),
      ));

      expect(find.byTooltip('Accept'), findsOneWidget);
      expect(find.byTooltip('Dismiss'), findsOneWidget);
    });

    testWidgets('reschedule card shows localized time and duration',
        (tester) async {
      final time = DateTime(2026, 6, 1, 10, 0);
      await tester.pumpWidget(buildApp(
        PendingActionCard(
          action: PendingActionModel(
            id: 'a12',
            studentId: 's1',
            actionType: 'reschedule',
            topicTitle: 'Algebra',
            payload: {
              'scheduledTime': time.toIso8601String(),
              'durationMinutes': 45,
            },
          ),
          onAccept: () {},
          onDismiss: () {},
        ),
      ));

      expect(find.text('Reschedule lesson'), findsOneWidget);
      expect(find.text('Algebra'), findsOneWidget);
      expect(
        find.textContaining(localizedDateTime(time, 'en')),
        findsOneWidget,
      );
      expect(find.textContaining('45 minutes'), findsOneWidget);
    });

    testWidgets('disables accept button while accepting', (tester) async {
      var accepted = 0;
      await tester.pumpWidget(buildApp(
        PendingActionCard(
          action: PendingActionModel(
            id: 'a10',
            studentId: 's1',
            actionType: 'schedule',
          ),
          isAccepting: true,
          onAccept: () => accepted++,
          onDismiss: () {},
        ),
      ));

      final acceptButton = tester.widget<IconButton>(
        find.ancestor(
          of: find.byTooltip('Accept'),
          matching: find.byType(IconButton),
        ),
      );
      expect(acceptButton.onPressed, isNull);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      await tester.tap(find.byTooltip('Accept'), warnIfMissed: false);
      expect(accepted, 0);
    });

    testWidgets('accept button is enabled when not accepting', (tester) async {
      await tester.pumpWidget(buildApp(
        PendingActionCard(
          action: PendingActionModel(
            id: 'a11',
            studentId: 's1',
            actionType: 'schedule',
          ),
          onAccept: () {},
          onDismiss: () {},
        ),
      ));

      final acceptButton = tester.widget<IconButton>(
        find.ancestor(
          of: find.byTooltip('Accept'),
          matching: find.byType(IconButton),
        ),
      );
      expect(acceptButton.onPressed, isNotNull);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });
  });
}
