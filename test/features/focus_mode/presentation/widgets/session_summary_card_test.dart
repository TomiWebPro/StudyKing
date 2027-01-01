import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/widgets/r99/r99_ledger.dart';
import 'package:studyking/features/focus_mode/data/models/focus_session_model.dart';
import 'package:studyking/features/focus_mode/presentation/widgets/session_summary_card.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import '../../../../helpers/navigator_observer_helper.dart';

TestNavigatorObserver? testNavigatorObserver;

Widget _buildTestApp(Widget widget) {
  return MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    navigatorObservers: testNavigatorObserver != null ? [testNavigatorObserver!] : [],
    home: Scaffold(
      body: widget,
    ),
  );
}

Session _session({
  required String id,
  required DateTime startTime,
  int plannedDurationMinutes = 25,
  int actualDurationMs = 1500000,
  bool completed = true,
  SessionStatus? status,
}) {
  return Session(
    id: id,
    studentId: 'student-1',
    startTime: startTime,
    endTime: completed ? startTime.add(Duration(milliseconds: actualDurationMs)) : null,
    plannedDurationMinutes: plannedDurationMinutes,
    actualDurationMs: actualDurationMs,
    completed: completed,
    status: status ?? (completed ? SessionStatus.completed : SessionStatus.planned),
    type: SessionType.focus,
  );
}

void main() {
  group('SessionSummaryCard', () {
    setUp(() {
      testNavigatorObserver = TestNavigatorObserver();
    });

    tearDown(() {
      testNavigatorObserver = null;
    });
    testWidgets('renders Focus Time title', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        const SessionSummaryCard(),
      ));

      expect(find.text('Focus Time'), findsOneWidget);
    });

    testWidgets('each recent row announces its status (#3923)', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(_buildTestApp(
        SessionSummaryCard(recentSessions: [
          _session(id: 'a', startTime: DateTime(2026, 1, 1, 9)),
          _session(
            id: 'b',
            startTime: DateTime(2026, 1, 1, 10),
            completed: false,
            status: SessionStatus.cancelled,
          ),
        ]),
      ));

      expect(find.bySemanticsLabel(RegExp('Completed')), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('Cancelled')), findsOneWidget);
      handle.dispose();
    });

    testWidgets('renders today duration', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        const SessionSummaryCard(
          todayStats: {'totalMs': 3600000},
        ),
      ));

      expect(find.text('1h 0m 0s'), findsOneWidget);
    });

    testWidgets('renders today duration in minutes when < 1 hour', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        const SessionSummaryCard(
          todayStats: {'totalMs': 1500000},
        ),
      ));

      expect(find.text('25m 0s'), findsOneWidget);
    });

    testWidgets('renders weekly duration', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        const SessionSummaryCard(
          weeklyMs: 7200000,
        ),
      ));

      expect(find.text('2h 0m 0s'), findsOneWidget);
    });

    testWidgets('renders session counts', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        const SessionSummaryCard(
          todayStats: {
            'totalMs': 3600000,
            'completedSessions': 3,
            'totalSessions': 5,
          },
        ),
      ));

      expect(find.text('3/5'), findsOneWidget);
    });

    testWidgets('renders default values when stats is null', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        const SessionSummaryCard(),
      ));

      expect(find.text('0s'), findsAtLeast(1));
    });

    testWidgets('renders default values when stats map is empty', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        const SessionSummaryCard(todayStats: {}),
      ));

      expect(find.text('0s'), findsAtLeast(1));
      expect(find.text('0/0'), findsOneWidget);
    });

    testWidgets('shows recent sessions', (tester) async {
      final now = DateTime(2026, 5, 14, 10, 30);
      final sessions = [
        _session(
          id: 's1',
          startTime: now,
          plannedDurationMinutes: 25,
          actualDurationMs: 1500000,
          completed: true,
        ),
      ];

      await tester.pumpWidget(_buildTestApp(
        SessionSummaryCard(recentSessions: sessions),
      ));

      expect(find.text('Recent Sessions'), findsOneWidget);
      expect(find.text('25m 0s / 25m 0s'), findsOneWidget);
    });

    testWidgets('shows incomplete session in recent list', (tester) async {
      final now = DateTime(2026, 5, 14, 10, 30);
      final sessions = [
        _session(
          id: 's1',
          startTime: now,
          plannedDurationMinutes: 25,
          actualDurationMs: 600000,
          completed: false,
        ),
      ];

      await tester.pumpWidget(_buildTestApp(
        SessionSummaryCard(recentSessions: sessions),
      ));

      expect(find.text('10m 0s / 25m 0s'), findsOneWidget);
    });

    testWidgets('limits recent sessions to 3', (tester) async {
      final now = DateTime(2026, 5, 14);
      final sessions = List.generate(
        5,
        (i) => _session(
          id: 's$i',
          startTime: now,
          plannedDurationMinutes: 25,
          actualDurationMs: 1500000,
          completed: true,
        ),
      );

      await tester.pumpWidget(_buildTestApp(
        SessionSummaryCard(recentSessions: sessions),
      ));

      expect(find.byIcon(Icons.check_circle), findsNWidgets(4));
    });

    testWidgets('hides recent sessions section when empty', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        const SessionSummaryCard(),
      ));

      expect(find.text('Recent Sessions'), findsNothing);
    });

    testWidgets('renders narrow layout with MetricCards wrapping', (tester) async {
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(size: Size(300, 600)),
          child: _buildTestApp(
            const SessionSummaryCard(
              todayStats: {
                'totalMs': 3600000,
                'completedSessions': 2,
                'totalSessions': 3,
              },
              weeklyMs: 7200000,
            ),
          ),
        ),
      );

      expect(find.text('1h 0m 0s'), findsOneWidget);
      expect(find.text('2h 0m 0s'), findsOneWidget);
      expect(find.text('2/3'), findsOneWidget);
    });

    testWidgets('shows session time with hours in recent list', (tester) async {
      final now = DateTime(2026, 5, 14, 10, 30);
      final sessions = [
        _session(
          id: 's1',
          startTime: now,
          plannedDurationMinutes: 90,
          actualDurationMs: 5400000,
          completed: true,
        ),
      ];

      await tester.pumpWidget(_buildTestApp(
        SessionSummaryCard(recentSessions: sessions),
      ));

      expect(find.text('1h 30m 0s / 1h 30m 0s'), findsOneWidget);
    });

    testWidgets('shows practice performance section when lastPracticeSession provided', (tester) async {
      final focusSession = FocusSession(
        id: 'fs1',
        studentId: 'student-1',
        startTime: DateTime(2026, 5, 14, 10, 0),
        endTime: DateTime(2026, 5, 14, 10, 30),
        durationMinutes: 30,
        questionsAnswered: 10,
        correctAnswers: 7,
        accuracy: 0.7,
        subjectIds: ['sub-1'],
      );

      await tester.pumpWidget(_buildTestApp(
        SessionSummaryCard(
          lastPracticeSession: focusSession,
        ),
      ));

      expect(find.text('Practice'), findsOneWidget);
      expect(find.text('10'), findsOneWidget);
      expect(find.text('7/10'), findsOneWidget);
    });

    testWidgets('shows mastery delta with resolved topic titles', (tester) async {
      final focusSession = FocusSession(
        id: 'fs1',
        studentId: 'student-1',
        startTime: DateTime(2026, 5, 14, 10, 0),
        endTime: DateTime(2026, 5, 14, 10, 30),
        durationMinutes: 30,
        questionsAnswered: 10,
        correctAnswers: 7,
        accuracy: 0.7,
        masteryChanges: const {'topic-uuid-1': 0.2},
      );

      await tester.pumpWidget(_buildTestApp(
        SessionSummaryCard(
          lastPracticeSession: focusSession,
          topicTitles: const {'topic-uuid-1': 'Cell Biology'},
        ),
      ));

      expect(find.text('Cell Biology: +20.0%'), findsOneWidget);
      expect(find.textContaining('topic-uuid-1'), findsNothing);
    });

    testWidgets('hides practice performance when no lastPracticeSession', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        const SessionSummaryCard(),
      ));

      expect(find.text('Practice'), findsNothing);
    });

    testWidgets('shows practice performance with zero questions', (tester) async {
      final focusSession = FocusSession(
        id: 'fs1',
        studentId: 'student-1',
        startTime: DateTime(2026, 5, 14, 10, 0),
        durationMinutes: 25,
        questionsAnswered: 0,
        correctAnswers: 0,
        accuracy: 0.0,
      );

      await tester.pumpWidget(_buildTestApp(
        SessionSummaryCard(
          lastPracticeSession: focusSession,
        ),
      ));

      expect(find.text('Practice'), findsNothing);
    });

    testWidgets('shows session start time correctly', (tester) async {
      final now = DateTime(2026, 5, 14, 8, 5);
      final sessions = [
        _session(
          id: 's1',
          startTime: now,
          plannedDurationMinutes: 25,
          actualDurationMs: 1500000,
          completed: true,
        ),
      ];

      await tester.pumpWidget(_buildTestApp(
        SessionSummaryCard(recentSessions: sessions),
      ));

      expect(find.textContaining('8:05'), findsOneWidget);
    });

    testWidgets('shows correct icon for completed session', (tester) async {
      final now = DateTime(2026, 5, 14, 10, 30);
      final sessions = [
        _session(
          id: 's1',
          startTime: now,
          actualDurationMs: 1500000,
          completed: true,
        ),
      ];

      await tester.pumpWidget(_buildTestApp(
        SessionSummaryCard(recentSessions: sessions),
      ));

      expect(find.byIcon(Icons.check_circle), findsAtLeast(1));
    });

    testWidgets('shows schedule icon for a planned session', (tester) async {
      final now = DateTime(2026, 5, 14, 10, 30);
      final sessions = [
        _session(
          id: 's1',
          startTime: now,
          actualDurationMs: 600000,
          completed: false,
        ),
      ];

      await tester.pumpWidget(_buildTestApp(
        SessionSummaryCard(recentSessions: sessions),
      ));

      expect(find.byIcon(Icons.schedule), findsOneWidget);
      expect(find.byIcon(Icons.stop_circle_outlined), findsNothing);
    });

    testWidgets(
        'renders distinct icons for in-progress, planned and cancelled sessions (#2798)',
        (tester) async {
      final now = DateTime(2026, 5, 14, 10, 30);
      final sessions = [
        _session(
          id: 'running',
          startTime: now,
          actualDurationMs: 600000,
          completed: false,
          status: SessionStatus.inProgress,
        ),
        _session(
          id: 'upcoming',
          startTime: now.add(const Duration(hours: 1)),
          actualDurationMs: 0,
          completed: false,
          status: SessionStatus.planned,
        ),
        _session(
          id: 'cancelled',
          startTime: now.subtract(const Duration(hours: 1)),
          actualDurationMs: 0,
          completed: false,
          status: SessionStatus.cancelled,
        ),
      ];

      await tester.pumpWidget(_buildTestApp(
        SessionSummaryCard(recentSessions: sessions),
      ));

      expect(find.byIcon(Icons.timelapse), findsOneWidget);
      expect(find.byIcon(Icons.schedule), findsOneWidget);
      expect(find.byIcon(Icons.stop_circle_outlined), findsOneWidget);
    });

    testWidgets('1999: three figures of one size stand side by side on a phone',
        (tester) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(360, 800);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.archive1999Theme(brightness: Brightness.dark),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const Scaffold(
          body: SessionSummaryCard(
            todayStats: {'totalMs': 38155000, 'totalSessions': 8},
            weeklyMs: 38155000,
          ),
        ),
      ));
      expect(find.byType(R99Figure), findsNWidgets(3));
      final l10n = AppLocalizations.of(
        tester.element(find.byType(SessionSummaryCard)),
      )!;
      // The names stand on one line, so the numbers above are equally tall.
      final names = [l10n.today, l10n.thisWeek, l10n.sessionsLabel];
      expect(
        {for (final name in names) tester.getRect(find.text(name)).top.round()},
        hasLength(1),
      );
      // Eight sessions with time in them are no zero out of eight.
      expect(find.text('8'), findsOneWidget);
      expect(find.text('0/8'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('never shows the cancel icon for running or upcoming sessions (#2798)',
        (tester) async {
      final now = DateTime(2026, 5, 14, 10, 30);
      final sessions = [
        _session(
          id: 'running',
          startTime: now,
          completed: false,
          status: SessionStatus.inProgress,
        ),
        _session(
          id: 'upcoming',
          startTime: now.add(const Duration(hours: 1)),
          completed: false,
          status: SessionStatus.planned,
        ),
      ];

      await tester.pumpWidget(_buildTestApp(
        SessionSummaryCard(recentSessions: sessions),
      ));

      final cancelIcon = tester.widgetList<Icon>(find.byIcon(Icons.stop_circle_outlined));
      expect(cancelIcon, isEmpty);
      final errorIcons = tester
          .widgetList<Icon>(find.byType(Icon))
          .where((i) => i.color == Theme.of(tester.element(find.byType(SessionSummaryCard))).colorScheme.error);
      expect(errorIcons, isEmpty);
    });

    testWidgets('renders today stat with seconds format', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        const SessionSummaryCard(
          todayStats: {'totalMs': 45000},
        ),
      ));

      expect(find.text('45s'), findsOneWidget);
    });

    testWidgets('falls back to totalSeconds when totalMs absent', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        const SessionSummaryCard(
          todayStats: {'totalSeconds': 3600},
        ),
      ));

      expect(find.text('1h 0m 0s'), findsOneWidget);
    });

    testWidgets('totalMs takes precedence over totalSeconds', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        const SessionSummaryCard(
          todayStats: {
            'totalMs': 1800000,
            'totalSeconds': 3600,
          },
        ),
      ));

      expect(find.text('30m 0s'), findsOneWidget);
    });

    testWidgets('session with null plannedDurationMinutes', (tester) async {
      final now = DateTime(2026, 5, 14, 10, 30);
      final sessions = [
        Session(
          id: 's1',
          studentId: 'student-1',
          startTime: now,
          actualDurationMs: 1500000,
          completed: true,
          type: SessionType.focus,
        ),
      ];

      await tester.pumpWidget(_buildTestApp(
        SessionSummaryCard(recentSessions: sessions),
      ));

      expect(find.text('25m 0s / 0s'), findsOneWidget);
    });

    testWidgets('narrow layout adjusts MetricCard widths', (tester) async {
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(size: Size(350, 600)),
          child: _buildTestApp(
            const SessionSummaryCard(
              todayStats: {
                'totalMs': 3600000,
                'completedSessions': 2,
                'totalSessions': 3,
              },
              weeklyMs: 7200000,
            ),
          ),
        ),
      );

      expect(find.text('1h 0m 0s'), findsOneWidget);
      expect(find.text('2h 0m 0s'), findsOneWidget);
      expect(find.text('2/3'), findsOneWidget);
    });

    testWidgets('session with null planned and short duration', (tester) async {
      final now = DateTime(2026, 5, 14, 10, 30);
      final sessions = [
        Session(
          id: 's1',
          studentId: 'student-1',
          startTime: now,
          actualDurationMs: 30000,
          completed: false,
          type: SessionType.focus,
        ),
      ];

      await tester.pumpWidget(_buildTestApp(
        SessionSummaryCard(recentSessions: sessions),
      ));

      expect(find.text('30s / 0s'), findsOneWidget);
    });
  });
}
