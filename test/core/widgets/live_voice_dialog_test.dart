import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/providers/llm_providers.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/live_voice.dart';
import 'package:studyking/core/widgets/live_voice_dialog.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class _Call extends ChangeNotifier implements LiveVoice {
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
                onPressed: () =>
                    showLiveVoice(context, ref, [], topic: 'Math', call: true),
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
                    lesson: LiveLesson(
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
}
