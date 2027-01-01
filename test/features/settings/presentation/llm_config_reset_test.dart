import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/constants/app_constants.dart';
import 'package:studyking/core/providers/app_providers.dart';
import 'package:studyking/core/providers/llm_providers.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/services/secure_api_key_service.dart';
import 'package:studyking/features/settings/presentation/llm_config_reset.dart';
import 'package:studyking/features/subjects/providers/subjects_revision_provider.dart';

void main() {
  testWidgets('resetLlmConfig clears credentials and rebuilds the LLM service',
      (tester) async {
    late WidgetRef capturedRef;
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(
        home: Consumer(builder: (context, ref, _) {
          capturedRef = ref;
          return const SizedBox();
        }),
      ),
    ));
    final container =
        ProviderScope.containerOf(tester.element(find.byType(SizedBox)));

    container.read(apiKeyProvider.notifier).state =
        const ApiCredential('sk-live');
    container.read(apiBaseUrlProvider.notifier).state =
        'https://custom.example/v1';
    container.read(llmProviderProvider.notifier).state = LlmProvider.openAI;
    container.read(selectedModelProvider.notifier).state = 'custom-model';
    container.read(jevApiKeyProvider.notifier).state = const ApiCredential('jev');
    container.read(backupApiKeyProvider.notifier).state =
        const ApiCredential('sk-backup');
    container.read(backupBaseUrlProvider.notifier).state =
        'https://backup.example/v1';
    container.read(backupModelProvider.notifier).state = 'backup-model';
    container.read(backupLlmProviderProvider.notifier).state =
        LlmProvider.ollama;

    // The non-autoDispose service is live with the old key before the reset.
    expect(container.read(llmServiceProvider).config.apiKey, 'sk-live');

    resetLlmConfig(capturedRef);

    expect(container.read(apiKeyProvider).isEmpty, isTrue);
    expect(container.read(jevApiKeyProvider).isEmpty, isTrue);
    expect(container.read(backupApiKeyProvider).isEmpty, isTrue);
    expect(container.read(apiBaseUrlProvider),
        ApiConfig.openRouterBaseUrlString);
    expect(container.read(backupBaseUrlProvider), isEmpty);
    expect(container.read(selectedModelProvider), isEmpty);
    expect(container.read(backupModelProvider), isEmpty);
    expect(container.read(llmProviderProvider), LlmProvider.openRouter);
    expect(container.read(backupLlmProviderProvider), LlmProvider.openRouter);
    // Behavioural assertion: the rebuilt service no longer carries the
    // deleted key.
    expect(container.read(llmServiceProvider).config.apiKey, isEmpty);
  });

  testWidgets('an account change tells the screens to load their subjects again',
      (tester) async {
    late WidgetRef capturedRef;
    await tester.pumpWidget(ProviderScope(
      child: Consumer(builder: (context, ref, _) {
        capturedRef = ref;
        return const SizedBox();
      }),
    ));
    final container =
        ProviderScope.containerOf(tester.element(find.byType(SizedBox)));
    expect(container.read(subjectsRevisionProvider), 0);

    invalidateAccountScopedProviders(capturedRef, 'student');

    expect(container.read(subjectsRevisionProvider), 1);
  });
}
