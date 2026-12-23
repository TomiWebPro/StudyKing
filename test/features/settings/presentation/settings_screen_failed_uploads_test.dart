import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/source_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/features/ingestion/data/repositories/source_repository.dart';
import 'settings_screen_test_helpers.dart';

class FakeSourceRepository extends SourceRepository {
  Result<List<Source>> failedResult = Result.success(const []);
  int getFailedCalls = 0;

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<Source>>> getFailed() async {
    getFailedCalls++;
    return failedResult;
  }
}

Source _failedSource(String id) => Source(
      id: id,
      title: 'Failed source $id',
      type: SourceType.pdf,
      processingStatus: 'failed',
    );

void main() {
  group('SettingsScreen - Failed Uploads tile', () {
    testWidgets(
      'a failed read renders an error with retry instead of "No failed uploads"',
      (tester) async {
        final repo = FakeSourceRepository()
          ..failedResult = Result.failure('box not open');

        await pumpWithSettings(tester, sourceRepository: repo);
        await scrollToWidget(tester, find.text('Failed Uploads'));
        await tester.pumpAndSettle();

        expect(find.text('No failed uploads'), findsNothing);
        expect(find.text("Couldn't check failed uploads"), findsOneWidget);
        expect(find.text('Retry'), findsOneWidget);
      },
    );

    testWidgets(
      'retry reloads the count once the repository recovers',
      (tester) async {
        final repo = FakeSourceRepository()
          ..failedResult = Result.failure('box not open');

        await pumpWithSettings(tester, sourceRepository: repo);
        await scrollToWidget(tester, find.text('Failed Uploads'));
        await tester.pumpAndSettle();
        expect(find.text('Retry'), findsOneWidget);

        repo.failedResult = Result.success([_failedSource('a'), _failedSource('b')]);
        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();

        expect(find.text('2 sources failed to process'), findsOneWidget);
        expect(find.text('Retry'), findsNothing);
        expect(repo.getFailedCalls, 2);
      },
    );

    testWidgets(
      'a successful empty read keeps the empty state',
      (tester) async {
        final repo = FakeSourceRepository();

        await pumpWithSettings(tester, sourceRepository: repo);
        await scrollToWidget(tester, find.text('Failed Uploads'));
        await tester.pumpAndSettle();

        expect(find.text('No failed uploads'), findsOneWidget);
        expect(find.text('Retry'), findsNothing);
      },
    );
  });
}
