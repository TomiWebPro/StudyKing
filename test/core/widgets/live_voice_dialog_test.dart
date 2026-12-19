import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/providers/llm_providers.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/live_voice.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/core/widgets/live_voice_dialog.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class _FixedClock implements Clock {
  _FixedClock(this.fixed);

  DateTime fixed;

  void advance(Duration by) => fixed = fixed.add(by);

  @override
  DateTime now() => fixed;
}

class _Call extends ChangeNotifier implements LiveVideo {
  @override
  bool sharing = false;
  @override
  bool get videoBusy => false;
  @override
  bool sharingScreen = false;
  String? selected;
  @override
  Future<List<ScreenChoice>?> screenChoices() async => [
    (id: '42', label: 'Algebra notes', window: true),
  ];
  @override
  Future<Result<void>> toggleVideo({
    bool screen = false,
    String? sourceId,
  }) async {
    sharingScreen = screen && !sharing;
    selected = sourceId;
    sharing = !sharing;
    notifyListeners();
    return Result.success(null);
  }

  @override
  String get name => 'Test voice';
  @override
  String get caption => 'Try dividing';
  @override
  LivePhase phase = LivePhase.ready;
  @override
  bool muted = false;
  @override
  List<SpokenTurn> get transcript => [];
  int starts = 0;
  @override
  Future<Result<void>> start(LiveLesson lesson) async {
    starts++;
    phase = LivePhase.active;
    notifyListeners();
    return Result.success(null);
  }

  @override
  Future<Result<void>> stop() async {
    phase = LivePhase.ended;
    return Result.success(null);
  }

  @override
  Result<void> toggleMute() {
    muted = !muted;
    notifyListeners();
    return Result.success(null);
  }
}

void main() {
  testWidgets('cancelling consent does not start capture', (tester) async {
    final session = _Call();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [liveVoiceFactoryProvider.overrideWithValue(() => session)],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) => TextButton(
                onPressed: () => showLiveVoice(
                  context,
                  ref,
                  [],
                  clock: _FixedClock(DateTime.utc(2026, 1, 1, 12)),
                  topic: 'Math',
                  call: true,
                ),
                child: const Text('Call'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Call'));
    await tester.pumpAndSettle();
    expect(find.textContaining('lesson history'), findsOneWidget);
    expect(session.phase, LivePhase.ready);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(session.starts, 0);
    expect(session.phase, LivePhase.ended);
  });

  for (final reason in ['hang-up', 'background', 'deadline']) {
    testWidgets('mute and release on $reason', (tester) async {
      final call = _Call();
      final clock = _FixedClock(DateTime.utc(2026, 1, 1, 12));
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => LiveVoiceDialog(
                    session: call,
                    clock: clock,
                    lesson: LiveLesson(
                      clock: clock,
                      locale: 'en',
                      topic: 'Algebra',
                      deadline: reason == 'deadline' ? DateTime(2020) : null,
                      messages: [],
                    ),
                  ),
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(find.text('Try dividing'), findsOneWidget);
      if (reason == 'hang-up') {
        await tester.tap(find.text('Share camera'));
        await tester.pump();
        expect(call.sharing, isFalse);
        expect(find.textContaining('bystanders'), findsOneWidget);
        await tester.tap(find.text('Share camera'));
        await tester.pump();
        expect(call.sharing, isTrue);
        await tester.tap(find.text('Stop camera'));
        await tester.pump();
        expect(call.sharing, isFalse);
      }
      if (reason == 'background') {
        await tester.tap(find.text('Share screen'));
        await tester.pumpAndSettle();
        expect(call.sharing, isFalse);
        await tester.tap(find.text('Start sharing'));
        await tester.pumpAndSettle();
        expect(call.sharing, isFalse);
        await tester.tap(find.text('Algebra notes'));
        await tester.pumpAndSettle();
        expect(call.selected, '42');
        expect(call.sharingScreen, isTrue);
        expect(find.text('Share camera'), findsNothing);
        await tester.tap(find.text('Stop sharing'));
        await tester.pumpAndSettle();
        expect(call.sharing, isFalse);
      }
      await tester.tap(find.text('Mute'));
      await tester.pump();
      expect(call.muted, true);
      expect(find.text('Unmute'), findsOneWidget);
      if (reason == 'deadline') {
        await tester.pump(const Duration(seconds: 1));
      } else if (reason == 'background') {
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
      } else {
        await tester.tap(find.text('End call'));
      }
      await tester.pumpAndSettle();
      expect(call.phase, LivePhase.ended);
      expect(find.text('Open'), findsOneWidget);
    });
  }

  testWidgets('call ends only after the clock passes the deadline', (
    tester,
  ) async {
    final call = _Call();
    final clock = _FixedClock(DateTime.utc(2026, 1, 1, 12));
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => LiveVoiceDialog(
                  session: call,
                  clock: clock,
                  lesson: LiveLesson(
                    clock: clock,
                    locale: 'en',
                    topic: 'Algebra',
                    deadline: clock.now().add(const Duration(minutes: 1)),
                    messages: [],
                  ),
                ),
              ),
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Open'), findsNothing);
    expect(call.phase, isNot(LivePhase.ended));

    clock.advance(const Duration(minutes: 2));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(call.phase, LivePhase.ended);
    expect(find.text('Open'), findsOneWidget);
  });
}
