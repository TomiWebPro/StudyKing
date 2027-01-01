import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/providers/app_providers.dart'
    show SettingsController;
import 'package:studyking/features/mentor/services/mentor_service.dart';
import 'package:studyking/features/mentor/services/mentor_wellbeing_service.dart';
import 'package:studyking/features/planner/data/models/engagement_nudge_model.dart';
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'package:studyking/features/teaching/data/models/conversation_message_model.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

import 'mentor_screen_test_helpers.dart';

/// Settings repository that reports the overwork alerts switch off, so the
/// screen's post-chat wellbeing path exercises the shared gate.
class _OverworkOffSettingsRepo extends FakeSettingsRepo {
  @override
  Future<Result<SettingsBox>> getSettings() async =>
      Result.success(SettingsBox(overworkAlertsEnabled: false));
}

/// Mentor service that records the gate it receives and applies it to a
/// real nudge record, mirroring the wellbeing service's cause-based check.
class _NudgeMentorService extends MentorService {
  _NudgeMentorService({
    this.unacted = const [],
    this.wellbeingMessages = const ['Overwork warning: take a break.'],
  }) : super(
          database: fakeMentorDatabaseService(),
          llmService: FakeLlmService(),
          masteryService: FakeMasteryGraphService(),
          progressTracker: FakeProgressTracker(),
          modelId: 'test-model',
          studentId: 'test-student',
          plannerService: FakePlannerService(),
          nudgeRepo: FakeNudgeRepo(),
          sessionRepository: FakeSessionRepo(),
          localeName: 'en',
        );

  final List<EngagementNudgeModel> unacted;
  final List<String> wellbeingMessages;
  final List<String> markedActed = [];
  int wellbeingCalls = 0;

  // Presentation-level stubs: this test is about what the screen renders
  // from nudges, not about repository wiring or LLM streaming.
  @override
  Future<Result<MentorInitStatus>> initialize() async =>
      Result.success(const MentorInitStatus());

  @override
  Stream<String> chat(String message) => Stream.value('Mentor response');

  @override
  Future<Result<List<EngagementNudgeModel>>> getUnactedNudges() async =>
      Result.success(unacted);

  @override
  Future<Result<void>> markNudgeActedUpon(String id) async {
    markedActed.add(id);
    return Result.success(null);
  }

  @override
  Future<Result<List<WellbeingNudgeMessage>>> checkWellbeingAndGenerateNudges({
    bool Function(EngagementNudgeModel nudge)? isNudgeEnabled,
  }) async {
    wellbeingCalls++;
    final record = EngagementNudgeModel(
      id: 'overwork_1_test-student',
      studentId: 'test-student',
      nudgeType: 'overwork',
      message: wellbeingMessages.isEmpty ? '' : wellbeingMessages.first,
    );
    if (isNudgeEnabled != null && !isNudgeEnabled(record)) {
      return Result.success([]);
    }
    return Result.success([
      for (var i = 0; i < wellbeingMessages.length; i++)
        (id: 'wellbeing-$i', message: wellbeingMessages[i]),
    ]);
  }
}

EngagementNudgeModel _nudge(String id, String message) => EngagementNudgeModel(
      id: id,
      studentId: 'test-student',
      nudgeType: 'overwork',
      message: message,
    );

void main() {
  final l10n = lookupAppLocalizations(const Locale('en'));

  testWidgets(
      'a nudge whose text is already in chat history is not rendered again '
      '(#2801)', (tester) async {
    final service = _NudgeMentorService(
      unacted: [_nudge('nudge-1', 'Take a break now')],
    );
    // Older builds persisted nudge text into conversation memory; the
    // history entry is loaded before the while-away block is built.
    service.memory.messages.add(ConversationMessage(
      id: 'history-1',
      sessionId: 'mentor',
      role: MessageRole.mentor,
      type: MessageType.text,
      content: 'Take a break now',
      timestamp: DateTime.now(),
    ));

    await tester.pumpWidget(buildMentorTestApp(mentorService: service));
    await tester.pumpAndSettle();

    expect(find.text('Take a break now'), findsOneWidget);
    expect(find.text(l10n.whileYouWereAway), findsNothing,
        reason: 'nothing new to show, so no while-away block');
    expect(service.markedActed, contains('nudge-1'),
        reason: 'the deduped record is consumed, not fetched forever');
  });

  testWidgets(
      'with the overwork sub-toggle off a post-chat wellbeing nudge is not '
      'appended (#2800)', (tester) async {
    final service = _NudgeMentorService(
      wellbeingMessages: ['Overwork warning: take a break.'],
    );
    await tester.pumpWidget(buildMentorTestApp(
      mentorService: service,
      settingsController: SettingsController(
        _OverworkOffSettingsRepo(),
        initialSettings: SettingsBox(overworkAlertsEnabled: false),
      ),
    ));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'Hello mentor');
    await tester.pump();
    await tester.tap(find.byIcon(Icons.send_rounded));
    for (var i = 0; i < 120; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      if (service.wellbeingCalls > 0) break;
    }
    await tester.pump();

    expect(service.wellbeingCalls, greaterThan(0),
        reason: 'the post-chat wellbeing path ran');
    expect(find.text('Overwork warning: take a break.'), findsNothing,
        reason: 'the shared gate dropped the disabled overwork category');
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('with default settings the same nudge is appended',
      (tester) async {
    final service = _NudgeMentorService(
      wellbeingMessages: ['Overwork warning: take a break.'],
    );
    await tester.pumpWidget(buildMentorTestApp(mentorService: service));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'Hello mentor');
    await tester.pump();
    await tester.tap(find.byIcon(Icons.send_rounded));
    for (var i = 0; i < 120; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      if (service.wellbeingCalls > 0) break;
    }
    await tester.pump();

    expect(find.text('Mentor response'), findsOneWidget, reason: 'the chat reply rendered before post-chat intents ran');
    expect(find.text('Overwork warning: take a break.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
  });
}
