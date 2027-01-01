import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/providers/shared_providers.dart' show l10nProvider;
import 'package:studyking/features/mentor/presentation/mentor_screen.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'mentor_screen_test_helpers.dart';

/// #1469: MentorScreen used to pin the first MentorService forever, so a
/// locale/API-key/provider change left it talking through a disposed
/// LlmService with a stale locale. The screen must adopt the rebuilt service.
void main() {
  group('MentorScreen - mentor service rebuild', () {
    testWidgets('adopts the rebuilt MentorService after a locale switch',
        (tester) async {
      final llm = FakeLlmService();
      await tester.pumpWidget(buildMentorTestApp(llmService: llm));
      await tester.pumpAndSettle();

      Future<void> sendAndWait(String text, int expectedReplies) async {
        await tester.enterText(find.byType(TextField), text);
        await tester.pump();
        await tester.tap(find.byIcon(Icons.send_rounded));
        for (var i = 0; i < 60; i++) {
          await tester.pump(const Duration(milliseconds: 50));
          if (find.text('Mentor response').evaluate().length >=
              expectedReplies) {
            break;
          }
        }
      }

      await sendAndWait('Hello', 1);
      expect(
        llm.lastSystemPrompt,
        contains(
          lookupAppLocalizations(const Locale('en')).mentorSystemPrompt,
        ),
      );

      // Switching the locale rebuilds mentorServiceProvider (it watches
      // l10nProvider); the screen must listen and adopt the new instance.
      final container = ProviderScope.containerOf(
        tester.element(find.byType(MentorScreen)),
        listen: false,
      );
      container.read(l10nProvider.notifier).state =
          lookupAppLocalizations(const Locale('es'));
      await tester.pumpAndSettle();

      await sendAndWait('Hola', 2);
      expect(
        llm.lastSystemPrompt,
        contains(
          lookupAppLocalizations(const Locale('es')).mentorSystemPrompt,
        ),
        reason: 'the screen kept the pre-switch MentorService (#1469)',
      );

      // Drain the throttle timer started after the last reply.
      await tester.pump(const Duration(seconds: 3));
    });
  });
}
