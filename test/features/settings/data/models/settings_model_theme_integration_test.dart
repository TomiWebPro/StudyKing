import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/constants/token_pricing_config.dart';
import 'package:studyking/features/settings/data/models/llm_models.dart';
import 'package:studyking/features/settings/data/models/settings_model.dart';

void main() {
  group('LLMSettingsModel widget integration', () {
    tearDown(TokenPricingConfig.clearModelPricing);

    testWidgets('notifies listeners and updates widget text', (tester) async {
      final model = LLMSettingsModel();

      await tester.pumpWidget(
        MaterialApp(
          home: AnimatedBuilder(
            animation: model,
            builder: (context, _) =>
                Text(model.lastCost == null ? 'no pricing' : 'has pricing'),
          ),
        ),
      );

      expect(find.text('no pricing'), findsOneWidget);
      model.setModelPricing(
        'widget-model',
        const ModelPrice(
          modelId: 'widget-model',
          inputPrice: 0.5,
          outputPrice: 1.0,
          cacheReadPrice: 0.1,
          contextWindow: 8192,
        ),
      );
      await tester.pump();

      expect(find.text('has pricing'), findsOneWidget);
    });
  });
}
