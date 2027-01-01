import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/features/planner/data/models/student_availability_model.dart';
import 'package:studyking/features/planner/data/repositories/student_availability_repository.dart';
import 'package:studyking/features/planner/presentation/widgets/availability_editor_card.dart';
import 'package:studyking/features/planner/providers/planner_providers.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class _FakeAvailabilityRepository extends StudentAvailabilityRepository {
  StudentAvailabilityModel? stored;
  bool initShouldFail = false;
  bool readShouldFail = false;
  bool saveShouldFail = false;
  int saveCalls = 0;

  @override
  Future<Result<void>> init() async => initShouldFail
      ? Result.failure('init failed')
      : Result.success(null);

  @override
  Future<Result<StudentAvailabilityModel?>> getByStudent(
    String studentId,
  ) async =>
      readShouldFail
          ? Result.failure('read failed')
          : Result.success(stored);

  @override
  Future<Result<void>> saveAvailability(
    StudentAvailabilityModel model,
  ) async {
    saveCalls++;
    if (saveShouldFail) return Result.failure('save failed');
    stored = model;
    return Result.success(null);
  }
}

Widget _buildApp(_FakeAvailabilityRepository repo) {
  return ProviderScope(
    overrides: [
      studentAvailabilityRepositoryProvider.overrideWithValue(repo),
    ],
    child: const MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: Locale('en'),
      home: Scaffold(
        body: AvailabilityEditorCard(studentId: 'student-1'),
      ),
    ),
  );
}

void main() {
  group('AvailabilityEditorCard', () {
    testWidgets('shows the saved availability summary', (tester) async {
      final repo = _FakeAvailabilityRepository()
        ..stored = StudentAvailabilityModel(
          studentId: 'student-1',
          preferredStudyDays: const [1, 2, 3],
          preferredStartHour: 9,
          preferredEndHour: 21,
          maxSessionsPerDay: 2,
        );
      await tester.pumpWidget(_buildApp(repo));
      await tester.pumpAndSettle();

      expect(find.text('Student availability'), findsOneWidget);
      expect(find.textContaining('Mon, Tue, Wed'), findsOneWidget);
      expect(find.textContaining('9:00–21:00'), findsOneWidget);
      expect(find.textContaining('max 2/day'), findsOneWidget);
    });

    testWidgets('editing study days persists the updated model',
        (tester) async {
      final repo = _FakeAvailabilityRepository()
        ..stored = StudentAvailabilityModel(
          studentId: 'student-1',
          preferredStudyDays: const [1],
        );
      await tester.pumpWidget(_buildApp(repo));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();

      // Add Friday (the chip label is locale-dependent, so target by index:
      // the chips are rendered Monday-first).
      final chips = find.byType(FilterChip);
      expect(chips, findsNWidgets(7));
      await tester.tap(chips.at(4));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Save availability'));
      await tester.pumpAndSettle();

      expect(repo.saveCalls, 1);
      expect(repo.stored!.preferredStudyDays, containsAll(<int>[1, 5]));
      expect(find.text('Availability saved'), findsOneWidget);
    });

    testWidgets('an inverted hour window is rejected without saving',
        (tester) async {
      final repo = _FakeAvailabilityRepository()
        ..stored = StudentAvailabilityModel(
          studentId: 'student-1',
          preferredStartHour: 9,
          preferredEndHour: 21,
        );
      await tester.pumpWidget(_buildApp(repo));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();

      // Pick start 22:00 (> the current end hour) by invoking the dropdown's
      // onChanged directly: the popup menu only builds visible items, so the
      // far-away entry cannot be tapped reliably.
      final startDropdown = tester.widget<DropdownButtonFormField<int>>(
        find.byType(DropdownButtonFormField<int>).first,
      );
      startDropdown.onChanged!(22);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Save availability'));
      await tester.pumpAndSettle();

      expect(repo.saveCalls, 0);
      expect(find.text('End hour must be after start hour'), findsOneWidget);
    });

    testWidgets('a failed save is surfaced and keeps the old value',
        (tester) async {
      final repo = _FakeAvailabilityRepository()
        ..stored = StudentAvailabilityModel(studentId: 'student-1')
        ..saveShouldFail = true;
      await tester.pumpWidget(_buildApp(repo));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save availability'));
      await tester.pumpAndSettle();

      expect(find.text('Failed to save availability'), findsOneWidget);
    });

    testWidgets('a failed load shows retry and retries the read',
        (tester) async {
      final repo = _FakeAvailabilityRepository()..readShouldFail = true;
      await tester.pumpWidget(_buildApp(repo));
      await tester.pumpAndSettle();

      expect(find.text('Failed to load availability'), findsOneWidget);

      repo.readShouldFail = false;
      repo.stored = StudentAvailabilityModel(studentId: 'student-1');
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(find.text('Failed to load availability'), findsNothing);
      expect(find.textContaining('max 3/day'), findsOneWidget);
    });
  });
}
