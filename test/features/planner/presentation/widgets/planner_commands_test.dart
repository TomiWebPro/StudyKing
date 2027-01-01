import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/planner/presentation/widgets/planner_commands.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

void main() {
  for (final command in PlannerCommand.values) {
    testWidgets('${command.name} is confirmed or cancelled', (tester) async {
      final answers = <bool>[];
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async => answers.add(
                await confirmPlannerCommand(context, command, extraDays: 2),
              ),
              child: const Text('run'),
            ),
          ),
        ),
      );
      for (final confirm in [false, true]) {
        await tester.tap(find.text('run'));
        await tester.pumpAndSettle();
        final buttons = find.descendant(
          of: find.byType(AlertDialog),
          matching: find.bySubtype<ButtonStyleButton>(),
        );
        await tester.tap(confirm ? buttons.last : buttons.first);
        await tester.pumpAndSettle();
      }
      expect(answers, [false, true]);
    });
  }
}
