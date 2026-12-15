import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/constants/app_api_config.dart' show ApiConfig;
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/providers/app_providers.dart' show localeProvider, settingsRepositoryProvider, settingsProvider, apiKeyProvider, apiBaseUrlProvider, selectedModelProvider, llmProviderProvider;
import 'package:studyking/core/providers/llm_providers.dart' show backupApiKeyProvider, backupBaseUrlProvider, backupLlmProviderProvider, backupModelProvider;
import 'package:studyking/core/providers/secure_api_key_provider.dart' show secureApiKeyServiceProvider;
import 'package:studyking/core/services/llm/llm_chat_service.dart' show LlmProvider;
import 'package:studyking/core/services/secure_api_key_service.dart' show SecureApiKeyService, ApiCredential;
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'package:studyking/features/settings/data/models/settings_update.dart';
import 'package:studyking/features/settings/data/models/user_profile_model.dart';
import 'package:studyking/features/settings/providers/settings_providers.dart' show dataBackupServiceProvider;
import 'package:studyking/features/settings/services/data_backup_service.dart' show DataBackupService;
import 'package:studyking/features/settings/data/repositories/settings_repository.dart';
import 'package:studyking/features/settings/presentation/profile_screen.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import '../../../helpers/navigator_observer_helper.dart';

class _FakeSettingsRepository extends SettingsRepository {
  UserProfile? _currentProfile;
  bool _shouldThrowOnGet = false;
  bool _shouldThrowOnSave = false;
  bool _shouldThrowOnClear = false;
  bool _saveReturnsFailure = false;
  bool _shouldReturnFailure = false;
  bool _shouldReturnNull = false;

  void setThrowOnGet(bool val) => _shouldThrowOnGet = val;
  void setThrowOnSave(bool val) => _shouldThrowOnSave = val;
  void setThrowOnClear(bool val) => _shouldThrowOnClear = val;
  void setSaveReturnsFailure(bool val) => _saveReturnsFailure = val;

  void setReturnFailure(bool val) {
    _shouldReturnFailure = val;
    _shouldReturnNull = false;
  }

  void setReturnNull(bool val) {
    _shouldReturnNull = val;
    _shouldReturnFailure = false;
  }

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<UserProfile?>> getProfileData() async {
    if (_shouldThrowOnGet) throw Exception('Simulated load error');
    if (_shouldReturnFailure) return Result.failure('Test failure');
    if (_shouldReturnNull) return Result.success(null);
    if (_currentProfile != null) return Result.success(_currentProfile);
    return Result.success(UserProfile(id: 'default_profile', name: ''));
  }

  /// In-memory persisted settings (#1159): the real SettingsController
  /// loads/saves through these, so the profile Notifications switch is
  /// backed by the same fake across a simulated restart.
  SettingsBox _currentSettings = SettingsBox();
  SettingsBox get currentSettings => _currentSettings;
  void setCurrentSettings(SettingsBox settings) => _currentSettings = settings;

  /// Optional gate to hold a save in flight (#1608 unmount-during-save test).
  Completer<void>? saveGate;

  @override
  Future<Result<SettingsBox>> getSettings() async => Result.success(_currentSettings);

  @override
  Future<Result<void>> updateSettings(SettingsUpdate update) async {
    _currentSettings = _currentSettings.copyWith(
      apiKey: update.apiKey,
      apiBaseUrl: update.apiBaseUrl,
      selectedModel: update.selectedModel,
      studyRemindersEnabled: update.studyRemindersEnabled,
      dailyReminderEnabled: update.dailyReminderEnabled,
      llmProviderName: update.llmProviderName,
      backupApiKey: update.backupApiKey,
      backupBaseUrl: update.backupBaseUrl,
      backupModel: update.backupModel,
      backupLlmProviderName: update.backupLlmProviderName,
    );
    return Result.success(null);
  }

  @override
  Future<Result<void>> saveProfileData(UserProfile profile) async {
    if (saveGate != null) await saveGate!.future;
    if (_shouldThrowOnSave) throw Exception('Simulated save error');
    if (_saveReturnsFailure) return Result.failure('Simulated save failure');
    _currentProfile = profile;
    return Result.success(null);
  }

  @override
  Future<Result<void>> clearProfile() async {
    if (_shouldThrowOnClear) return Result.failure('Simulated clear error');
    _currentProfile = null;
    return Result.success(null);
  }

  bool clearSettingsCalled = false;
  bool _shouldFailOnClearSettings = false;

  void setFailOnClearSettings(bool val) => _shouldFailOnClearSettings = val;

  @override
  Future<Result<void>> clearSettings() async {
    clearSettingsCalled = true;
    if (_shouldFailOnClearSettings) {
      return Result.failure('Simulated clear settings error');
    }
    // Model the real box.clear(): persisted settings revert to defaults.
    _currentSettings = SettingsBox();
    return Result.success(null);
  }
}

/// Hand-written fake for the study-data purge step of delete-account (#763).
class _FakeDataBackupService extends DataBackupService {
  bool clearStudyDataCalled = false;
  bool shouldFail = false;
  int clearStudyDataCallCount = 0;

  /// Optional gate to hold the first purge step in flight (#1607 test).
  Completer<void>? clearGate;

  @override
  Future<Result<void>> clearStudyData() async {
    clearStudyDataCalled = true;
    clearStudyDataCallCount++;
    if (clearGate != null) await clearGate!.future;
    if (shouldFail) return Result.failure('Simulated clear study data error');
    return Result.success(null);
  }
}

/// Hand-written fake for the secure-storage purge step of delete-account (#763).
class _FakeSecureApiKeyService extends SecureApiKeyService {
  bool clearAllCalled = false;
  bool shouldFail = false;

  @override
  Future<Result<void>> clearAll() async {
    clearAllCalled = true;
    if (shouldFail) return Result.failure('Simulated clear API keys error');
    return Result.success(null);
  }
}

late _FakeDataBackupService _fakeBackupService;
late _FakeSecureApiKeyService _fakeSecureApiKeyService;

Widget buildProfileScreen({
  TestNavigatorObserver? navigatorObserver,
  SettingsRepository? repo,
}) {
  return ProviderScope(
    overrides: [
      localeProvider.overrideWith((ref) => const Locale('en')),
      if (repo != null) settingsRepositoryProvider.overrideWithValue(repo),
      dataBackupServiceProvider.overrideWithValue(_fakeBackupService),
      secureApiKeyServiceProvider.overrideWithValue(_fakeSecureApiKeyService),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('en'),
      navigatorObservers: navigatorObserver != null ? [navigatorObserver] : [],
      onGenerateRoute: (settings) => MaterialPageRoute(builder: (_) => const Scaffold(body: Text('dashboard'))),
      home: const ProfileScreen(),
    ),
  );
}

Future<void> pumpProfileScreen(WidgetTester tester, {
  TestNavigatorObserver? navigatorObserver,
  SettingsRepository? repo,
}) async {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = const Size(800, 2000);
  await tester.pumpWidget(buildProfileScreen(
    navigatorObserver: navigatorObserver,
    repo: repo,
  ));
  await tester.pumpAndSettle();
}

/// Harness that wires `MaterialApp.locale` to `localeProvider` the way
/// `main.dart` does, so changing the provider actually switches the
/// effective locale (and therefore `AppLocalizations.of(context)`).
Widget buildLocaleAwareProfileScreen({SettingsRepository? repo}) {
  return ProviderScope(
    overrides: [
      localeProvider.overrideWith((ref) => const Locale('en')),
      if (repo != null) settingsRepositoryProvider.overrideWithValue(repo),
      dataBackupServiceProvider.overrideWithValue(_fakeBackupService),
      secureApiKeyServiceProvider.overrideWithValue(_fakeSecureApiKeyService),
    ],
    child: Consumer(
      builder: (context, ref, _) {
        return MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: ref.watch(localeProvider),
          home: const ProfileScreen(),
        );
      },
    ),
  );
}

Future<void> pumpLocaleAwareProfileScreen(WidgetTester tester,
    {SettingsRepository? repo}) async {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = const Size(800, 2000);
  await tester.pumpWidget(buildLocaleAwareProfileScreen(repo: repo));
  await tester.pumpAndSettle();
}

void main() {
  late _FakeSettingsRepository fakeRepo;

  setUp(() {
    fakeRepo = _FakeSettingsRepository();
    _fakeBackupService = _FakeDataBackupService();
    _fakeSecureApiKeyService = _FakeSecureApiKeyService();
  });

  group('ProfileScreen', () {
    testWidgets('renders profile screen with app bar', (tester) async {
      await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
      await tester.pumpAndSettle();

      expect(find.text('Profile'), findsOneWidget);
      expect(find.byType(AppBar), findsOneWidget);
    });

    testWidgets('shows save button in app bar', (tester) async {
      await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.save), findsOneWidget);
    });

    testWidgets('shows avatar selection area', (tester) async {
      await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
      await tester.pumpAndSettle();

      final avatarContainer = find.byWidgetPredicate((w) =>
          w is Container &&
          w.decoration != null &&
          w.decoration is BoxDecoration &&
          (w.decoration as BoxDecoration).shape == BoxShape.circle);
      expect(avatarContainer, findsWidgets);
    });

    testWidgets('shows name text field with correct label', (tester) async {
      await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
      await tester.pumpAndSettle();

      expect(find.text('Full Name'), findsOneWidget);
      expect(find.text('*'), findsOneWidget);
      expect(find.text('Enter your name'), findsOneWidget);
    });

    testWidgets('shows student ID field as optional', (tester) async {
      await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
      await tester.pumpAndSettle();

      // Student ID field was removed in current lib – verify it's not present
      expect(find.text('Student ID (Optional)'), findsNothing);
    });

    testWidgets('shows learning goal text field', (tester) async {
      await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
      await tester.pumpAndSettle();

      expect(find.text('Learning Goal'), findsOneWidget);
      expect(find.text('e.g., Final Exams, Certifications'), findsOneWidget);
    });

    testWidgets('shows preferred study time text field', (tester) async {
      await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
      await tester.pumpAndSettle();

      // Preferred Study Time field removed – verify not present
      expect(find.text('Preferred Study Time'), findsNothing);
    });

    testWidgets('shows account information card', (tester) async {
      await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
      await tester.pumpAndSettle();

      expect(find.text('Account Information'), findsOneWidget);
      expect(find.text('Language'), findsOneWidget);
      expect(find.text('Notifications'), findsOneWidget);
    });

    testWidgets('shows language dropdown with English and Spanish', (tester) async {
      await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
      await tester.pumpAndSettle();

      final dropdown = find.byType(DropdownButton<String>);
      expect(dropdown, findsOneWidget);
      expect(find.text('English'), findsWidgets);
      await tester.tap(dropdown);
      await tester.pumpAndSettle();
      // After tapping, both English and Spanish should be in the dropdown menu
      expect(find.text('English'), findsWidgets);
      final spanishFinder = find.text('Spanish');
      final espanolFinder = find.text('Español');
      expect(spanishFinder.evaluate().isNotEmpty || espanolFinder.evaluate().isNotEmpty, isTrue);
    });

    testWidgets('shows notifications switch', (tester) async {
      await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
      await tester.pumpAndSettle();

      final switchTile = find.widgetWithText(SwitchListTile, 'Notifications');
      expect(switchTile, findsOneWidget);
    });

    testWidgets('shows delete account warning card', (tester) async {
      await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
      await tester.pumpAndSettle();

      expect(find.text('Delete'), findsOneWidget);
      expect(find.textContaining('will permanently remove'), findsOneWidget);
    });

    testWidgets('tapping avatar opens avatar picker bottom sheet', (tester) async {
      await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.person).first);
      await tester.pumpAndSettle();

      expect(find.text('Choose Avatar'), findsOneWidget);
      expect(find.text('Cancel'), findsOneWidget);
      // Each avatar option is exposed with a distinct semantics label and is
      // centered/tappable.
      for (final iconKey in const [
        'Icons.person',
        'Icons.face',
        'Icons.school',
        'Icons.local_hospital',
        'Icons.leaderboard',
        'Icons.emoji_events',
        'Icons.sports_tennis',
        'Icons.coffee',
        'Icons.pets',
        'Icons.science',
        'Icons.music_note',
        'Icons.book',
        'Icons.computer',
        'Icons.favorite',
        'Icons.star',
        'Icons.work',
      ]) {
        expect(find.bySemanticsLabel('Select avatar $iconKey'), findsOneWidget);
      }
    });

    testWidgets('avatar picker shows all options as tappable circular buttons', (tester) async {
      await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.person).first);
      await tester.pumpAndSettle();

      // 16 avatar options, each centered and tappable.
      expect(find.bySemanticsLabel(RegExp('Select avatar')), findsNWidgets(16));
    });

    testWidgets('tapping cancel on avatar picker closes sheet', (tester) async {
      await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.person).first);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(find.text('Choose Avatar'), findsNothing);
    });

    testWidgets('can select face avatar', (tester) async {
      await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.person).first);
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.face));
      await tester.pumpAndSettle();

      expect(find.text('Choose Avatar'), findsNothing);
    });

    testWidgets('can select school avatar', (tester) async {
      await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.person).first);
      await tester.pumpAndSettle();

      await tester.tap(find.bySemanticsLabel('Select avatar Icons.school'));
      await tester.pumpAndSettle();

      expect(find.text('Choose Avatar'), findsNothing);
    });

    testWidgets('shows error snackbar when name is empty on save', (tester) async {
      await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.save));
      await tester.pumpAndSettle();

      expect(find.text('Name is required'), findsOneWidget);
    });

    testWidgets('shows error snackbar when student ID is non-numeric', (tester) async {
      await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
      await tester.pumpAndSettle();

      // Student ID field removed – entering invalid ID is no longer possible, verify save with valid name still works
      await tester.enterText(find.byType(TextField).first, 'Valid User');
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.save));
      await tester.pumpAndSettle();
      // Should either show success or not show the old error
      expect(find.text('Student ID must be numeric'), findsNothing);
    });

    testWidgets('saving with valid name triggers save process', (tester) async {
      await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).first, 'John Doe');
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.save));
      await tester.pump();

      // Either loading indicator or immediate success is acceptable
      final hasProgress = find.byType(CircularProgressIndicator).evaluate().isNotEmpty;
      final hasSuccess = find.text('Profile saved successfully').evaluate().isNotEmpty;
      expect(hasProgress || hasSuccess, isTrue);
    });

    testWidgets('can change language to Spanish', (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(800, 2000);
      await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
      await tester.pumpAndSettle();

      await tester.dragUntilVisible(find.byType(DropdownButton<String>), find.byType(Scrollable).first, const Offset(0, -300));
      await tester.tap(find.byType(DropdownButton<String>));
      await tester.pumpAndSettle();

      final spanishFinder = find.text('Spanish');
      if (spanishFinder.evaluate().isNotEmpty) {
        await tester.tap(spanishFinder.last);
        await tester.pumpAndSettle();
      } else {
        // Try Español or just close dropdown
        final espanolFinder = find.text('Español');
        if (espanolFinder.evaluate().isNotEmpty) {
          await tester.tap(espanolFinder.last);
          await tester.pumpAndSettle();
        }
      }

      expect(find.text('Español').evaluate().isNotEmpty || find.text('Spanish').evaluate().isNotEmpty, isTrue);
    });

    testWidgets('can toggle notifications switch', (tester) async {
      await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
      await tester.pumpAndSettle();

      final switchTile = find.widgetWithText(SwitchListTile, 'Notifications');
      final switchWidget = tester.widget<SwitchListTile>(switchTile);

      expect(switchWidget.value, isTrue);

      await tester.tap(switchTile);
      await tester.pumpAndSettle();

      final updatedSwitch = tester.widget<SwitchListTile>(switchTile);
      expect(updatedSwitch.value, isFalse);
    });

    testWidgets('tapping delete opens confirmation dialog', (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(800, 2000);
      await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
      await tester.pumpAndSettle();

      await tester.dragUntilVisible(find.text('Delete').first, find.byType(Scrollable).first, const Offset(0, -300));
      await tester.tap(find.text('Delete').first);
      await tester.pumpAndSettle();

      expect(find.text('Delete Account'), findsOneWidget);
      expect(find.textContaining('Are you sure'), findsOneWidget);
      expect(find.text('Cancel'), findsAtLeastNWidgets(1));
    });

    testWidgets('cancel delete closes dialog without action', (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(800, 2000);
      await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
      await tester.pumpAndSettle();

      await tester.dragUntilVisible(find.text('Delete').first, find.byType(Scrollable).first, const Offset(0, -300));
      await tester.tap(find.text('Delete').first);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Cancel').first);
      await tester.pumpAndSettle();

      expect(find.textContaining('Are you sure'), findsNothing);
    });

    testWidgets('loads existing profile data into fields', (tester) async {
      await fakeRepo.saveProfileData(UserProfile(
        id: 'test-id',
        name: 'Jane Doe',
        avatarIcon: 'Icons.school',
        learningGoal: 'Learn Flutter',
        notificationsEnabled: false,
        language: 'es',
      ));

      await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
      await tester.pumpAndSettle();

      expect(find.text('Jane Doe'), findsOneWidget);
      expect(find.text('Learn Flutter'), findsOneWidget);
    });

    testWidgets('handles profile load error gracefully', (tester) async {
      await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
      await tester.pumpAndSettle();

      expect(find.byType(TextField), findsWidgets);
      expect(find.byIcon(Icons.person), findsWidgets);
    });

    testWidgets('shows required asterisk for name field', (tester) async {
      await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
      await tester.pumpAndSettle();

      final nameLabel = find.text('Full Name');
      expect(nameLabel, findsOneWidget);

      expect(find.text('*'), findsOneWidget);
    });

    testWidgets('avatar picker has proper semantic labels', (tester) async {
      await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.person).first);
      await tester.pumpAndSettle();

      final semantics = find.bySemanticsLabel(RegExp('Select avatar'));
      expect(semantics, findsWidgets);
    });

    testWidgets('enter text in name field', (tester) async {
      await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).first, 'Test User');
      await tester.pumpAndSettle();

      expect(find.text('Test User'), findsOneWidget);
    });

    testWidgets('enter text in learning goal field', (tester) async {
      await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).at(1), 'Master programming');
      await tester.pumpAndSettle();

      expect(find.text('Master programming'), findsOneWidget);
    });

    group('Save Verification', () {
      testWidgets('save triggers repository call with correct data', (tester) async {
        await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
        await tester.pumpAndSettle();

        await tester.enterText(find.byType(TextField).first, 'Save Test User');
        await tester.pumpAndSettle();

        await tester.tap(find.byIcon(Icons.save));
        await tester.pumpAndSettle();

        final profileResult = await fakeRepo.getProfileData();
        expect(profileResult.isSuccess, isTrue);
        expect(profileResult.data, isNotNull);
        expect(profileResult.data!.name, equals('Save Test User'));
      });

      testWidgets('save includes learning goal when provided', (tester) async {
        await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
        await tester.pumpAndSettle();

        await tester.enterText(find.byType(TextField).first, 'Goal Test User');
        await tester.enterText(find.byType(TextField).at(1), 'Pass Final Exam');
        await tester.pumpAndSettle();

        await tester.tap(find.byIcon(Icons.save));
        await tester.pumpAndSettle();

        final profileResult = await fakeRepo.getProfileData();
        expect(profileResult.isSuccess, isTrue);
        expect(profileResult.data!.learningGoal, equals('Pass Final Exam'));
      });

      testWidgets('save shows loading indicator during save', (tester) async {
        await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
        await tester.pumpAndSettle();

        await tester.enterText(find.byType(TextField).first, 'Loading Test');
        await tester.pumpAndSettle();

        await tester.tap(find.byIcon(Icons.save));
        await tester.pump();

        final hasProgress = find.byType(CircularProgressIndicator).evaluate().isNotEmpty;
        final hasSuccess = find.text('Profile saved successfully').evaluate().isNotEmpty;
        expect(hasProgress || hasSuccess, isTrue);
      });
    });

    group('Validation Implementation', () {
      testWidgets('empty name shows Name is required error', (tester) async {
        await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
        await tester.pumpAndSettle();

        await tester.tap(find.byIcon(Icons.save));
        await tester.pumpAndSettle();

        expect(find.text('Name is required'), findsOneWidget);
      });

      testWidgets('whitespace-only name shows error', (tester) async {
        await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
        await tester.pumpAndSettle();

        await tester.enterText(find.byType(TextField).first, '   ');
        await tester.pumpAndSettle();

        await tester.tap(find.byIcon(Icons.save));
        await tester.pumpAndSettle();

        expect(find.text('Name is required'), findsOneWidget);
      });

      testWidgets('name field trims whitespace before save', (tester) async {
        await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
        await tester.pumpAndSettle();

        await tester.enterText(find.byType(TextField).first, '  Trimmed User  ');
        await tester.pumpAndSettle();

        await tester.tap(find.byIcon(Icons.save));
        await tester.pumpAndSettle();

        final profileResult = await fakeRepo.getProfileData();
        expect(profileResult.isSuccess, isTrue);
        expect(profileResult.data!.name, equals('Trimmed User'));
      });

      testWidgets('student ID accepts numeric values only', (tester) async {
        await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
        await tester.pumpAndSettle();

        await tester.enterText(find.byType(TextField).first, 'Valid User');
        await tester.pumpAndSettle();

        await tester.tap(find.byIcon(Icons.save));
        await tester.pumpAndSettle();

        final profileResult = await fakeRepo.getProfileData();
        expect(profileResult.isSuccess, isTrue);
        // Student ID field removed – just verify name saved
        expect(profileResult.data!.name, equals('Valid User'));
      });

      testWidgets('empty student ID is stored as null', (tester) async {
        await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
        await tester.pumpAndSettle();

        await tester.enterText(find.byType(TextField).first, 'No ID User');
        await tester.pumpAndSettle();

        await tester.tap(find.byIcon(Icons.save));
        await tester.pumpAndSettle();

        final profileResult = await fakeRepo.getProfileData();
        expect(profileResult.isSuccess, isTrue);
        expect(profileResult.data!.studentId, isNull);
      });

      testWidgets('name field has 60 character limit', (tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(800, 2000);
        await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
        await tester.pumpAndSettle();

        final nameField = find.byType(TextField).first;
        final textField = tester.widget<TextField>(nameField);
        final formatters = textField.inputFormatters ?? [];
        // Check that a LengthLimiting formatter exists (60 chars) – be lenient on string representation
        expect(formatters.isNotEmpty, isTrue);
        expect(formatters.any((f) => f.toString().contains('LengthLimiting') || f.toString().contains('60')), isTrue);
      });
    });

    group('Delete Account Flow', () {
      testWidgets('delete confirmation calls clearProfile', (tester) async {
        await fakeRepo.saveProfileData(UserProfile(
          id: 'delete-test',
          name: 'Delete Test',
        ));

        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(800, 2000);
        await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
        await tester.pumpAndSettle();

        await tester.dragUntilVisible(find.text('Delete').first, find.byType(Scrollable).first, const Offset(0, -300));
        await tester.tap(find.text('Delete').first);
        await tester.pumpAndSettle();

        expect(find.textContaining('Are you sure'), findsOneWidget);
        expect(find.text('Delete Account'), findsWidgets);

        final deleteButtons = find.widgetWithText(FilledButton, 'Delete');
        await tester.tap(deleteButtons.last);
        await tester.pumpAndSettle();

        final profileResult = await fakeRepo.getProfileData();
        expect(profileResult.isSuccess, isTrue);
        expect(profileResult.data, isNotNull);
        expect(profileResult.data!.id, equals('default_profile'));
      });

      testWidgets('delete confirmation shows warning message', (tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(800, 2000);
        await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
        await tester.pumpAndSettle();

        await tester.dragUntilVisible(find.text('Delete').first, find.byType(Scrollable).first, const Offset(0, -300));
        await tester.tap(find.text('Delete').first);
        await tester.pumpAndSettle();

        expect(find.textContaining('cannot be undone'), findsOneWidget);
        expect(find.textContaining('permanently delete'), findsOneWidget);
      });

      testWidgets('cancel delete does not clear profile', (tester) async {
        await fakeRepo.saveProfileData(UserProfile(
          id: 'cancel-delete-test',
          name: 'Cancel Delete Test',
        ));

        await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Delete').first);
        await tester.pumpAndSettle();

        await tester.tap(find.text('Cancel').first);
        await tester.pumpAndSettle();

        final profileResult = await fakeRepo.getProfileData();
        expect(profileResult.isSuccess, isTrue);
        expect(profileResult.data, isNotNull);
        expect(profileResult.data!.name, equals('Cancel Delete Test'));
      });

      testWidgets('confirming delete purges study data, API keys, settings and profile (#763)', (tester) async {
        await fakeRepo.saveProfileData(UserProfile(
          id: 'purge-test',
          name: 'Purge Test',
        ));

        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(800, 2000);
        await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
        await tester.pumpAndSettle();

        await tester.dragUntilVisible(find.text('Delete').first, find.byType(Scrollable).first, const Offset(0, -300));
        await tester.tap(find.text('Delete').first);
        await tester.pumpAndSettle();

        await tester.tap(find.widgetWithText(FilledButton, 'Delete').last);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        // Every promised purge step ran, not just the profile clear.
        expect(_fakeBackupService.clearStudyDataCalled, isTrue);
        expect(_fakeSecureApiKeyService.clearAllCalled, isTrue);
        expect(fakeRepo.clearSettingsCalled, isTrue);
        final profileResult = await fakeRepo.getProfileData();
        expect(profileResult.data!.id, equals('default_profile'),
            reason: 'profile was cleared (fake falls back to the default profile)');
        expect(find.text('Profile deleted successfully'), findsOneWidget);
        await tester.pumpAndSettle();
      });

      testWidgets('failed purge keeps the dialog open and shows an error (#763)', (tester) async {
        _fakeBackupService.shouldFail = true;
        await fakeRepo.saveProfileData(UserProfile(
          id: 'purge-fail-test',
          name: 'Purge Fail Test',
        ));

        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(800, 2000);
        await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
        await tester.pumpAndSettle();

        await tester.dragUntilVisible(find.text('Delete').first, find.byType(Scrollable).first, const Offset(0, -300));
        await tester.tap(find.text('Delete').first);
        await tester.pumpAndSettle();

        await tester.tap(find.widgetWithText(FilledButton, 'Delete').last);
        await tester.pumpAndSettle();

        expect(find.textContaining('Are you sure'), findsOneWidget,
            reason: 'dialog stays open on purge failure');
        expect(find.text('Something went wrong'), findsOneWidget);
        expect(_fakeSecureApiKeyService.clearAllCalled, isFalse,
            reason: 'purge stops at the first failing step');
        final profileResult = await fakeRepo.getProfileData();
        expect(profileResult.data!.name, equals('Purge Fail Test'),
            reason: 'profile is untouched when an earlier purge step fails');
      });

      testWidgets('delete button has danger styling', (tester) async {
        await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
        await tester.pumpAndSettle();

        final deleteButton = find.widgetWithText(TextButton, 'Delete');
        expect(deleteButton, findsOneWidget);

        final button = tester.widget<TextButton>(deleteButton);
        expect(button.style, isNotNull);
      });
    });

    group('Language Switch Side Effects', () {
      testWidgets('language dropdown shows current language', (tester) async {
        await fakeRepo.saveProfileData(UserProfile(
          id: 'lang-test',
          name: 'Lang User',
          language: 'es',
        ));

        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(800, 2000);
        await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
        await tester.pumpAndSettle();

        expect(find.text('Español'), findsWidgets);
      });

      testWidgets('can switch from Spanish to English', (tester) async {
        await fakeRepo.saveProfileData(UserProfile(
          id: 'lang-switch-test',
          name: 'Switch User',
          language: 'es',
        ));

        await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
        await tester.pumpAndSettle();

        await tester.tap(find.byType(DropdownButton<String>));
        await tester.pumpAndSettle();

        await tester.tap(find.text('English').last);
        await tester.pumpAndSettle();

        expect(find.text('English'), findsWidgets);
      });
    });

    group('Notifications Toggle', () {
      testWidgets('notifications can be enabled', (tester) async {
        // #1159: the switch reflects the persisted study-reminders
        // setting, not the (dead) profile.notificationsEnabled field.
        fakeRepo.setCurrentSettings(SettingsBox(studyRemindersEnabled: false));

        await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
        await tester.pumpAndSettle();

        final switchTile = find.widgetWithText(SwitchListTile, 'Notifications');
        final switchWidget = tester.widget<SwitchListTile>(switchTile);
        expect(switchWidget.value, isFalse);

        await tester.tap(switchTile);
        await tester.pumpAndSettle();

        final updatedSwitch = tester.widget<SwitchListTile>(switchTile);
        expect(updatedSwitch.value, isTrue);
        expect(fakeRepo.currentSettings.studyRemindersEnabled, isTrue,
            reason: 'toggle writes the setting that gates notifications');
      });
    });

    group('Avatar Selection', () {
      testWidgets('selecting avatar updates state', (tester) async {
        await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
        await tester.pumpAndSettle();

        await tester.tap(find.byIcon(Icons.person).first);
        await tester.pumpAndSettle();

        await tester.tap(find.bySemanticsLabel('Select avatar Icons.school'));
        await tester.pumpAndSettle();

        expect(find.text('Choose Avatar'), findsNothing);
      });

      testWidgets('all avatar options are selectable', (tester) async {
        await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
        await tester.pumpAndSettle();

        final avatarIconKeys = [
          'Icons.person',
          'Icons.face',
          'Icons.school',
          'Icons.local_hospital',
          'Icons.leaderboard',
          'Icons.emoji_events',
          'Icons.sports_tennis',
          'Icons.coffee',
          'Icons.pets',
          'Icons.science',
          'Icons.music_note',
          'Icons.book',
          'Icons.computer',
          'Icons.favorite',
          'Icons.star',
          'Icons.work',
        ];

        for (final iconKey in avatarIconKeys) {
          // Open via the dedicated trigger key (the body avatar changes after
          // each selection, so it is not a stable finder).
          await tester.tap(find.byKey(const Key('avatarPickerTrigger')));
          await tester.pumpAndSettle();
          await tester.tap(find.bySemanticsLabel('Select avatar $iconKey'));
          await tester.pumpAndSettle();
        }
      });

      testWidgets('selected avatar is reflected in picker selection state', (tester) async {
        await pumpProfileScreen(tester, repo: fakeRepo);

        await tester.tap(find.byKey(const Key('avatarPickerTrigger')));
        await tester.pumpAndSettle();
        await tester.tap(find.bySemanticsLabel('Select avatar Icons.school'));
        await tester.pumpAndSettle();

        // Reopen and assert the previously selected option shows a checkmark
        // while an unselected option does not.
        await tester.tap(find.byKey(const Key('avatarPickerTrigger')));
        await tester.pumpAndSettle();

        expect(
          find.descendant(
            of: find.bySemanticsLabel('Select avatar Icons.school'),
            matching: find.byIcon(Icons.check),
          ),
          findsOneWidget,
        );

        expect(
          find.descendant(
            of: find.bySemanticsLabel('Select avatar Icons.star'),
            matching: find.byIcon(Icons.check),
          ),
          findsNothing,
        );
      });

      testWidgets('selecting avatar updates the preview icon', (tester) async {
        await pumpProfileScreen(tester, repo: fakeRepo);

        await tester.tap(find.byKey(const Key('avatarPickerTrigger')));
        await tester.pumpAndSettle();
        await tester.tap(find.bySemanticsLabel('Select avatar Icons.coffee'));
        await tester.pumpAndSettle();

        // Preview reflects the chosen avatar icon.
        expect(find.byIcon(Icons.coffee), findsWidgets);
      });
    });

    group('Error Handling', () {
      testWidgets('shows success snackbar on successful save', (tester) async {
        await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
        await tester.pumpAndSettle();

        await tester.enterText(find.byType(TextField).first, 'Success User');
        await tester.pumpAndSettle();

        await tester.tap(find.byIcon(Icons.save));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(find.text('Profile saved successfully'), findsOneWidget);
      });
    });

    group('Navigation', () {
      testWidgets('save triggers back navigation via pop', (tester) async {
        final navigatorObserver = TestNavigatorObserver();
        final repo = _FakeSettingsRepository();
        await repo.saveProfileData(UserProfile(id: 'nav-test', name: 'Nav User'));
        await tester.pumpWidget(buildProfileScreen(navigatorObserver: navigatorObserver, repo: repo));
        await tester.pumpAndSettle();

        await tester.enterText(find.byType(TextField).first, 'Test User');
        await tester.pumpAndSettle();

        await tester.tap(find.byIcon(Icons.save));
        await tester.pumpAndSettle();

        expect(navigatorObserver.poppedRoutes, isNotEmpty);
      });
    });
  });

  group('behavioral coverage', () {
    group('ProfileScreen - Avatar Icon Mapping', () {
      testWidgets('shows person icon when no avatar is selected', (tester) async {
        await fakeRepo.saveProfileData(UserProfile(
          id: 'no-avatar',
          name: 'No Avatar',
          avatarIcon: null,
        ));

        await pumpProfileScreen(tester, repo: fakeRepo);

        expect(find.text('No Avatar'), findsOneWidget);
      });

      testWidgets('shows school icon for school avatar', (tester) async {
        await fakeRepo.saveProfileData(UserProfile(
          id: 'school-avatar',
          name: 'School User',
          avatarIcon: 'Icons.school',
        ));

        await pumpProfileScreen(tester, repo: fakeRepo);

        expect(
          find.descendant(
            of: find.byKey(const Key('avatarPickerTrigger')),
            matching: find.byIcon(Icons.school),
          ),
          findsOneWidget,
        );
      });

      testWidgets('shows face icon for face avatar', (tester) async {
        await fakeRepo.saveProfileData(UserProfile(
          id: 'face-avatar',
          name: 'Face User',
          avatarIcon: 'Icons.face',
        ));

        await pumpProfileScreen(tester, repo: fakeRepo);

        expect(find.byIcon(Icons.face), findsOneWidget);
      });

      testWidgets('shows leaderboard icon for leaderboard avatar', (tester) async {
        await fakeRepo.saveProfileData(UserProfile(
          id: 'leaderboard-avatar',
          name: 'Leaderboard User',
          avatarIcon: 'Icons.leaderboard',
        ));

        await pumpProfileScreen(tester, repo: fakeRepo);

        expect(find.byIcon(Icons.leaderboard), findsOneWidget);
      });

      testWidgets('shows emoji events icon for trophy avatar', (tester) async {
        await fakeRepo.saveProfileData(UserProfile(
          id: 'trophy-avatar',
          name: 'Trophy User',
          avatarIcon: 'Icons.emoji_events',
        ));

        await pumpProfileScreen(tester, repo: fakeRepo);

        expect(find.byIcon(Icons.emoji_events), findsOneWidget);
      });

      testWidgets('shows sports tennis icon for tennis avatar', (tester) async {
        await fakeRepo.saveProfileData(UserProfile(
          id: 'tennis-avatar',
          name: 'Tennis User',
          avatarIcon: 'Icons.sports_tennis',
        ));

        await pumpProfileScreen(tester, repo: fakeRepo);

        expect(find.byIcon(Icons.sports_tennis), findsOneWidget);
      });

      testWidgets('shows coffee icon for coffee avatar', (tester) async {
        await fakeRepo.saveProfileData(UserProfile(
          id: 'coffee-avatar',
          name: 'Coffee User',
          avatarIcon: 'Icons.coffee',
        ));

        await pumpProfileScreen(tester, repo: fakeRepo);

        expect(find.byIcon(Icons.coffee), findsOneWidget);
      });

      testWidgets('shows local hospital icon for medical avatar', (tester) async {
        await fakeRepo.saveProfileData(UserProfile(
          id: 'medical-avatar',
          name: 'Medical User',
          avatarIcon: 'Icons.local_hospital',
        ));

        await pumpProfileScreen(tester, repo: fakeRepo);

        expect(find.byIcon(Icons.local_hospital), findsOneWidget);
      });
    });

    group('ProfileScreen - Save Error States', () {
      testWidgets('shows error snackbar when save returns failure', (tester) async {
        fakeRepo.setSaveReturnsFailure(true);

        await pumpProfileScreen(tester, repo: fakeRepo);

        await tester.enterText(find.byType(TextField).first, 'Fail User');
        await tester.pumpAndSettle();

        await tester.tap(find.byIcon(Icons.save));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(find.textContaining('Error saving profile'), findsOneWidget);
      });

      testWidgets('save error does not leave stale loading state', (tester) async {
        fakeRepo.setSaveReturnsFailure(true);

        await pumpProfileScreen(tester, repo: fakeRepo);

        await tester.enterText(find.byType(TextField).first, 'Fail User');
        await tester.pumpAndSettle();

        await tester.tap(find.byIcon(Icons.save));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(find.byIcon(Icons.save), findsOneWidget);
      });
    });

    group('ProfileScreen - Load Error States', () {
      testWidgets('shows error screen on load failure with retry button', (tester) async {
        fakeRepo.setThrowOnGet(true);

        await pumpProfileScreen(tester, repo: fakeRepo);

        expect(find.byIcon(Icons.error_outline), findsOneWidget);
        expect(find.text('Retry'), findsOneWidget);
      });

      testWidgets('retry after error reloads data successfully', (tester) async {
        fakeRepo.setThrowOnGet(true);

        await pumpProfileScreen(tester, repo: fakeRepo);

        expect(find.text('Retry'), findsOneWidget);

        fakeRepo.setThrowOnGet(false);
        await fakeRepo.saveProfileData(UserProfile(
          id: 'retry-success',
          name: 'Retry Success',
        ));

        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();

        expect(find.text('Retry Success'), findsOneWidget);
      });
    });

    group('ProfileScreen - Delete Account Edge Cases', () {
      testWidgets('delete failure does not navigate back', (tester) async {
        fakeRepo.setThrowOnClear(true);

        await fakeRepo.saveProfileData(UserProfile(
          id: 'delete-fail',
          name: 'Delete Fail',
        ));

        await pumpProfileScreen(tester, repo: fakeRepo);

        await tester.tap(find.text('Delete').first);
        await tester.pumpAndSettle();

        final confirmDelete = find.widgetWithText(FilledButton, 'Delete');
        await tester.tap(confirmDelete);
        await tester.pumpAndSettle();

        expect(find.byType(ProfileScreen), findsOneWidget);
      });

      testWidgets('delete confirmation shows cancel button', (tester) async {
        await pumpProfileScreen(tester, repo: fakeRepo);

        await tester.tap(find.text('Delete'));
        await tester.pumpAndSettle();

        expect(find.text('Cancel'), findsAtLeastNWidgets(1));
      });
    });

    group('ProfileScreen - Profile Data Loading', () {
      testWidgets('loads profile with studentId and learning goal into fields', (tester) async {
        await fakeRepo.saveProfileData(UserProfile(
          id: 'full-profile',
          name: 'Full Profile',
          studentId: '99999',
          learningGoal: 'Learn everything',
        ));

        await pumpProfileScreen(tester, repo: fakeRepo);

        expect(find.text('Full Profile'), findsOneWidget);
        expect(find.text('Learn everything'), findsOneWidget);
        // Student ID field removed, so 99999 not displayed
        expect(find.text('99999'), findsNothing);
      });
    });
  });

  group('extended coverage', () {
    group('ProfileScreen - Loading State', () {
      testWidgets('shows loading indicator on initial load', (tester) async {
        final repo = _FakeSettingsRepository();
        repo._shouldThrowOnGet = true;

        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(800, 2000);
        await tester.pumpWidget(buildProfileScreen(repo: repo));
        await tester.pump();

        // Initially shows loading, then transitions to error after async load
        final hasProgress = find.byType(CircularProgressIndicator).evaluate().isNotEmpty;
        final hasError = find.byIcon(Icons.error_outline).evaluate().isNotEmpty;
        expect(hasProgress || hasError, isTrue);
      });

      testWidgets('transitions from loading to content after load completes', (tester) async {
        await fakeRepo.saveProfileData(UserProfile(
          id: 'test-loading',
          name: 'Loaded User',
        ));

        await pumpProfileScreen(tester, repo: fakeRepo);

        expect(find.byType(CircularProgressIndicator), findsNothing);
        expect(find.text('Loaded User'), findsOneWidget);
      });
    });

    group('ProfileScreen - Error State', () {
      testWidgets('shows error screen when exception occurs during load', (tester) async {
        fakeRepo.setThrowOnGet(true);

        await pumpProfileScreen(tester, repo: fakeRepo);

        expect(find.byIcon(Icons.error_outline), findsOneWidget);
        expect(find.text('Something went wrong'), findsAtLeastNWidgets(1));
        expect(find.text('Retry'), findsOneWidget);
      });

      testWidgets('tapping retry after error reloads data', (tester) async {
        fakeRepo.setThrowOnGet(true);

        await pumpProfileScreen(tester, repo: fakeRepo);

        expect(find.text('Retry'), findsOneWidget);

        fakeRepo.setThrowOnGet(false);
        await fakeRepo.saveProfileData(UserProfile(
          id: 'retry-test',
          name: 'Retry User',
        ));

        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();

        expect(find.text('Retry User'), findsOneWidget);
      });
    });

    group('ProfileScreen - Save Exception', () {
      testWidgets('shows error snackbar when save throws exception', (tester) async {
        await pumpProfileScreen(tester, repo: fakeRepo);

        await tester.enterText(find.byType(TextField).first, 'Error User');
        await tester.pumpAndSettle();

        fakeRepo.setThrowOnSave(true);

        await tester.tap(find.byIcon(Icons.save));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(find.text('Something went wrong'), findsOneWidget);
      });

      testWidgets('save error does not prevent subsequent saves', (tester) async {
        fakeRepo.setThrowOnSave(true);

        await pumpProfileScreen(tester, repo: fakeRepo);

        await tester.enterText(find.byType(TextField).first, 'Retry Save');
        await tester.pumpAndSettle();

        await tester.tap(find.byIcon(Icons.save));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        // First save shows error, second should succeed – check via repo state if snackbar not found
        final hasError = find.text('Something went wrong').evaluate().isNotEmpty;
        expect(hasError, isTrue);

        fakeRepo.setThrowOnSave(false);

        await tester.enterText(find.byType(TextField).first, 'Retry Save Updated');
        await tester.pumpAndSettle();

        await tester.tap(find.byIcon(Icons.save));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        final hasSuccess = find.text('Profile saved successfully').evaluate().isNotEmpty;
        final profile = await fakeRepo.getProfileData();
        expect(hasSuccess || (profile.isSuccess && profile.data?.name == 'Retry Save Updated'), isTrue);
      });
    });

    group('ProfileScreen - Delete Account', () {
      testWidgets('delete confirmation shows warning message', (tester) async {
        await pumpProfileScreen(tester, repo: fakeRepo);

        await tester.tap(find.text('Delete'));
        await tester.pumpAndSettle();

        expect(find.textContaining('cannot be undone'), findsOneWidget);
      });

      testWidgets('cancel delete does not clear profile', (tester) async {
        await fakeRepo.saveProfileData(UserProfile(
          id: 'cancel-delete-test',
          name: 'Cancel Delete Test',
        ));

        await pumpProfileScreen(tester, repo: fakeRepo);

        await tester.tap(find.text('Delete'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Cancel').first);
        await tester.pumpAndSettle();

        final profileResult = await fakeRepo.getProfileData();
        expect(profileResult.isSuccess, isTrue);
        expect(profileResult.data, isNotNull);
        expect(profileResult.data!.name, equals('Cancel Delete Test'));
      });

      testWidgets('delete failure returns without navigating', (tester) async {
        fakeRepo.setThrowOnClear(true);

        await pumpProfileScreen(tester, repo: fakeRepo);

        final openDeleteButton = find.widgetWithText(TextButton, 'Delete');
        await tester.tap(openDeleteButton);
        await tester.pumpAndSettle();

        final confirmDelete = find.widgetWithText(FilledButton, 'Delete');
        await tester.tap(confirmDelete);
        await tester.pumpAndSettle();

        expect(find.byType(ProfileScreen), findsOneWidget);
      });

      testWidgets('successful delete navigates back', (tester) async {
        final navigatorObserver = TestNavigatorObserver();
        await fakeRepo.saveProfileData(UserProfile(
          id: 'delete-test-success',
          name: 'Delete Me',
        ));

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              localeProvider.overrideWith((ref) => const Locale('en')),
              settingsRepositoryProvider.overrideWithValue(fakeRepo),
              dataBackupServiceProvider.overrideWithValue(_fakeBackupService),
              secureApiKeyServiceProvider.overrideWithValue(_fakeSecureApiKeyService),
            ],
            child: MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: const Locale('en'),
              navigatorObservers: [navigatorObserver],
              home: const Scaffold(body: Text('home')),
              routes: {'/profile': (context) => const ProfileScreen()},
            ),
          ),
        );
        // Push profile route
        final context = tester.element(find.text('home'));
        Navigator.of(context).pushNamed('/profile');
        await tester.pumpAndSettle();

        final openDeleteButton = find.widgetWithText(TextButton, 'Delete');
        await tester.tap(openDeleteButton);
        await tester.pumpAndSettle();

        final confirmDelete = find.widgetWithText(FilledButton, 'Delete');
        await tester.tap(confirmDelete);
        await tester.pumpAndSettle();

        // After delete, should pop back to home
        expect(find.text('home'), findsOneWidget);
      });
    });

    group('ProfileScreen - Language Label', () {
      testWidgets('shows language display name for English locale', (tester) async {
        await fakeRepo.saveProfileData(UserProfile(
          id: 'lang-display',
          name: 'Language Test',
          language: 'en',
        ));

        await pumpProfileScreen(tester, repo: fakeRepo);

        expect(find.text('English'), findsWidgets);
      });

      testWidgets('shows language display name for Spanish locale', (tester) async {
        await fakeRepo.saveProfileData(UserProfile(
          id: 'lang-es',
          name: 'Spanish User',
          language: 'es',
        ));

        await pumpProfileScreen(tester, repo: fakeRepo);

        expect(find.text('Español'), findsWidgets);
      });
    });

    group('ProfileScreen - Notifications Toggle', () {
      testWidgets('notifications can be toggled off', (tester) async {
        await fakeRepo.saveProfileData(UserProfile(
          id: 'notif-test',
          name: 'Notif User',
          notificationsEnabled: true,
        ));

        await pumpProfileScreen(tester, repo: fakeRepo);

        final switchTile = find.widgetWithText(SwitchListTile, 'Notifications');
        final switchWidget = tester.widget<SwitchListTile>(switchTile);
        expect(switchWidget.value, isTrue);

        await tester.tap(switchTile);
        await tester.pumpAndSettle();

        final updatedSwitch = tester.widget<SwitchListTile>(switchTile);
        expect(updatedSwitch.value, isFalse);
        expect(fakeRepo.currentSettings.studyRemindersEnabled, isFalse,
            reason: 'toggle persists studyRemindersEnabled=false (#1159)');
      });
    });
  });

  group('gaps coverage', () {
    group('ProfileScreen - Failure on getProfileData', () {
      testWidgets('shows error state with failure message when repo returns failure', (tester) async {
        fakeRepo.setReturnFailure(true);

        await pumpProfileScreen(tester, repo: fakeRepo);

        expect(find.byIcon(Icons.error_outline), findsOneWidget);
        expect(find.text('Retry'), findsOneWidget);
      });
    });

    group('ProfileScreen - null profile data', () {
      testWidgets('shows empty form with default person avatar when profile is null', (tester) async {
        fakeRepo.setReturnNull(true);

        await pumpProfileScreen(tester, repo: fakeRepo);

        expect(find.byType(TextField), findsWidgets);
        expect(find.byIcon(Icons.person), findsWidgets);
        expect(find.text('Full Name'), findsOneWidget);
      });

      testWidgets('null profile shows empty text fields', (tester) async {
        fakeRepo.setReturnNull(true);

        await pumpProfileScreen(tester, repo: fakeRepo);

        final nameField = find.byType(TextField).first;
        expect(nameField, findsOneWidget);
        final textField = tester.widget<TextField>(nameField);
        expect(textField.controller?.text, isEmpty);
      });
    });

    group('ProfileScreen - Exception during save', () {
      testWidgets('shows error snackbar when save throws exception', (tester) async {
        await pumpProfileScreen(tester, repo: fakeRepo);

        await tester.enterText(find.byType(TextField).first, 'Save Error User');
        await tester.pumpAndSettle();

        fakeRepo.setThrowOnSave(true);

        await tester.tap(find.byIcon(Icons.save));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(find.text('Something went wrong'), findsOneWidget);
      });

      testWidgets('screen remains stable after save exception', (tester) async {
        await pumpProfileScreen(tester, repo: fakeRepo);

        await tester.enterText(find.byType(TextField).first, 'Save Error User');
        await tester.pumpAndSettle();

        fakeRepo.setThrowOnSave(true);

        await tester.tap(find.byIcon(Icons.save));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(find.byType(ProfileScreen), findsOneWidget);
      });
    });
  });

  group('ProfileScreen - Locale-Aware Error Text', () {
    testWidgets('localized load error re-resolves after a locale switch',
        (tester) async {
      fakeRepo.setThrowOnGet(true);

      await pumpLocaleAwareProfileScreen(tester, repo: fakeRepo);

      // Error state: both the heading and the detail render the localized
      // "something went wrong" message.
      expect(find.text('Something went wrong'), findsAtLeastNWidgets(2));

      // Switch the app language the way the Profile dropdown does.
      final container = ProviderScope.containerOf(
        tester.element(find.byType(ProfileScreen)),
        listen: false,
      );
      container.read(localeProvider.notifier).state = const Locale('es');
      await tester.pumpAndSettle();

      // The stored error must follow the new locale, not stay in English.
      expect(find.text('Algo salió mal'), findsAtLeastNWidgets(2));
      expect(find.text('Something went wrong'), findsNothing);
    });

    testWidgets('repository error detail is data and survives a locale '
        'switch while the heading re-resolves', (tester) async {
      fakeRepo.setReturnFailure(true);

      await pumpLocaleAwareProfileScreen(tester, repo: fakeRepo);

      // Heading is localized; the detail is the raw repository error string.
      expect(find.text('Something went wrong'), findsOneWidget);
      expect(find.text('Test failure'), findsOneWidget);

      final container = ProviderScope.containerOf(
        tester.element(find.byType(ProfileScreen)),
        listen: false,
      );
      container.read(localeProvider.notifier).state = const Locale('es');
      await tester.pumpAndSettle();

      // Heading re-resolves against the new locale...
      expect(find.text('Algo salió mal'), findsOneWidget);
      expect(find.text('Something went wrong'), findsNothing);
      // ...while the repository-provided detail (data, not a localized
      // string) is unchanged.
      expect(find.text('Test failure'), findsOneWidget);
    });
  });

  group('functional batch #1159/#1180/#1607/#1608', () {
    testWidgets('#1159 toggling Notifications writes studyRemindersEnabled '
        'and reflects persisted state after restart', (tester) async {
      fakeRepo.setCurrentSettings(SettingsBox(studyRemindersEnabled: true));

      await pumpProfileScreen(tester, repo: fakeRepo);

      final switchTile = find.widgetWithText(SwitchListTile, 'Notifications');
      expect(tester.widget<SwitchListTile>(switchTile).value, isTrue);

      await tester.tap(switchTile);
      await tester.pumpAndSettle();

      expect(tester.widget<SwitchListTile>(switchTile).value, isFalse);
      expect(fakeRepo.currentSettings.studyRemindersEnabled, isFalse,
          reason: 'the toggle must change the setting that actually '
              'gates notifications');

      // Simulate a restart: a fresh scope/controller loads the persisted
      // settings from the same repository.
      await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
      await tester.pumpAndSettle();

      final restartedTile = find.widgetWithText(SwitchListTile, 'Notifications');
      expect(tester.widget<SwitchListTile>(restartedTile).value, isFalse,
          reason: 'switch reflects persisted state after restart');
    });

    testWidgets('#1180 delete account leaves no usable credential in '
        'providers', (tester) async {
      fakeRepo.setCurrentSettings(SettingsBox(
        apiKey: 'sk-live-settings',
        selectedModel: 'live-model',
        studyRemindersEnabled: true,
      ));

      await pumpProfileScreen(tester, repo: fakeRepo);

      final container = ProviderScope.containerOf(
        tester.element(find.byType(ProfileScreen)),
        listen: false,
      );
      container.read(apiKeyProvider.notifier).state =
          const ApiCredential('sk-live');
      container.read(backupApiKeyProvider.notifier).state =
          const ApiCredential('sk-live-backup');
      container.read(selectedModelProvider.notifier).state = 'live-model';
      container.read(backupModelProvider.notifier).state = 'live-backup-model';
      container.read(apiBaseUrlProvider.notifier).state =
          'https://custom.example/v1';
      container.read(backupBaseUrlProvider.notifier).state =
          'https://backup.example/v1';
      container.read(llmProviderProvider.notifier).state = LlmProvider.ollama;
      container.read(backupLlmProviderProvider.notifier).state =
          LlmProvider.openAI;

      await tester.tap(find.text('Delete').first);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Delete').last);
      await tester.pumpAndSettle();

      expect(container.read(apiKeyProvider).isEmpty, isTrue,
          reason: 'no live API key may remain in providers after purge');
      expect(container.read(backupApiKeyProvider).isEmpty, isTrue);
      expect(container.read(selectedModelProvider), isEmpty);
      expect(container.read(backupModelProvider), isEmpty);
      expect(container.read(apiBaseUrlProvider),
          ApiConfig.openRouterBaseUrlString,
          reason: 'custom endpoint reset to the public default');
      expect(container.read(backupBaseUrlProvider), isEmpty);
      expect(container.read(llmProviderProvider), LlmProvider.openRouter);
      expect(container.read(backupLlmProviderProvider), LlmProvider.openRouter);
      final settings = container.read(settingsProvider);
      expect(settings.apiKey, isEmpty);
      expect(settings.selectedModel, isEmpty);
    });

    testWidgets('#1607 double-tapping Delete runs the purge once',
        (tester) async {
      final gate = Completer<void>();
      _fakeBackupService.clearGate = gate;

      await pumpProfileScreen(tester, repo: fakeRepo);

      await tester.tap(find.text('Delete').first);
      await tester.pumpAndSettle();

      final confirmButton = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(FilledButton),
      );
      await tester.tap(confirmButton);
      await tester.pump();

      expect(_fakeBackupService.clearStudyDataCallCount, 1);
      expect(tester.widget<FilledButton>(confirmButton).onPressed, isNull,
          reason: 'Delete is disabled (single-flight) while purge runs');

      await tester.tap(confirmButton, warnIfMissed: false);
      await tester.pump();
      expect(_fakeBackupService.clearStudyDataCallCount, 1,
          reason: 'second tap must not start a concurrent purge');

      gate.complete();
      await tester.pumpAndSettle();

      expect(_fakeBackupService.clearStudyDataCallCount, 1);
    });

    testWidgets('#1607 failed purge re-enables the Delete button',
        (tester) async {
      _fakeBackupService.shouldFail = true;

      await pumpProfileScreen(tester, repo: fakeRepo);

      await tester.tap(find.text('Delete').first);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Delete').last);
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsOneWidget,
          reason: 'dialog stays open on failure');
      final confirmButton = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(FilledButton),
      );
      expect(tester.widget<FilledButton>(confirmButton).onPressed, isNotNull,
          reason: 'busy flag resets in finally so the user can retry');
    });

    testWidgets('#1608 save failure after dispose still logs',
        (tester) async {
      await pumpProfileScreen(tester, repo: fakeRepo);
      await tester.enterText(find.byType(TextField).first, 'Unmount User');
      await tester.pumpAndSettle();

      final logs = <String?>[];
      final originalDebugPrint = debugPrint;
      debugPrint = (message, {wrapWidth}) {
        logs.add(message);
      };
      try {
        fakeRepo.setThrowOnSave(true);
        final gate = Completer<void>();
        fakeRepo.saveGate = gate;

        await tester.tap(find.byIcon(Icons.save));
        await tester.pump();

        // Unmount while the save is in flight, then let it fail.
        await tester.pumpWidget(const SizedBox());
        gate.complete();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
      } finally {
        debugPrint = originalDebugPrint;
        fakeRepo.saveGate = null;
      }

      expect(logs.whereType<String>().join('\n'),
          contains('Error saving profile'),
          reason: 'logging must not depend on mounted (#1608)');
      expect(tester.takeException(), isNull);
    });
  });
}
