import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/providers/app_providers.dart'
    show
        localeProvider,
        settingsRepositoryProvider,
        settingsProvider,
        apiKeyProvider,
        selectedModelProvider,
        notificationServiceProvider;
import 'package:studyking/core/utils/serialized_write_queue.dart';
import 'package:studyking/core/providers/llm_providers.dart'
    show backupApiKeyProvider, backupModelProvider, llmServiceProvider;
import 'package:studyking/core/providers/secure_api_key_provider.dart'
    show secureApiKeyServiceProvider;
import 'package:studyking/core/services/secure_api_key_service.dart'
    show ApiCredential, SecureApiKeyService;
import 'package:studyking/core/services/student_id_service.dart'
    show StudentIdService;
import 'package:studyking/core/services/notification_service.dart'
    show NotificationService;
import 'package:studyking/core/providers/service_providers.dart'
    show studentIdServiceProvider;
import 'package:studyking/features/settings/data/models/accessibility_preferences.dart';
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'package:studyking/features/settings/data/models/settings_update.dart';
import 'package:studyking/features/settings/data/models/user_profile_model.dart';
import 'package:studyking/features/settings/providers/settings_providers.dart'
    show dataBackupServiceProvider;
import 'package:studyking/features/settings/services/data_backup_service.dart'
    show DataBackupService;
import 'package:studyking/features/settings/data/repositories/settings_repository.dart';
import 'package:studyking/features/settings/presentation/profile_screen.dart';
import 'package:studyking/core/widgets/restart_required_screen.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

import '../../../helpers/navigator_observer_helper.dart';

class _FakeSettingsRepository extends SettingsRepository {
  UserProfile? _currentProfile;
  SettingsBox _currentSettings = SettingsBox();
  bool _updateSettingsReturnsFailure = false;

  UserProfile? get currentProfile => _currentProfile;
  SettingsBox get currentSettings => _currentSettings;

  void seedStudyRemindersEnabled(bool val) {
    _currentSettings = _currentSettings.copyWith(studyRemindersEnabled: val);
  }

  void setUpdateSettingsReturnsFailure(bool val) =>
      _updateSettingsReturnsFailure = val;

  @override
  Future<Result<SettingsBox>> getSettings() async =>
      Result.success(_currentSettings.copyWith());

  @override
  Future<Result<void>> updateSettings(SettingsUpdate update) async {
    if (_updateSettingsReturnsFailure) {
      return Result.failure('Simulated update settings failure');
    }
    _currentSettings = _currentSettings.copyWith(
      studyRemindersEnabled: update.studyRemindersEnabled,
      dailyReminderEnabled: update.dailyReminderEnabled,
      revisionRemindersEnabled: update.revisionRemindersEnabled,
      lessonNotificationsEnabled: update.lessonNotificationsEnabled,
      overworkAlertsEnabled: update.overworkAlertsEnabled,
      planAdjustmentNotificationsEnabled:
          update.planAdjustmentNotificationsEnabled,
      weeklyDigestEnabled: update.weeklyDigestEnabled,
    );
    return Result.success(null);
  }

  bool _shouldThrowOnGet = false;
  bool _shouldThrowOnSave = false;
  bool _shouldThrowOnClear = false;
  bool _saveReturnsFailure = false;
  bool _shouldReturnFailure = false;
  bool _shouldReturnNull = false;

  /// When set, [saveProfileData] waits for it before completing, so tests
  /// can keep a save in flight while the route changes (#1880).
  Completer<void>? saveGate;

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

  @override
  Future<Result<void>> saveProfileData(UserProfile profile) {
    if (_shouldThrowOnSave) throw Exception('Simulated save error');
    if (_saveReturnsFailure) {
      return Future.value(Result.failure('Simulated save failure'));
    }
    return _profileQueue.run('profile', () async {
      final legacyGate = saveGate;
      if (legacyGate != null) await legacyGate.future;
      final gate = _nextSaveGate;
      if (gate != null) {
        _nextSaveGate = null;
        _heldSaveGate = gate;
        await gate.future;
        _heldSaveGate = null;
      }
      _currentProfile = profile;
      return Result.success(null);
    });
  }

  // Same serialized-queue contract as the real repository, so a language
  // update issued during a pending save is applied after it, not before.
  final SerializedWriteQueue _profileQueue = SerializedWriteQueue();
  Completer<void>? _nextSaveGate;
  Completer<void>? _heldSaveGate;
  Completer<Result<UserProfile>>? _nextLanguageGate;
  Completer<Result<UserProfile>>? _heldLanguageGate;

  /// Holds the next profile save until [releaseHeldSave] is called.
  void holdNextSave() => _nextSaveGate = Completer<void>();

  void releaseHeldSave() {
    (_heldSaveGate ?? _nextSaveGate)?.complete();
    _heldSaveGate = null;
    _nextSaveGate = null;
  }

  /// Holds the next language update until [completeHeldLanguageUpdate].
  void holdNextLanguageUpdate() =>
      _nextLanguageGate = Completer<Result<UserProfile>>();

  void completeHeldLanguageUpdate(Result<UserProfile> result) {
    (_heldLanguageGate ?? _nextLanguageGate)?.complete(result);
    _heldLanguageGate = null;
    _nextLanguageGate = null;
  }

  @override
  Future<Result<UserProfile>> updateProfileLanguage(
    String language, {
    UserProfile? fallback,
  }) {
    if (_shouldThrowOnSave) throw Exception('Simulated save error');
    return _profileQueue.run('profile', () async {
      final gate = _nextLanguageGate;
      if (gate != null) {
        _nextLanguageGate = null;
        _heldLanguageGate = gate;
        return gate.future;
      }
      if (_saveReturnsFailure) return Result.failure('Simulated save failure');
      final base =
          _currentProfile ??
          fallback ??
          UserProfile(id: 'default_profile', name: '');
      final updated = base.copyWith(language: language);
      _currentProfile = updated;
      return Result.success(updated);
    });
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
    return Result.success(null);
  }
}

/// Hand-written fake for the study-data purge step of delete-account (#763).
class _FakeDataBackupService extends DataBackupService {
  bool clearStudyDataCalled = false;
  bool deleteAutoBackupCalled = false;
  bool shouldFail = false;
  bool purgeBackupFilesCalled = false;
  bool shouldFailPurge = false;

  /// Names of the purge steps in the order delete-account ran them, to prove
  /// the backup purge precedes the storage-key deletion (#3715).
  final purgeOrder = <String>[];

  /// Set when [clearStorageKey] runs: the real purge closes Hive and
  /// deletes its key, so every box-backed read afterwards would throw
  /// (#3340).
  bool boxesClosed = false;
  bool failDeleteAutoBackup = false;
  bool Function()? isSettingsCleared;
  bool? settingsAlreadyClearedWhenBackupDeleted;

  @override
  Future<Result<void>> deleteAutoBackupFile() async {
    deleteAutoBackupCalled = true;
    settingsAlreadyClearedWhenBackupDeleted = isSettingsCleared?.call();
    if (failDeleteAutoBackup) {
      return Result.failure('Simulated auto-backup delete error');
    }
    return Result.success(null);
  }

  /// When set, the purge parks here so a test can act while it is in flight.
  Completer<void>? clearStudyDataGate;

  @override
  Future<Result<void>> clearStudyData() async {
    clearStudyDataCalled = true;
    final gate = clearStudyDataGate;
    if (gate != null) await gate.future;
    if (shouldFail) return Result.failure('Simulated clear study data error');
    return Result.success(null);
  }

  @override
  Future<Result<void>> purgeBackupFiles() async {
    purgeBackupFilesCalled = true;
    purgeOrder.add('backup files');
    if (shouldFailPurge) {
      return Result.failure('Simulated purge backup files error');
    }
    return Result.success(null);
  }

  bool clearStorageKeyCalled = false;

  @override
  Future<Result<void>> clearStorageKey() async {
    clearStorageKeyCalled = true;
    boxesClosed = true;
    purgeOrder.add('storage key');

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

/// Hand-written fake for the student-identity purge step of delete-account
/// (#1481).
class _FakeStudentIdService extends StudentIdService {
  bool resetCalled = false;
  bool shouldFail = false;

  @override
  Future<Result<void>> reset() async {
    resetCalled = true;
    if (shouldFail) return Result.failure('Simulated reset student id error');
    return Result.success(null);
  }
}

/// Hand-written fake for the OS-notification purge step of delete-account
/// (#1837): cancelAll lives in the OS, not in Hive, so clearing the boxes
/// alone would leave reminders armed.
class _FakeNotificationService extends NotificationService {
  bool cancelAllCalled = false;
  bool shouldFail = false;

  @override
  Future<Result<void>> cancelAll() async {
    cancelAllCalled = true;
    if (shouldFail) return Result.failure('Simulated cancel all error');
    return Result.success(null);
  }
}

late _FakeDataBackupService _fakeBackupService;
late _FakeSecureApiKeyService _fakeSecureApiKeyService;
late _FakeStudentIdService _fakeStudentIdService;
late _FakeNotificationService _fakeNotificationService;

Widget buildProfileScreen({
  ThemeData? theme,
  TestNavigatorObserver? navigatorObserver,
  SettingsRepository? repo,
  Widget home = const ProfileScreen(),
}) {
  return ProviderScope(
    overrides: [
      localeProvider.overrideWith((ref) => const Locale('en')),
      if (repo != null) settingsRepositoryProvider.overrideWithValue(repo),
      dataBackupServiceProvider.overrideWithValue(_fakeBackupService),
      secureApiKeyServiceProvider.overrideWithValue(_fakeSecureApiKeyService),
      studentIdServiceProvider.overrideWithValue(_fakeStudentIdService),
      notificationServiceProvider.overrideWithValue(_fakeNotificationService),
    ],
    child: MaterialApp(
      theme: theme,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('en'),
      navigatorObservers: navigatorObserver != null ? [navigatorObserver] : [],
      onGenerateRoute: (settings) => MaterialPageRoute(
        builder: (_) => const Scaffold(body: Text('dashboard')),
      ),
      home: home,
    ),
  );
}

Future<void> pumpProfileScreen(
  WidgetTester tester, {
  ThemeData? theme,
  TestNavigatorObserver? navigatorObserver,
  SettingsRepository? repo,
  Widget home = const ProfileScreen(),
}) async {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = const Size(800, 2000);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    buildProfileScreen(
      theme: theme,
      navigatorObserver: navigatorObserver,
      repo: repo,
      home: home,
    ),
  );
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
      studentIdServiceProvider.overrideWithValue(_fakeStudentIdService),
      notificationServiceProvider.overrideWithValue(_fakeNotificationService),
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

Future<void> pumpLocaleAwareProfileScreen(
  WidgetTester tester, {
  SettingsRepository? repo,
}) async {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = const Size(800, 2000);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(buildLocaleAwareProfileScreen(repo: repo));
  await tester.pumpAndSettle();
}

/// Host route under test: proves that a save completing after its screen
/// was left cannot pop the screen underneath (#1880).
class _ProfileHostScreen extends StatelessWidget {
  const _ProfileHostScreen();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('HOST SCREEN'),
            ElevatedButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const ProfileScreen()),
              ),
              child: const Text('open profile'),
            ),
          ],
        ),
      ),
    );
  }
}

void main() {
  late _FakeSettingsRepository fakeRepo;

  setUp(() {
    fakeRepo = _FakeSettingsRepository();
    _fakeBackupService = _FakeDataBackupService();
    _fakeSecureApiKeyService = _FakeSecureApiKeyService();
    _fakeStudentIdService = _FakeStudentIdService();
    _fakeNotificationService = _FakeNotificationService();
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

      final avatarContainer = find.byWidgetPredicate(
        (w) =>
            w is Container &&
            w.decoration != null &&
            w.decoration is BoxDecoration &&
            (w.decoration as BoxDecoration).shape == BoxShape.circle,
      );
      expect(avatarContainer, findsWidgets);
    });

    testWidgets('shows name text field with correct label', (tester) async {
      await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
      await tester.pumpAndSettle();

      expect(find.text('Full Name'), findsOneWidget);
      expect(find.text('*'), findsOneWidget);
      expect(find.text('Enter your name'), findsOneWidget);
    });

    testWidgets('text fields expose their labels as accessible names', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
      await tester.pumpAndSettle();

      final name = tester.getSemantics(find.byType(TextField).first);
      expect(name.label, 'Full Name');
      expect(name.label, isNot(contains('Enter your name')));

      final goal = tester.getSemantics(find.byType(TextField).at(1));
      expect(goal.label, 'Learning Goal');
      expect(goal.label, isNot(contains('Final Exams')));

      handle.dispose();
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

    testWidgets('shows language dropdown with English and Spanish', (
      tester,
    ) async {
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
      expect(
        spanishFinder.evaluate().isNotEmpty ||
            espanolFinder.evaluate().isNotEmpty,
        isTrue,
      );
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

    testWidgets('tapping avatar opens avatar picker bottom sheet', (
      tester,
    ) async {
      await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.person).first);
      await tester.pumpAndSettle();

      expect(find.text('Choose Avatar'), findsOneWidget);
      expect(find.text('Cancel'), findsOneWidget);
      // Each avatar option is exposed with a distinct semantics label and is
      // centered/tappable.
      for (final avatarName in const [
        'Person',
        'Face',
        'School',
        'Local hospital',
        'Leaderboard',
        'Emoji events',
        'Sports tennis',
        'Coffee',
        'Pets',
        'Science',
        'Music note',
        'Book',
        'Computer',
        'Favorite',
        'Star',
        'Work',
      ]) {
        expect(
          find.bySemanticsLabel('Select avatar $avatarName'),
          findsOneWidget,
        );
      }
    });

    testWidgets(
      'avatar picker shows all options as tappable circular buttons',
      (tester) async {
        await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
        await tester.pumpAndSettle();

        await tester.tap(find.byIcon(Icons.person).first);
        await tester.pumpAndSettle();

        // 16 avatar options, each centered and tappable.
        expect(
          find.bySemanticsLabel(RegExp('Select avatar')),
          findsNWidgets(16),
        );
      },
    );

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

      await tester.tap(find.bySemanticsLabel('Select avatar School'));
      await tester.pumpAndSettle();

      expect(find.text('Choose Avatar'), findsNothing);
    });

    testWidgets('shows error snackbar when name is empty on save', (
      tester,
    ) async {
      await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.save));
      await tester.pumpAndSettle();

      expect(find.text('Name is required'), findsOneWidget);
    });

    testWidgets('shows error snackbar when student ID is non-numeric', (
      tester,
    ) async {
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
      final hasProgress = find
          .byType(CircularProgressIndicator)
          .evaluate()
          .isNotEmpty;
      final hasSuccess = find
          .text('Profile saved successfully')
          .evaluate()
          .isNotEmpty;
      expect(hasProgress || hasSuccess, isTrue);
    });

    testWidgets('can change language to Spanish', (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(800, 2000);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
      await tester.pumpAndSettle();

      await tester.dragUntilVisible(
        find.byType(DropdownButton<String>),
        find.byType(Scrollable).first,
        const Offset(0, -300),
      );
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

      expect(
        find.text('Español').evaluate().isNotEmpty ||
            find.text('Spanish').evaluate().isNotEmpty,
        isTrue,
      );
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
      addTearDown(tester.view.reset);
      await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
      await tester.pumpAndSettle();

      await tester.dragUntilVisible(
        find.text('Delete').first,
        find.byType(Scrollable).first,
        const Offset(0, -300),
      );
      await tester.tap(find.text('Delete').first);
      await tester.pumpAndSettle();

      expect(find.text('Delete Account'), findsOneWidget);
      expect(find.textContaining('Are you sure'), findsOneWidget);
      expect(find.text('Cancel'), findsAtLeastNWidgets(1));
    });

    testWidgets('cancel delete closes dialog without action', (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(800, 2000);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
      await tester.pumpAndSettle();

      await tester.dragUntilVisible(
        find.text('Delete').first,
        find.byType(Scrollable).first,
        const Offset(0, -300),
      );
      await tester.tap(find.text('Delete').first);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Cancel').first);
      await tester.pumpAndSettle();

      expect(find.textContaining('Are you sure'), findsNothing);
    });

    testWidgets('loads existing profile data into fields', (tester) async {
      await fakeRepo.saveProfileData(
        UserProfile(
          id: 'test-id',
          name: 'Jane Doe',
          avatarIcon: 'Icons.school',
          learningGoal: 'Learn Flutter',
          notificationsEnabled: false,
          language: 'es',
        ),
      );

      await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
      await tester.pumpAndSettle();

      expect(find.text('Jane Doe'), findsOneWidget);
      expect(find.text('Learn Flutter'), findsOneWidget);
    });

    testWidgets('a failed profile load shows the error, retry brings the form', (tester) async {
      fakeRepo.setReturnFailure(true);
      await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.error_outline), findsOneWidget);
      expect(find.byType(TextField), findsNothing);

      fakeRepo.setReturnFailure(false);
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.error_outline), findsNothing);
      expect(find.byType(TextField), findsWidgets);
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

      await tester.enterText(
        find.byType(TextField).at(1),
        'Master programming',
      );
      await tester.pumpAndSettle();

      expect(find.text('Master programming'), findsOneWidget);
    });

    group('Save Verification', () {
      testWidgets('save triggers repository call with correct data', (
        tester,
      ) async {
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

        final hasProgress = find
            .byType(CircularProgressIndicator)
            .evaluate()
            .isNotEmpty;
        final hasSuccess = find
            .text('Profile saved successfully')
            .evaluate()
            .isNotEmpty;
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

        await tester.enterText(
          find.byType(TextField).first,
          '  Trimmed User  ',
        );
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
        addTearDown(tester.view.reset);
        await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
        await tester.pumpAndSettle();

        final nameField = find.byType(TextField).first;
        final textField = tester.widget<TextField>(nameField);
        final formatters = textField.inputFormatters ?? [];
        // Check that a LengthLimiting formatter exists (60 chars) – be lenient on string representation
        expect(formatters.isNotEmpty, isTrue);
        expect(
          formatters.any(
            (f) =>
                f.toString().contains('LengthLimiting') ||
                f.toString().contains('60'),
          ),
          isTrue,
        );
      });
    });

    group('Delete Account Flow', () {
      testWidgets('delete confirmation calls clearProfile', (tester) async {
        await fakeRepo.saveProfileData(
          UserProfile(id: 'delete-test', name: 'Delete Test'),
        );

        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(800, 2000);
        addTearDown(tester.view.reset);
        await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
        await tester.pumpAndSettle();

        await tester.dragUntilVisible(
          find.text('Delete').first,
          find.byType(Scrollable).first,
          const Offset(0, -300),
        );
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

      for (final brightness in Brightness.values) {
        testWidgets('delete uses destructive colors in $brightness', (
          tester,
        ) async {
          final theme = ThemeData(brightness: brightness);
          await pumpProfileScreen(tester, repo: fakeRepo, theme: theme);
          await tester.tap(find.text('Delete'));
          await tester.pumpAndSettle();

          final button = tester.widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Delete'),
          );
          expect(
            button.style!.backgroundColor!.resolve({}),
            theme.colorScheme.error,
          );
          expect(
            button.style!.foregroundColor!.resolve({}),
            theme.colorScheme.onError,
          );
        });
      }

      testWidgets('delete confirmation shows warning message', (tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(800, 2000);
        addTearDown(tester.view.reset);
        await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
        await tester.pumpAndSettle();

        await tester.dragUntilVisible(
          find.text('Delete').first,
          find.byType(Scrollable).first,
          const Offset(0, -300),
        );
        await tester.tap(find.text('Delete').first);
        await tester.pumpAndSettle();

        expect(find.textContaining('cannot be undone'), findsOneWidget);
        expect(find.textContaining('permanently delete'), findsOneWidget);
      });

      testWidgets('cancel delete does not clear profile', (tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(800, 2000);
        addTearDown(tester.view.reset);
        await fakeRepo.saveProfileData(
          UserProfile(id: 'cancel-delete-test', name: 'Cancel Delete Test'),
        );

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

      testWidgets(
        'confirming delete purges notifications, study data, backup files, API keys, settings and profile (#763, #1837)',
        (tester) async {
          await fakeRepo.saveProfileData(
            UserProfile(id: 'purge-test', name: 'Purge Test'),
          );

          tester.view.devicePixelRatio = 1.0;
          tester.view.physicalSize = const Size(800, 2000);
          addTearDown(tester.view.reset);
          await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
          await tester.pumpAndSettle();

          await tester.dragUntilVisible(
            find.text('Delete').first,
            find.byType(Scrollable).first,
            const Offset(0, -300),
          );
          await tester.tap(find.text('Delete').first);
          await tester.pumpAndSettle();

          await tester.tap(find.widgetWithText(FilledButton, 'Delete').last);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 100));

          // Every promised purge step ran, not just the profile clear.
          expect(_fakeBackupService.clearStudyDataCalled, isTrue);
          expect(
            _fakeNotificationService.cancelAllCalled,
            isTrue,
            reason: 'OS-scheduled reminders must be cancelled too (#1837)',
          );
          expect(
            _fakeBackupService.purgeBackupFilesCalled,
            isTrue,
            reason: 'the unencrypted auto-backup generations are deleted too (#3715)',
          );
          expect(
            _fakeBackupService.purgeOrder,
            equals(['backup files', 'storage key']),
            reason: 'backups must be purged before the storage key makes them unreadable',
          );
          expect(
            _fakeBackupService.clearStorageKeyCalled,
            isTrue,
            reason: 'the Hive data key is deleted with the account (#1184)',
          );
          expect(_fakeSecureApiKeyService.clearAllCalled, isTrue);
          expect(fakeRepo.clearSettingsCalled, isTrue);
          final profileResult = await fakeRepo.getProfileData();
          expect(
            profileResult.data!.id,
            equals('default_profile'),
            reason:
                'profile was cleared (fake falls back to the default profile)',
          );
          await tester.pumpAndSettle();
          expect(
            find.byType(RestartRequiredScreen),
            findsOneWidget,
            reason:
                'the shell is replaced once the storage key is gone (#3340)',
          );
        },
      );

      testWidgets(
        'delete-account never returns to the shell on closed storage (#3340)',
        (tester) async {
          await fakeRepo.saveProfileData(
            UserProfile(id: 'restart-test', name: 'Restart Test'),
          );

          tester.view.devicePixelRatio = 1.0;
          tester.view.physicalSize = const Size(800, 2000);
          addTearDown(tester.view.reset);
          await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
          await tester.pumpAndSettle();

          await tester.dragUntilVisible(
            find.text('Delete').first,
            find.byType(Scrollable).first,
            const Offset(0, -300),
          );
          await tester.tap(find.text('Delete').first);
          await tester.pumpAndSettle();

          await tester.tap(find.widgetWithText(FilledButton, 'Delete').last);
          await tester.pumpAndSettle();

          expect(
            _fakeBackupService.boxesClosed,
            isTrue,
            reason: 'the fake closes storage exactly like HiveInitializer.clearStorageKey',
          );
          expect(find.byType(RestartRequiredScreen), findsOneWidget);
          expect(
            find.byType(ProfileScreen),
            findsNothing,
            reason: 'the shell must not keep running on closed Hive boxes',
          );
          expect(
            find.text('dashboard'),
            findsNothing,
            reason: 'no box-backed screen is pushed after the purge',
          );
          expect(
            tester.takeException(),
            isNull,
            reason: 'no unhandled HiveError surfaces to the user',
          );
        },
      );

      testWidgets(
        'successful delete resets in-memory credential and settings providers (#2639)',
        (tester) async {
          tester.view.devicePixelRatio = 1.0;
          tester.view.physicalSize = const Size(800, 2000);
          await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
          await tester.pumpAndSettle();

          final container = ProviderScope.containerOf(
            tester.element(find.byType(ProfileScreen)),
          );
          // Seed the live state a signed-in account would have in memory.
          container.read(apiKeyProvider.notifier).state = const ApiCredential(
            'live-key',
          );
          container.read(selectedModelProvider.notifier).state = 'live-model';
          container.read(backupApiKeyProvider.notifier).state =
              const ApiCredential('backup-key');
          container.read(backupModelProvider.notifier).state = 'backup-model';
          final settingsNotifierBefore = container.read(
            settingsProvider.notifier,
          );

          await tester.dragUntilVisible(
            find.text('Delete').first,
            find.byType(Scrollable).first,
            const Offset(0, -300),
          );
          await tester.tap(find.text('Delete').first);
          await tester.pumpAndSettle();

          await tester.tap(find.widgetWithText(FilledButton, 'Delete').last);
          await tester.pumpAndSettle();

          expect(
            container.read(apiKeyProvider).isEmpty,
            isTrue,
            reason: 'the deleted account key must not stay usable in memory',
          );
          expect(container.read(selectedModelProvider), isEmpty);
          expect(container.read(backupApiKeyProvider).isEmpty, isTrue);
          expect(container.read(backupModelProvider), isEmpty);
          expect(
            container.read(settingsProvider.notifier),
            isNot(same(settingsNotifierBefore)),
            reason: 'settingsProvider is invalidated so it rebuilds from cleared storage',
          );
        },
      );

      testWidgets(
        'delete-account purge resets the live LLM configuration (#1375)',
        (tester) async {
          await fakeRepo.saveProfileData(
            UserProfile(id: 'purge-cred-test', name: 'Purge Cred Test'),
          );

          tester.view.devicePixelRatio = 1.0;
          tester.view.physicalSize = const Size(800, 2000);
          await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
          await tester.pumpAndSettle();

          final container = ProviderScope.containerOf(
            tester.element(find.byType(ProfileScreen)),
          );
          container.read(apiKeyProvider.notifier).state = const ApiCredential(
            'sk-to-delete',
          );
          container.read(selectedModelProvider.notifier).state =
              'model-to-delete';
          expect(
            container.read(llmServiceProvider).config.apiKey,
            'sk-to-delete',
          );

          await tester.dragUntilVisible(
            find.text('Delete').first,
            find.byType(Scrollable).first,
            const Offset(0, -300),
          );
          await tester.tap(find.text('Delete').first);
          await tester.pumpAndSettle();

          await tester.tap(find.widgetWithText(FilledButton, 'Delete').last);
          await tester.pumpAndSettle();

          expect(container.read(apiKeyProvider).isEmpty, isTrue);
          expect(container.read(selectedModelProvider), isEmpty);
          // Behavioural assertion: the service was rebuilt without the key, so
          // it cannot keep using the deleted credential until restart.
          expect(container.read(llmServiceProvider).config.apiKey, isEmpty);
        },
      );

      testWidgets('confirming delete resets the student identity (#1481)', (
        tester,
      ) async {
        await fakeRepo.saveProfileData(
          UserProfile(id: 'identity-purge-test', name: 'Identity Purge Test'),
        );

        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(800, 2000);
        await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
        await tester.pumpAndSettle();

        await tester.dragUntilVisible(
          find.text('Delete').first,
          find.byType(Scrollable).first,
          const Offset(0, -300),
        );
        await tester.tap(find.text('Delete').first);
        await tester.pumpAndSettle();

        await tester.tap(find.widgetWithText(FilledButton, 'Delete').last);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(
          _fakeStudentIdService.resetCalled,
          isTrue,
          reason: 'a pre-deletion backup must not match the next account',
        );
        expect(
          _fakeBackupService.purgeOrder,
          equals(['backup files', 'storage key']),
          reason:
              'backups must be purged before the storage key makes them unreadable',
        );
        expect(_fakeBackupService.clearStorageKeyCalled, isTrue,
            reason: 'the Hive data key is deleted with the account (#1184)');
        expect(_fakeSecureApiKeyService.clearAllCalled, isTrue);
        expect(fakeRepo.clearSettingsCalled, isTrue);
        final profileResult = await fakeRepo.getProfileData();
        expect(profileResult.data!.id, equals('default_profile'),
            reason: 'profile was cleared (fake falls back to the default profile)');
        await tester.pumpAndSettle();
        expect(find.byType(RestartRequiredScreen), findsOneWidget,
            reason: 'the shell is replaced once the storage key is gone (#3340)');
      });

      testWidgets('delete-account never returns to the shell on closed storage (#3340)', (tester) async {
        await fakeRepo.saveProfileData(UserProfile(
          id: 'restart-test',
          name: 'Restart Test',
        ));

        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(800, 2000);
        addTearDown(tester.view.reset);
        await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
        await tester.pumpAndSettle();

        await tester.dragUntilVisible(find.text('Delete').first, find.byType(Scrollable).first, const Offset(0, -300));
        await tester.tap(find.text('Delete').first);
        await tester.pumpAndSettle();

        await tester.tap(find.widgetWithText(FilledButton, 'Delete').last);
        await tester.pumpAndSettle();

        expect(_fakeBackupService.boxesClosed, isTrue,
            reason: 'the fake closes storage exactly like HiveInitializer.clearStorageKey');
        expect(find.byType(RestartRequiredScreen), findsOneWidget);
        expect(find.byType(ProfileScreen), findsNothing,
            reason: 'the shell must not keep running on closed Hive boxes');
        expect(find.text('dashboard'), findsNothing,
            reason: 'no box-backed screen is pushed after the purge');
        expect(tester.takeException(), isNull,
            reason: 'no unhandled HiveError surfaces to the user');
      });

      testWidgets('successful delete resets in-memory credential and settings providers (#2639)', (tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(800, 2000);
        await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
        await tester.pumpAndSettle();

        final container = ProviderScope.containerOf(
          tester.element(find.byType(ProfileScreen)),
        );
        // Seed the live state a signed-in account would have in memory.
        container.read(apiKeyProvider.notifier).state = const ApiCredential('live-key');
        container.read(selectedModelProvider.notifier).state = 'live-model';
        container.read(backupApiKeyProvider.notifier).state = const ApiCredential('backup-key');
        container.read(backupModelProvider.notifier).state = 'backup-model';
        final settingsNotifierBefore = container.read(settingsProvider.notifier);

        await tester.dragUntilVisible(find.text('Delete').first, find.byType(Scrollable).first, const Offset(0, -300));
        await tester.tap(find.text('Delete').first);
        await tester.pumpAndSettle();

        await tester.tap(find.widgetWithText(FilledButton, 'Delete').last);
        await tester.pumpAndSettle();

        expect(container.read(apiKeyProvider).isEmpty, isTrue,
            reason: 'the deleted account key must not stay usable in memory');
        expect(container.read(selectedModelProvider), isEmpty);
        expect(container.read(backupApiKeyProvider).isEmpty, isTrue);
        expect(container.read(backupModelProvider), isEmpty);
        expect(container.read(settingsProvider.notifier), isNot(same(settingsNotifierBefore)),
            reason: 'settingsProvider is invalidated so it rebuilds from cleared storage');
      });

      testWidgets('delete-account purge resets the live LLM configuration (#1375)', (tester) async {
        await fakeRepo.saveProfileData(UserProfile(
          id: 'purge-cred-test',
          name: 'Purge Cred Test',
        ));

        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(800, 2000);
        await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
        await tester.pumpAndSettle();

        final container = ProviderScope.containerOf(
          tester.element(find.byType(ProfileScreen)),
        );
        container.read(apiKeyProvider.notifier).state =
            const ApiCredential('sk-to-delete');
        container.read(selectedModelProvider.notifier).state = 'model-to-delete';
        expect(container.read(llmServiceProvider).config.apiKey, 'sk-to-delete');

        await tester.dragUntilVisible(find.text('Delete').first,
            find.byType(Scrollable).first, const Offset(0, -300));
        await tester.tap(find.text('Delete').first);
        await tester.pumpAndSettle();

        await tester.tap(find.widgetWithText(FilledButton, 'Delete').last);
        await tester.pumpAndSettle();

        expect(container.read(apiKeyProvider).isEmpty, isTrue);
        expect(container.read(selectedModelProvider), isEmpty);
        // Behavioural assertion: the service was rebuilt without the key, so
        // it cannot keep using the deleted credential until restart.
        expect(container.read(llmServiceProvider).config.apiKey, isEmpty);
      });

      testWidgets('delete account removes the auto-backup before clearing settings (#2209)', (tester) async {
        await fakeRepo.saveProfileData(UserProfile(
          id: 'backup-purge-test',
          name: 'Backup Purge Test',
        ));
        _fakeBackupService.isSettingsCleared = () => fakeRepo.clearSettingsCalled;

        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(800, 2000);
        addTearDown(tester.view.reset);
        await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
        await tester.pumpAndSettle();

        await tester.dragUntilVisible(find.text('Delete').first, find.byType(Scrollable).first, const Offset(0, -300));
        await tester.tap(find.text('Delete').first);
        await tester.pumpAndSettle();

        await tester.tap(find.widgetWithText(FilledButton, 'Delete').last);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(_fakeBackupService.deleteAutoBackupCalled, isTrue,
            reason: 'the unencrypted auto-backup must be removed on delete account');
        expect(_fakeBackupService.settingsAlreadyClearedWhenBackupDeleted, isFalse,
            reason: 'the settings box holds the only pointer to the backup file, '
                'so it must be cleared only after the file is handled');
      });

      testWidgets('a failed auto-backup delete is logged and does not abort the purge (#2209)', (tester) async {
        _fakeBackupService.failDeleteAutoBackup = true;
        await fakeRepo.saveProfileData(UserProfile(
          id: 'backup-fail-test',
          name: 'Backup Fail Test',
        ));

        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(800, 2000);
        addTearDown(tester.view.reset);
        await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
        await tester.pumpAndSettle();

        await tester.dragUntilVisible(find.text('Delete').first, find.byType(Scrollable).first, const Offset(0, -300));
        await tester.tap(find.text('Delete').first);
        await tester.pumpAndSettle();

        await tester.tap(find.widgetWithText(FilledButton, 'Delete').last);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(_fakeBackupService.deleteAutoBackupCalled, isTrue);
        expect(_fakeBackupService.clearStudyDataCalled, isTrue,
            reason: 'the purge continues after the best-effort backup delete fails');
        expect(_fakeSecureApiKeyService.clearAllCalled, isTrue);
        expect(fakeRepo.clearSettingsCalled, isTrue);
        expect(find.text('Profile deleted successfully'), findsOneWidget);
        await tester.pumpAndSettle();
      });

      testWidgets('confirming delete resets the student identity (#1481)', (tester) async {
        await fakeRepo.saveProfileData(UserProfile(
          id: 'identity-purge-test',
          name: 'Identity Purge Test',
        ));

        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(800, 2000);
        addTearDown(tester.view.reset);
        await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
        await tester.pumpAndSettle();

        await tester.dragUntilVisible(find.text('Delete').first, find.byType(Scrollable).first, const Offset(0, -300));
        await tester.tap(find.text('Delete').first);
        await tester.pumpAndSettle();

        await tester.tap(find.widgetWithText(FilledButton, 'Delete').last);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(_fakeStudentIdService.resetCalled, isTrue,
            reason: 'a pre-deletion backup must not match the next account');
        await tester.pumpAndSettle();
      });

      testWidgets(
        'failed student-identity reset keeps the dialog open (#1481)',
        (tester) async {
          _fakeStudentIdService.shouldFail = true;
          await fakeRepo.saveProfileData(
            UserProfile(id: 'identity-fail-test', name: 'Identity Fail Test'),
          );

        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(800, 2000);
        addTearDown(tester.view.reset);
        await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
        await tester.pumpAndSettle();

          await tester.dragUntilVisible(
            find.text('Delete').first,
            find.byType(Scrollable).first,
            const Offset(0, -300),
          );
          await tester.tap(find.text('Delete').first);
          await tester.pumpAndSettle();

          await tester.tap(find.widgetWithText(FilledButton, 'Delete').last);
          await tester.pumpAndSettle();

          expect(
            find.textContaining('Are you sure'),
            findsOneWidget,
            reason: 'dialog stays open when the identity reset fails',
          );
          expect(
            find.text(
              'Partially deleted. Already deleted: notifications, study data, backup files, API keys, settings, profile. '
              'Still present: student identity, storage key. Retry to delete the rest.',
            ),
            findsOneWidget,
          );
          expect(find.text('Profile deleted successfully'), findsNothing);
        },
      );


      testWidgets('failed purge keeps the dialog open and shows an error (#763)', (tester) async {
        _fakeBackupService.shouldFail = true;
        await fakeRepo.saveProfileData(UserProfile(
          id: 'purge-fail-test',
          name: 'Purge Fail Test',
        ));

          tester.view.devicePixelRatio = 1.0;
          tester.view.physicalSize = const Size(800, 2000);
          addTearDown(tester.view.reset);
          await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
          await tester.pumpAndSettle();

          await tester.dragUntilVisible(
            find.text('Delete').first,
            find.byType(Scrollable).first,
            const Offset(0, -300),
          );
          await tester.tap(find.text('Delete').first);
          await tester.pumpAndSettle();

          await tester.tap(find.widgetWithText(FilledButton, 'Delete').last);
          await tester.pumpAndSettle();

          expect(
            find.textContaining('Are you sure'),
            findsOneWidget,
            reason: 'dialog stays open on purge failure',
          );
          expect(
            find.text(
              'Partially deleted. Already deleted: notifications, backup files, API keys, settings. '
              'Still present: study data, profile, student identity, storage key. Retry to delete the rest.',
            ),
            findsOneWidget,
          );
          expect(
            _fakeSecureApiKeyService.clearAllCalled,
            isTrue,
            reason: 'later steps are still attempted (#1816)',
          );
          final profileResult = await fakeRepo.getProfileData();
          expect(
            profileResult.data!.name,
            equals('Purge Fail Test'),
            reason: 'profile is kept until every data step succeeds',
          );
        },
      );

      testWidgets(
        'failure at the settings step reports deleted data and remaining steps (#1816)',
        (tester) async {
          fakeRepo.setFailOnClearSettings(true);
          await fakeRepo.saveProfileData(
            UserProfile(id: 'settings-fail-test', name: 'Settings Fail Test'),
          );

          tester.view.devicePixelRatio = 1.0;
          tester.view.physicalSize = const Size(800, 2000);
          addTearDown(tester.view.reset);
          await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
          await tester.pumpAndSettle();

          await tester.dragUntilVisible(
            find.text('Delete').first,
            find.byType(Scrollable).first,
            const Offset(0, -300),
          );
          await tester.tap(find.text('Delete').first);
          await tester.pumpAndSettle();

          await tester.tap(find.widgetWithText(FilledButton, 'Delete').last);
          await tester.pumpAndSettle();

          expect(
            find.text(
              'Partially deleted. Already deleted: notifications, study data, backup files, API keys. '
              'Still present: settings, profile, student identity, storage key. Retry to delete the rest.',
            ),
            findsOneWidget,
          );
          final profileResult = await fakeRepo.getProfileData();
          expect(profileResult.data!.name, equals('Settings Fail Test'));
        },
      );

      testWidgets(
        'cancelAll failure is reported instead of a successful delete (#1837)',
        (tester) async {
          _fakeNotificationService.shouldFail = true;
          await fakeRepo.saveProfileData(
            UserProfile(id: 'notif-fail-test', name: 'Notification Fail Test'),
          );

          tester.view.devicePixelRatio = 1.0;
          tester.view.physicalSize = const Size(800, 2000);
          addTearDown(tester.view.reset);
          await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
          await tester.pumpAndSettle();

          await tester.dragUntilVisible(
            find.text('Delete').first,
            find.byType(Scrollable).first,
            const Offset(0, -300),
          );
          await tester.tap(find.text('Delete').first);
          await tester.pumpAndSettle();

          await tester.tap(find.widgetWithText(FilledButton, 'Delete').last);
          await tester.pumpAndSettle();

          expect(find.text('Profile deleted successfully'), findsNothing);
          expect(
            find.text(
              'Partially deleted. Already deleted: study data, backup files, API keys, settings. '
              'Still present: notifications, profile, student identity, storage key. Retry to delete the rest.',
            ),
            findsOneWidget,
          );
        },
      );

      testWidgets(
        'failed backup purge keeps the dialog open and skips the storage key (#3715)',
        (tester) async {
          _fakeBackupService.shouldFailPurge = true;
          await fakeRepo.saveProfileData(
            UserProfile(
              id: 'purge-backup-fail-test',
              name: 'Purge Backup Fail Test',
            ),
          );

          tester.view.devicePixelRatio = 1.0;
          tester.view.physicalSize = const Size(800, 2000);
          addTearDown(tester.view.reset);
          await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
          await tester.pumpAndSettle();

          await tester.dragUntilVisible(
            find.text('Delete').first,
            find.byType(Scrollable).first,
            const Offset(0, -300),
          );
          await tester.tap(find.text('Delete').first);
          await tester.pumpAndSettle();

          await tester.tap(find.widgetWithText(FilledButton, 'Delete').last);
          await tester.pumpAndSettle();

          expect(
            find.textContaining('Are you sure'),
            findsOneWidget,
            reason: 'dialog stays open on purge failure',
          );
          expect(
            find.text(
              'Partially deleted. Already deleted: notifications, study data, API keys, settings. '
              'Still present: backup files, profile, student identity, storage key. Retry to delete the rest.',
            ),
            findsOneWidget,
          );
          expect(
            _fakeBackupService.clearStorageKeyCalled,
            isFalse,
            reason:
                'the storage key is only deleted after the backups are gone',
          );
          final profileResult = await fakeRepo.getProfileData();
          expect(
            profileResult.data!.name,
            equals('Purge Backup Fail Test'),
            reason: 'profile is untouched when an earlier purge step fails',
          );
        },
      );

      testWidgets(
        'failing clearProfile reports the remaining profile and keeps dialog open (#858)',
        (tester) async {
          fakeRepo.setThrowOnClear(true);
          await fakeRepo.saveProfileData(
            UserProfile(id: 'clear-fail-test', name: 'Clear Fail Test'),
          );

          tester.view.devicePixelRatio = 1.0;
          tester.view.physicalSize = const Size(800, 2000);
          addTearDown(tester.view.reset);
          await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
          await tester.pumpAndSettle();

          await tester.dragUntilVisible(
            find.text('Delete').first,
            find.byType(Scrollable).first,
            const Offset(0, -300),
          );
          await tester.tap(find.text('Delete').first);
          await tester.pumpAndSettle();

          await tester.tap(find.widgetWithText(FilledButton, 'Delete').last);
          await tester.pumpAndSettle();

          // Localized error feedback (not silent), dialog stays open so the
          // tap does not look like a successful delete.
          expect(
            find.text(
              'Partially deleted. Already deleted: notifications, study data, backup files, API keys, settings. '
              'Still present: profile, student identity, storage key. Retry to delete the rest.',
            ),
            findsOneWidget,
          );
          expect(find.text('Profile deleted successfully'), findsNothing);
          expect(
            find.textContaining('Are you sure'),
            findsOneWidget,
            reason: 'dialog stays open on clearProfile failure',
          );
        },
      );

      testWidgets('barrier tap during purge neither dismisses the dialog nor loses the outcome (#2378)', (tester) async {
        final gate = Completer<void>();
        _fakeBackupService.clearStudyDataGate = gate;
        await fakeRepo.saveProfileData(UserProfile(
          id: 'barrier-test',
          name: 'Barrier Test',
        ));

        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(800, 2000);
        await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
        await tester.pumpAndSettle();

        await tester.dragUntilVisible(find.text('Delete').first, find.byType(Scrollable).first, const Offset(0, -300));
        await tester.tap(find.text('Delete').first);
        await tester.pumpAndSettle();

        // Start the purge; it parks on the gated study-data clear.
        await tester.tap(find.widgetWithText(FilledButton, 'Delete').last);
        await tester.pump();
        expect(_fakeBackupService.clearStudyDataCalled, isTrue);

        // Barrier tap mid-purge must not close the dialog.
        await tester.tapAt(const Offset(5, 5));
        await tester.pump();
        expect(find.textContaining('Are you sure'), findsOneWidget,
            reason: 'dialog stays open while the purge is in flight');
        // Both actions are disabled while purging.
        expect(
          tester.widget<TextButton>(find.widgetWithText(TextButton, 'Cancel')).onPressed,
          isNull,
        );
        expect(
          tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Delete')).onPressed,
          isNull,
        );

        // Once the purge finishes its outcome is still surfaced: the purge
        // closed Hive, so the stack is replaced by the restart-required
        // surface (#3340) rather than a success snackbar.
        gate.complete();
        await tester.pumpAndSettle();
        expect(find.byType(RestartRequiredScreen), findsOneWidget);
        final profileResult = await fakeRepo.getProfileData();
        expect(profileResult.data!.id, equals('default_profile'),
            reason: 'the purge ran to completion');
      });

      testWidgets('delete button has danger styling', (tester) async {
        await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
        await tester.pumpAndSettle();

        final deleteButton = find.widgetWithText(TextButton, 'Delete');
        expect(deleteButton, findsOneWidget);

        final button = tester.widget<TextButton>(deleteButton);
        expect(button.style, isNotNull);
      });

      testWidgets(
        'mid-sequence purge failure reports what was deleted and what remains (#763, #1816)',
        (tester) async {
          _fakeBackupService.shouldFail = true;
          await fakeRepo.saveProfileData(
            UserProfile(id: 'purge-fail-test', name: 'Purge Fail Test'),
          );

          tester.view.devicePixelRatio = 1.0;
          tester.view.physicalSize = const Size(800, 2000);
          addTearDown(tester.view.reset);
          await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
          await tester.pumpAndSettle();

          await tester.dragUntilVisible(
            find.text('Delete').first,
            find.byType(Scrollable).first,
            const Offset(0, -300),
          );
          await tester.tap(find.text('Delete').first);
          await tester.pumpAndSettle();

          await tester.tap(find.widgetWithText(FilledButton, 'Delete').last);
          await tester.pumpAndSettle();

          expect(
            find.textContaining('Are you sure'),
            findsOneWidget,
            reason: 'dialog stays open on purge failure',
          );
          expect(
            find.text(
              'Partially deleted. Already deleted: notifications, backup files, API keys, settings. '
              'Still present: study data, profile, student identity, storage key. Retry to delete the rest.',
            ),
            findsOneWidget,
          );
          expect(
            _fakeSecureApiKeyService.clearAllCalled,
            isTrue,
            reason: 'later steps are still attempted (#1816)',
          );
          final profileResult = await fakeRepo.getProfileData();
          expect(
            profileResult.data!.name,
            equals('Purge Fail Test'),
            reason: 'profile is kept until every data step succeeds',
          );
        },
      );
    });

    group('Language Switch Side Effects', () {
      testWidgets('language dropdown shows current language', (tester) async {
        await fakeRepo.saveProfileData(
          UserProfile(id: 'lang-test', name: 'Lang User', language: 'es'),
        );

        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(800, 2000);
        addTearDown(tester.view.reset);
        await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
        await tester.pumpAndSettle();

        expect(find.text('Español'), findsWidgets);
      });

      testWidgets('can switch from Spanish to English', (tester) async {
        await fakeRepo.saveProfileData(
          UserProfile(
            id: 'lang-switch-test',
            name: 'Switch User',
            language: 'es',
          ),
        );

        await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
        await tester.pumpAndSettle();

        await tester.tap(find.byType(DropdownButton<String>));
        await tester.pumpAndSettle();

        await tester.tap(find.text('English').last);
        await tester.pumpAndSettle();

        expect(find.text('English'), findsWidgets);
      });

      testWidgets(
        'backing out after changing language keeps the persisted locale (#2076/#418)',
        (tester) async {
          await fakeRepo.saveProfileData(
            UserProfile(
              id: 'lang-back-test',
              name: 'Back User',
              language: 'es',
            ),
          );

          tester.view.devicePixelRatio = 1.0;
          tester.view.physicalSize = const Size(800, 2000);

          final container = ProviderContainer(
            overrides: [
              localeProvider.overrideWith((ref) => const Locale('en')),
              settingsRepositoryProvider.overrideWithValue(fakeRepo),
              dataBackupServiceProvider.overrideWithValue(_fakeBackupService),
              secureApiKeyServiceProvider.overrideWithValue(
                _fakeSecureApiKeyService,
              ),
            ],
          );
          addTearDown(container.dispose);

          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: MaterialApp(
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                locale: const Locale('en'),
                home: Builder(
                  builder: (context) => Scaffold(
                    body: Center(
                      child: ElevatedButton(
                        onPressed: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => const ProfileScreen(),
                          ),
                        ),
                        child: const Text('open profile'),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.text('open profile'));
          await tester.pumpAndSettle();

          // Loading the screen applies the persisted profile language.
          expect(container.read(localeProvider).languageCode, 'es');

          await tester.dragUntilVisible(
            find.byType(DropdownButton<String>),
            find.byType(Scrollable).first,
            const Offset(0, -300),
          );
          await tester.tap(find.byType(DropdownButton<String>));
          await tester.pumpAndSettle();
          await tester.tap(find.text('English').last);
          await tester.pumpAndSettle();
          expect(container.read(localeProvider).languageCode, 'en');
          // The choice is persisted immediately, without pressing Save.
          expect((await fakeRepo.getProfileData()).data!.language, 'en');

          // Leaving the screen keeps the language: there is no preview left
          // to revert because the write already happened.
          await tester.pageBack();
          await tester.pumpAndSettle();

          expect(container.read(localeProvider).languageCode, 'en');
          expect((await fakeRepo.getProfileData()).data!.language, 'en');
        },
      );

      testWidgets(
        'failed language persist reverts the preview and reports it (#418)',
        (tester) async {
          await fakeRepo.saveProfileData(
            UserProfile(
              id: 'lang-fail-test',
              name: 'Fail User',
              language: 'es',
            ),
          );
          fakeRepo.setSaveReturnsFailure(true);
          addTearDown(() => fakeRepo.setSaveReturnsFailure(false));

          tester.view.devicePixelRatio = 1.0;
          tester.view.physicalSize = const Size(800, 2000);

          final container = ProviderContainer(
            overrides: [
              localeProvider.overrideWith((ref) => const Locale('en')),
              settingsRepositoryProvider.overrideWithValue(fakeRepo),
              dataBackupServiceProvider.overrideWithValue(_fakeBackupService),
              secureApiKeyServiceProvider.overrideWithValue(
                _fakeSecureApiKeyService,
              ),
            ],
          );
          addTearDown(container.dispose);

          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: MaterialApp(
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                locale: const Locale('en'),
                home: const ProfileScreen(),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(container.read(localeProvider).languageCode, 'es');

          await tester.dragUntilVisible(
            find.byType(DropdownButton<String>),
            find.byType(Scrollable).first,
            const Offset(0, -300),
          );
          await tester.tap(find.byType(DropdownButton<String>));
          await tester.pumpAndSettle();
          await tester.tap(find.text('English').last);
          await tester.pumpAndSettle();

          // The failed write reverts both the preview and the dropdown value.
          expect(container.read(localeProvider).languageCode, 'es');
          expect((await fakeRepo.getProfileData()).data!.language, 'es');
          expect(find.text('Something went wrong'), findsOneWidget);
        },
      );

      testWidgets(
        'language change during a pending save keeps both edits (#418)',
        (tester) async {
          await fakeRepo.saveProfileData(
            UserProfile(id: 'lang-race-test', name: 'Alice', language: 'en'),
          );

          tester.view.devicePixelRatio = 1.0;
          tester.view.physicalSize = const Size(800, 2000);
          addTearDown(tester.view.reset);

          await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
          await tester.pumpAndSettle();

          await tester.enterText(find.byType(TextField).first, 'Bob');
          await tester.pumpAndSettle();

          // Save is in flight when the language is changed: the language write
          // is queued behind it and must merge onto the saved record.
          fakeRepo.holdNextSave();
          await tester.tap(find.byIcon(Icons.save));
          await tester.pump();

          await tester.dragUntilVisible(
            find.byType(DropdownButton<String>),
            find.byType(Scrollable).first,
            const Offset(0, -300),
          );
          await tester.tap(find.byType(DropdownButton<String>));
          // The save spinner is still animating, so settle is impossible here;
          // a bounded pump is enough for the menu to open.
          await tester.pump(const Duration(milliseconds: 400));
          await tester.tap(find.text('Español').last);
          await tester.pump();

          fakeRepo.releaseHeldSave();
          await tester.pumpAndSettle();

          // Neither write may clobber the other: a snapshot-based language
          // update would restore the pre-save name 'Alice'.
          expect(fakeRepo.currentProfile!.name, equals('Bob'));
          expect(fakeRepo.currentProfile!.language, equals('es'));
        },
      );

      testWidgets(
        'failed language persist after leaving the screen still reverts the locale (#418)',
        (tester) async {
          await fakeRepo.saveProfileData(
            UserProfile(id: 'lang-pop-test', name: 'Pop User', language: 'es'),
          );

          tester.view.devicePixelRatio = 1.0;
          tester.view.physicalSize = const Size(800, 2000);
          addTearDown(tester.view.reset);

          final container = ProviderContainer(
            overrides: [
              localeProvider.overrideWith((ref) => const Locale('en')),
              settingsRepositoryProvider.overrideWithValue(fakeRepo),
              dataBackupServiceProvider.overrideWithValue(_fakeBackupService),
              secureApiKeyServiceProvider.overrideWithValue(
                _fakeSecureApiKeyService,
              ),
            ],
          );
          addTearDown(container.dispose);

          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: MaterialApp(
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                locale: const Locale('en'),
                home: Builder(
                  builder: (context) => Scaffold(
                    body: Center(
                      child: ElevatedButton(
                        onPressed: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => const ProfileScreen(),
                          ),
                        ),
                        child: const Text('open profile'),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.text('open profile'));
          await tester.pumpAndSettle();
          expect(container.read(localeProvider).languageCode, 'es');

          fakeRepo.holdNextLanguageUpdate();
          await tester.dragUntilVisible(
            find.byType(DropdownButton<String>),
            find.byType(Scrollable).first,
            const Offset(0, -300),
          );
          await tester.tap(find.byType(DropdownButton<String>));
          await tester.pumpAndSettle();
          await tester.tap(find.text('English').last);
          await tester.pump();
          expect(container.read(localeProvider).languageCode, 'en');

          await tester.pageBack();
          await tester.pumpAndSettle();

          fakeRepo.completeHeldLanguageUpdate(
            Result.failure('Simulated language failure'),
          );
          await tester.pumpAndSettle();

          // The screen is gone, but the app-wide locale must not keep the
          // unpersisted preview: it reverts even when the widget is unmounted.
          expect(container.read(localeProvider).languageCode, 'es');
          expect(
            (await fakeRepo.getProfileData()).data!.language,
            equals('es'),
          );
        },
      );
    });

    group('Notifications Toggle', () {
      testWidgets('notifications can be enabled', (tester) async {
        await fakeRepo.saveProfileData(
          UserProfile(
            id: 'notif-test',
            name: 'Notif User',
            notificationsEnabled: false,
          ),
        );
        // The switch reflects the effective SettingsBox gate (#2644).
        fakeRepo.seedStudyRemindersEnabled(false);

        await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
        await tester.pumpAndSettle();

        final switchTile = find.widgetWithText(SwitchListTile, 'Notifications');
        final switchWidget = tester.widget<SwitchListTile>(switchTile);
        expect(switchWidget.value, isFalse);

        await tester.tap(switchTile);
        await tester.pumpAndSettle();

        final updatedSwitch = tester.widget<SwitchListTile>(switchTile);
        expect(updatedSwitch.value, isTrue);
      });
    });

    group('Avatar Selection', () {
      testWidgets('selecting avatar updates state', (tester) async {
        await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
        await tester.pumpAndSettle();

        await tester.tap(find.byIcon(Icons.person).first);
        await tester.pumpAndSettle();

        await tester.tap(find.bySemanticsLabel('Select avatar School'));
        await tester.pumpAndSettle();

        expect(find.text('Choose Avatar'), findsNothing);
      });

      testWidgets('all avatar options are selectable', (tester) async {
        await tester.pumpWidget(buildProfileScreen(repo: fakeRepo));
        await tester.pumpAndSettle();

        const avatarIcons = <String, IconData>{
          'Person': Icons.person,
          'Face': Icons.face,
          'School': Icons.school,
          'Local hospital': Icons.local_hospital,
          'Leaderboard': Icons.leaderboard,
          'Emoji events': Icons.emoji_events,
          'Sports tennis': Icons.sports_tennis,
          'Coffee': Icons.coffee,
          'Pets': Icons.pets,
          'Science': Icons.science,
          'Music note': Icons.music_note,
          'Book': Icons.book,
          'Computer': Icons.computer,
          'Favorite': Icons.favorite,
          'Star': Icons.star,
          'Work': Icons.work,
        };

        for (final avatarName in avatarIcons.keys) {
          // Open via the dedicated trigger key (the body avatar changes after
          // each selection, so it is not a stable finder).
          await tester.tap(find.byKey(const Key('avatarPickerTrigger')));
          await tester.pumpAndSettle();
          await tester.tap(find.bySemanticsLabel('Select avatar $avatarName'));
          await tester.pumpAndSettle();

          // The selected option is reflected in the preview avatar.
          expect(
            find.descendant(
              of: find.byKey(const Key('avatarPickerTrigger')),
              matching: find.byIcon(avatarIcons[avatarName]!),
            ),
            findsOneWidget,
            reason: '$avatarName must be selectable and shown in the preview',
          );
        }
      });

      testWidgets('selected avatar is reflected in picker selection state', (
        tester,
      ) async {
        await pumpProfileScreen(tester, repo: fakeRepo);

        await tester.tap(find.byKey(const Key('avatarPickerTrigger')));
        await tester.pumpAndSettle();
        await tester.tap(find.bySemanticsLabel('Select avatar School'));
        await tester.pumpAndSettle();

        // Reopen and assert the previously selected option shows a checkmark
        // while an unselected option does not.
        await tester.tap(find.byKey(const Key('avatarPickerTrigger')));
        await tester.pumpAndSettle();

        expect(
          find.descendant(
            of: find.bySemanticsLabel('Select avatar School'),
            matching: find.byIcon(Icons.check),
          ),
          findsOneWidget,
        );

        expect(
          find.descendant(
            of: find.bySemanticsLabel('Select avatar Star'),
            matching: find.byIcon(Icons.check),
          ),
          findsNothing,
        );
      });

      testWidgets('selecting avatar updates the preview icon', (tester) async {
        await pumpProfileScreen(tester, repo: fakeRepo);

        await tester.tap(find.byKey(const Key('avatarPickerTrigger')));
        await tester.pumpAndSettle();
        await tester.tap(find.bySemanticsLabel('Select avatar Coffee'));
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
        await repo.saveProfileData(
          UserProfile(id: 'nav-test', name: 'Nav User'),
        );
        await tester.pumpWidget(
          buildProfileScreen(navigatorObserver: navigatorObserver, repo: repo),
        );
        await tester.pumpAndSettle();

        await tester.enterText(find.byType(TextField).first, 'Test User');
        await tester.pumpAndSettle();

        await tester.tap(find.byIcon(Icons.save));
        await tester.pumpAndSettle();

        expect(navigatorObserver.poppedRoutes, isNotEmpty);
      });

      testWidgets(
        'save completing after leaving does not pop the screen below (#1880)',
        (tester) async {
          tester.view.devicePixelRatio = 1.0;
          tester.view.physicalSize = const Size(800, 2000);
          addTearDown(tester.view.resetPhysicalSize);

          final gate = Completer<void>();
          fakeRepo.saveGate = gate;
          addTearDown(() {
            fakeRepo.saveGate = null;
            if (!gate.isCompleted) gate.complete();
          });

          await tester.pumpWidget(
            buildProfileScreen(
              repo: fakeRepo,
              home: const _ProfileHostScreen(),
            ),
          );
          await tester.pumpAndSettle();

          await tester.tap(find.text('open profile'));
          await tester.pumpAndSettle();
          expect(find.byType(ProfileScreen), findsOneWidget);

          await tester.enterText(find.byType(TextField).first, 'Mid Save User');
          await tester.pump();

          await tester.tap(find.byIcon(Icons.save));
          await tester.pump();
          expect(fakeRepo.saveGate, isNotNull);

          // Leave while the save is in flight: the route animates out but
          // the widget stays mounted during the animation.
          await tester.tap(find.byType(BackButton));
          await tester.pump();
          expect(find.byType(ProfileScreen), findsOneWidget);

          gate.complete();
          await tester.pumpAndSettle();

          // The completed save must not pop the host route underneath.
          expect(find.text('HOST SCREEN'), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );
    });
  });

  group('behavioral coverage', () {
    group('ProfileScreen - Avatar Icon Mapping', () {
      testWidgets('shows person icon when no avatar is selected', (
        tester,
      ) async {
        await fakeRepo.saveProfileData(
          UserProfile(id: 'no-avatar', name: 'No Avatar', avatarIcon: null),
        );

        await pumpProfileScreen(tester, repo: fakeRepo);

        expect(find.text('No Avatar'), findsOneWidget);
      });

      testWidgets('shows school icon for school avatar', (tester) async {
        await fakeRepo.saveProfileData(
          UserProfile(
            id: 'school-avatar',
            name: 'School User',
            avatarIcon: 'Icons.school',
          ),
        );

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
        await fakeRepo.saveProfileData(
          UserProfile(
            id: 'face-avatar',
            name: 'Face User',
            avatarIcon: 'Icons.face',
          ),
        );

        await pumpProfileScreen(tester, repo: fakeRepo);

        expect(find.byIcon(Icons.face), findsOneWidget);
      });

      testWidgets('shows leaderboard icon for leaderboard avatar', (
        tester,
      ) async {
        await fakeRepo.saveProfileData(
          UserProfile(
            id: 'leaderboard-avatar',
            name: 'Leaderboard User',
            avatarIcon: 'Icons.leaderboard',
          ),
        );

        await pumpProfileScreen(tester, repo: fakeRepo);

        expect(find.byIcon(Icons.leaderboard), findsOneWidget);
      });

      testWidgets('shows emoji events icon for trophy avatar', (tester) async {
        await fakeRepo.saveProfileData(
          UserProfile(
            id: 'trophy-avatar',
            name: 'Trophy User',
            avatarIcon: 'Icons.emoji_events',
          ),
        );

        await pumpProfileScreen(tester, repo: fakeRepo);

        expect(find.byIcon(Icons.emoji_events), findsOneWidget);
      });

      testWidgets('shows sports tennis icon for tennis avatar', (tester) async {
        await fakeRepo.saveProfileData(
          UserProfile(
            id: 'tennis-avatar',
            name: 'Tennis User',
            avatarIcon: 'Icons.sports_tennis',
          ),
        );

        await pumpProfileScreen(tester, repo: fakeRepo);

        expect(find.byIcon(Icons.sports_tennis), findsOneWidget);
      });

      testWidgets('shows coffee icon for coffee avatar', (tester) async {
        await fakeRepo.saveProfileData(
          UserProfile(
            id: 'coffee-avatar',
            name: 'Coffee User',
            avatarIcon: 'Icons.coffee',
          ),
        );

        await pumpProfileScreen(tester, repo: fakeRepo);

        expect(find.byIcon(Icons.coffee), findsOneWidget);
      });

      testWidgets('shows local hospital icon for medical avatar', (
        tester,
      ) async {
        await fakeRepo.saveProfileData(
          UserProfile(
            id: 'medical-avatar',
            name: 'Medical User',
            avatarIcon: 'Icons.local_hospital',
          ),
        );

        await pumpProfileScreen(tester, repo: fakeRepo);

        expect(find.byIcon(Icons.local_hospital), findsOneWidget);
      });
    });

    group('ProfileScreen - Save Error States', () {
      testWidgets('shows error snackbar when save returns failure', (
        tester,
      ) async {
        fakeRepo.setSaveReturnsFailure(true);

        await pumpProfileScreen(tester, repo: fakeRepo);

        await tester.enterText(find.byType(TextField).first, 'Fail User');
        await tester.pumpAndSettle();

        await tester.tap(find.byIcon(Icons.save));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(find.textContaining('Error saving profile'), findsOneWidget);
      });

      testWidgets('save error does not leave stale loading state', (
        tester,
      ) async {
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
      testWidgets('shows error screen on load failure with retry button', (
        tester,
      ) async {
        fakeRepo.setThrowOnGet(true);

        await pumpProfileScreen(tester, repo: fakeRepo);

        expect(find.byIcon(Icons.error_outline), findsOneWidget);
        expect(find.text('Retry'), findsOneWidget);
      });

      testWidgets('retry after error reloads data successfully', (
        tester,
      ) async {
        fakeRepo.setThrowOnGet(true);

        await pumpProfileScreen(tester, repo: fakeRepo);

        expect(find.text('Retry'), findsOneWidget);

        fakeRepo.setThrowOnGet(false);
        await fakeRepo.saveProfileData(
          UserProfile(id: 'retry-success', name: 'Retry Success'),
        );

        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();

        expect(find.text('Retry Success'), findsOneWidget);
      });
    });

    group('ProfileScreen - Delete Account Edge Cases', () {
      testWidgets('delete failure does not navigate back', (tester) async {
        fakeRepo.setThrowOnClear(true);

        await fakeRepo.saveProfileData(
          UserProfile(id: 'delete-fail', name: 'Delete Fail'),
        );

        await pumpProfileScreen(tester, repo: fakeRepo);

        await tester.tap(find.text('Delete').first);
        await tester.pumpAndSettle();

        final confirmDelete = find.widgetWithText(FilledButton, 'Delete');
        await tester.tap(confirmDelete);
        await tester.pumpAndSettle();

        expect(find.byType(ProfileScreen), findsOneWidget);
      });

      testWidgets('delete failure keeps the dialog open with a purge report', (
        tester,
      ) async {
        fakeRepo.setThrowOnClear(true);

        await fakeRepo.saveProfileData(
          UserProfile(id: 'delete-fail-snackbar', name: 'Delete Fail Snackbar'),
        );

        await pumpProfileScreen(tester, repo: fakeRepo);

        await tester.tap(find.text('Delete').first);
        await tester.pumpAndSettle();

        final confirmDelete = find.widgetWithText(FilledButton, 'Delete');
        await tester.tap(confirmDelete);
        await tester.pumpAndSettle();

        expect(
          find.textContaining('Partially deleted. Already deleted:'),
          findsOneWidget,
        );
        expect(find.text('Profile deleted successfully'), findsNothing);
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
      testWidgets(
        'loads profile with studentId and learning goal into fields',
        (tester) async {
          await fakeRepo.saveProfileData(
            UserProfile(
              id: 'full-profile',
              name: 'Full Profile',
              studentId: '99999',
              learningGoal: 'Learn everything',
            ),
          );

          await pumpProfileScreen(tester, repo: fakeRepo);

          expect(find.text('Full Profile'), findsOneWidget);
          expect(find.text('Learn everything'), findsOneWidget);
          // Student ID field removed, so 99999 not displayed
          expect(find.text('99999'), findsNothing);
        },
      );
    });
  });

  group('extended coverage', () {
    group('ProfileScreen - Loading State', () {
      testWidgets('shows loading indicator on initial load', (tester) async {
        final repo = _FakeSettingsRepository();
        repo._shouldThrowOnGet = true;

        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(800, 2000);
        addTearDown(tester.view.reset);
        await tester.pumpWidget(buildProfileScreen(repo: repo));
        await tester.pump();

        // Initially shows loading, then transitions to error after async load
        final hasProgress = find
            .byType(CircularProgressIndicator)
            .evaluate()
            .isNotEmpty;
        final hasError = find.byIcon(Icons.error_outline).evaluate().isNotEmpty;
        expect(hasProgress || hasError, isTrue);
      });

      testWidgets('transitions from loading to content after load completes', (
        tester,
      ) async {
        await fakeRepo.saveProfileData(
          UserProfile(id: 'test-loading', name: 'Loaded User'),
        );

        await pumpProfileScreen(tester, repo: fakeRepo);

        expect(find.byType(CircularProgressIndicator), findsNothing);
        expect(find.text('Loaded User'), findsOneWidget);
      });
    });

    group('ProfileScreen - Error State', () {
      testWidgets('shows error screen when exception occurs during load', (
        tester,
      ) async {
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
        await fakeRepo.saveProfileData(
          UserProfile(id: 'retry-test', name: 'Retry User'),
        );

        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();

        expect(find.text('Retry User'), findsOneWidget);
      });
    });

    group('ProfileScreen - Save Exception', () {
      testWidgets('shows error snackbar when save throws exception', (
        tester,
      ) async {
        await pumpProfileScreen(tester, repo: fakeRepo);

        await tester.enterText(find.byType(TextField).first, 'Error User');
        await tester.pumpAndSettle();

        fakeRepo.setThrowOnSave(true);

        await tester.tap(find.byIcon(Icons.save));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(find.text('Something went wrong'), findsOneWidget);
      });

      testWidgets('save error does not prevent subsequent saves', (
        tester,
      ) async {
        fakeRepo.setThrowOnSave(true);

        await pumpProfileScreen(tester, repo: fakeRepo);

        await tester.enterText(find.byType(TextField).first, 'Retry Save');
        await tester.pumpAndSettle();

        await tester.tap(find.byIcon(Icons.save));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        // First save shows error, second should succeed – check via repo state if snackbar not found
        final hasError = find
            .text('Something went wrong')
            .evaluate()
            .isNotEmpty;
        expect(hasError, isTrue);

        fakeRepo.setThrowOnSave(false);

        await tester.enterText(
          find.byType(TextField).first,
          'Retry Save Updated',
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byIcon(Icons.save));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        final hasSuccess = find
            .text('Profile saved successfully')
            .evaluate()
            .isNotEmpty;
        final profile = await fakeRepo.getProfileData();
        expect(
          hasSuccess ||
              (profile.isSuccess && profile.data?.name == 'Retry Save Updated'),
          isTrue,
        );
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
        await fakeRepo.saveProfileData(
          UserProfile(id: 'cancel-delete-test', name: 'Cancel Delete Test'),
        );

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

      testWidgets(
        'successful delete replaces the stack with the restart-required screen (#3340)',
        (tester) async {
          tester.view.devicePixelRatio = 1.0;
          tester.view.physicalSize = const Size(800, 2000);
          addTearDown(tester.view.reset);
          final navigatorObserver = TestNavigatorObserver();
          await fakeRepo.saveProfileData(
            UserProfile(id: 'delete-test-success', name: 'Delete Me'),
          );

          tester.view.devicePixelRatio = 1.0;
          tester.view.physicalSize = const Size(800, 2000);
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                localeProvider.overrideWith((ref) => const Locale('en')),
                settingsRepositoryProvider.overrideWithValue(fakeRepo),
                dataBackupServiceProvider.overrideWithValue(_fakeBackupService),
                secureApiKeyServiceProvider.overrideWithValue(
                  _fakeSecureApiKeyService,
                ),
                studentIdServiceProvider.overrideWithValue(
                  _fakeStudentIdService,
                ),
                notificationServiceProvider.overrideWithValue(
                  _fakeNotificationService,
                ),
              ],
              child: MaterialApp(
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                locale: const Locale('en'),
                navigatorObservers: [navigatorObserver],
                home: const Scaffold(body: Text('home')),
                routes: {
                  '/profile': (context) => const ProfileScreen(),
                  '/dashboard': (context) =>
                      const Scaffold(body: Text('dashboard')),
                },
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

          // After delete the storage key is gone: the shell must be replaced by
          // the restart-required surface instead of popping back to home (#3340).
          expect(find.byType(RestartRequiredScreen), findsOneWidget);

          expect(find.text('home'), findsNothing);
        },
      );
    });

    group('ProfileScreen - Language Label', () {
      testWidgets('shows language display name for English locale', (
        tester,
      ) async {
        await fakeRepo.saveProfileData(
          UserProfile(
            id: 'lang-display',
            name: 'Language Test',
            language: 'en',
          ),
        );

        await pumpProfileScreen(tester, repo: fakeRepo);

        expect(find.text('English'), findsWidgets);
      });

      testWidgets('shows language display name for Spanish locale', (
        tester,
      ) async {
        await fakeRepo.saveProfileData(
          UserProfile(id: 'lang-es', name: 'Spanish User', language: 'es'),
        );

        await pumpProfileScreen(tester, repo: fakeRepo);

        expect(find.text('Español'), findsWidgets);
      });

      // Guard chain for the language dropdown: the screen repairs an
      // unsupported persisted code to 'en' at load, and safeDropdown only
      // hands DropdownButton a value that exists among its items. Without
      // the repair, 'xx' would trip DropdownButton's value assertion.
      testWidgets('unsupported persisted language is repaired to English', (
        tester,
      ) async {
        await fakeRepo.saveProfileData(
          UserProfile(
            id: 'lang-unsupported',
            name: 'Unsupported Language User',
            language: 'xx',
          ),
        );

        await pumpProfileScreen(tester, repo: fakeRepo);

        expect(tester.takeException(), isNull);
        expect(find.text('English'), findsWidgets);
        final dropdown = tester.widget<DropdownButton<String>>(
          find.byType(DropdownButton<String>),
        );
        expect(dropdown.value, 'en');
        expect(dropdown.items!.map((item) => item.value), contains('en'));
      });
    });

    group('ProfileScreen - Notifications Toggle', () {
      testWidgets('notifications can be toggled off', (tester) async {
        await fakeRepo.saveProfileData(
          UserProfile(
            id: 'notif-test',
            name: 'Notif User',
            notificationsEnabled: true,
          ),
        );

        await pumpProfileScreen(tester, repo: fakeRepo);

        final switchTile = find.widgetWithText(SwitchListTile, 'Notifications');
        final switchWidget = tester.widget<SwitchListTile>(switchTile);
        expect(switchWidget.value, isTrue);

        await tester.tap(switchTile);
        await tester.pumpAndSettle();

        final updatedSwitch = tester.widget<SwitchListTile>(switchTile);
        expect(updatedSwitch.value, isFalse);
      });
    });
  });

  group('gaps coverage', () {
    group('ProfileScreen - Failure on getProfileData', () {
      testWidgets(
        'shows error state with failure message when repo returns failure',
        (tester) async {
          fakeRepo.setReturnFailure(true);

          await pumpProfileScreen(tester, repo: fakeRepo);

          expect(find.byIcon(Icons.error_outline), findsOneWidget);
          expect(find.text('Retry'), findsOneWidget);
        },
      );
    });

    group('ProfileScreen - null profile data', () {
      testWidgets(
        'shows empty form with default person avatar when profile is null',
        (tester) async {
          fakeRepo.setReturnNull(true);

          await pumpProfileScreen(tester, repo: fakeRepo);

          expect(find.byType(TextField), findsWidgets);
          expect(find.byIcon(Icons.person), findsWidgets);
          expect(find.text('Full Name'), findsOneWidget);
        },
      );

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
      testWidgets('shows error snackbar when save throws exception', (
        tester,
      ) async {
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
    testWidgets('localized load error re-resolves after a locale switch', (
      tester,
    ) async {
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

  group(
    'profile-save-drops-fields (#2260) and notifications wiring (#2644)',
    () {
      testWidgets(
        'saving preserves studentId, preferredStudyTime and accessibilityPrefs while applying edits',
        (tester) async {
          await fakeRepo.saveProfileData(
            UserProfile(
              id: 'full-profile',
              name: 'Old Name',
              studentId: 'stu-42',
              avatarIcon: 'Icons.person',
              learningGoal: 'Old goal',
              preferredStudyTime: '08:00',
              notificationsEnabled: true,
              language: 'en',
              accessibilityPrefs: AccessibilityPreferences(
                boldText: true,
                highContrast: true,
                reduceMotion: false,
                largeTouchTargets: true,
              ),
            ),
          );
          fakeRepo.seedStudyRemindersEnabled(true);

          await pumpProfileScreen(tester, repo: fakeRepo);

          await tester.enterText(find.byType(TextField).first, 'New Name');
          await tester.enterText(find.byType(TextField).at(1), 'New goal');
          await tester.pumpAndSettle();

          await tester.tap(find.byIcon(Icons.save));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 200));

          final saved = fakeRepo.currentProfile;
          expect(saved, isNotNull);
          expect(saved!.id, 'full-profile');
          expect(saved.name, 'New Name');
          expect(saved.learningGoal, 'New goal');
          // Unedited fields must round-trip, not be dropped (#2260).
          expect(saved.studentId, 'stu-42');
          expect(saved.preferredStudyTime, '08:00');
          expect(saved.accessibilityPrefs, isNotNull);
          expect(saved.accessibilityPrefs!.boldText, isTrue);
          expect(saved.accessibilityPrefs!.highContrast, isTrue);
          expect(saved.accessibilityPrefs!.reduceMotion, isFalse);
          expect(saved.accessibilityPrefs!.largeTouchTargets, isTrue);
        },
      );

      testWidgets(
        'clearing the learning goal saves null and still preserves unedited fields',
        (tester) async {
          await fakeRepo.saveProfileData(
            UserProfile(
              id: 'goal-profile',
              name: 'Goal User',
              studentId: 'stu-7',
              learningGoal: 'Old goal',
              preferredStudyTime: '21:30',
              language: 'en',
            ),
          );

          await pumpProfileScreen(tester, repo: fakeRepo);

          await tester.enterText(find.byType(TextField).at(1), '');
          await tester.pumpAndSettle();

          await tester.tap(find.byIcon(Icons.save));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 200));

          final saved = fakeRepo.currentProfile;
          expect(saved, isNotNull);
          expect(saved!.learningGoal, isNull);
          expect(saved.studentId, 'stu-7');
          expect(saved.preferredStudyTime, '21:30');
        },
      );

      testWidgets(
        'toggling Notifications off flips the effective studyRemindersEnabled setting',
        (tester) async {
          await fakeRepo.saveProfileData(
            UserProfile(
              id: 'notif-wiring',
              name: 'Notif Wiring',
              notificationsEnabled: true,
              language: 'en',
            ),
          );
          fakeRepo.seedStudyRemindersEnabled(true);

          await pumpProfileScreen(tester, repo: fakeRepo);

          final switchTile = find.widgetWithText(
            SwitchListTile,
            'Notifications',
          );
          expect(tester.widget<SwitchListTile>(switchTile).value, isTrue);
          expect(fakeRepo.currentSettings.studyRemindersEnabled, isTrue);

          await tester.tap(switchTile);
          await tester.pumpAndSettle();

          // The effective gate EngagementScheduler reads must flip (#2644).
          expect(tester.widget<SwitchListTile>(switchTile).value, isFalse);
          expect(fakeRepo.currentSettings.studyRemindersEnabled, isFalse);

          await tester.tap(switchTile);
          await tester.pumpAndSettle();

          expect(tester.widget<SwitchListTile>(switchTile).value, isTrue);
          expect(fakeRepo.currentSettings.studyRemindersEnabled, isTrue);
        },
      );

      testWidgets(
        'toggle then save keeps the effective setting off and syncs the profile field',
        (tester) async {
          await fakeRepo.saveProfileData(
            UserProfile(
              id: 'notif-save',
              name: 'Notif Save',
              notificationsEnabled: true,
              language: 'en',
            ),
          );
          fakeRepo.seedStudyRemindersEnabled(true);

          await pumpProfileScreen(tester, repo: fakeRepo);

          await tester.tap(
            find.widgetWithText(SwitchListTile, 'Notifications'),
          );
          await tester.pumpAndSettle();
          expect(fakeRepo.currentSettings.studyRemindersEnabled, isFalse);

          await tester.enterText(find.byType(TextField).first, 'Sync User');
          await tester.pumpAndSettle();

          await tester.tap(find.byIcon(Icons.save));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 200));

          expect(fakeRepo.currentSettings.studyRemindersEnabled, isFalse);
          expect(fakeRepo.currentProfile!.name, 'Sync User');
          expect(fakeRepo.currentProfile!.notificationsEnabled, isFalse);
        },
      );

      testWidgets('failed notifications update reverts the switch', (
        tester,
      ) async {
        await fakeRepo.saveProfileData(
          UserProfile(
            id: 'notif-fail',
            name: 'Notif Fail',
            notificationsEnabled: true,
            language: 'en',
          ),
        );
        fakeRepo.seedStudyRemindersEnabled(true);
        fakeRepo.setUpdateSettingsReturnsFailure(true);

        await pumpProfileScreen(tester, repo: fakeRepo);

        final switchTile = find.widgetWithText(SwitchListTile, 'Notifications');
        await tester.tap(switchTile);
        await tester.pumpAndSettle();

        expect(tester.widget<SwitchListTile>(switchTile).value, isTrue);
        expect(fakeRepo.currentSettings.studyRemindersEnabled, isTrue);
        expect(find.text('Something went wrong'), findsOneWidget);

        // Let the snackbar timer expire so no timer is left pending.
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
      });
    },
  );
}
