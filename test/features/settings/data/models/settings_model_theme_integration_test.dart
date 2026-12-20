import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/settings/data/models/settings_model.dart';

void main() {
  group('LLMSettingsModel widget integration', () {
    testWidgets('notifies listeners and updates widget text', (tester) async {
      final model = LLMSettingsModel();

      await tester.pumpWidget(
        MaterialApp(
          home: AnimatedBuilder(
            animation: model,
            builder: (context, _) => Text(model.usageHistory.isEmpty ? 'no usage' : 'has usage'),
          ),
        ),
      );

      expect(find.text('no usage'), findsOneWidget);
      model.addUsageRecord(UsageRecord(
        id: 'widget-record',
        timestamp: DateTime.now(),
        provider: 'openrouter',
        modelId: 'm',
        inputTokens: 10,
        outputTokens: 5,
        totalCost: 0.001,
      ));
      await tester.pump();

      expect(find.text('has usage'), findsOneWidget);
    });
  });
}
