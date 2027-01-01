import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/providers/shared_providers.dart';
import 'package:studyking/core/widgets/settings_load_error_banner.dart';
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'package:studyking/features/settings/data/models/settings_update.dart';
import 'package:studyking/features/settings/data/repositories/settings_repository.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

/// Fails the first settings read, then succeeds.
class _FailingThenOkSettingsRepository extends SettingsRepository {
  int getSettingsCallCount = 0;

  @override
  Future<Result<SettingsBox>> getSettings() async {
    getSettingsCallCount++;
    if (getSettingsCallCount == 1) {
      return Result.failure('settings box not open');
    }
    return Result.success(SettingsBox(selectedModel: 'recovered'));
  }

  @override
  Future<Result<void>> updateSettings(SettingsUpdate update) async {
    return Result.success(null);
  }
}

void main() {
  testWidgets(
    'renders a failed settings load as an error with retry, and hides '
    'after a successful retry (#2646)',
    (tester) async {
      final repo = _FailingThenOkSettingsRepository();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [settingsRepositoryProvider.overrideWithValue(repo)],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const Scaffold(body: SettingsLoadErrorBanner()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final l10n = lookupAppLocalizations(const Locale('en'));
      expect(find.text(l10n.settingsLoadFailedUsingDefaults), findsOneWidget);
      expect(find.text(l10n.retry), findsOneWidget);

      await tester.tap(find.text(l10n.retry));
      await tester.pumpAndSettle();

      expect(repo.getSettingsCallCount, 2);
      expect(find.text(l10n.settingsLoadFailedUsingDefaults), findsNothing);
      expect(find.text(l10n.retry), findsNothing);
    },
  );
}
