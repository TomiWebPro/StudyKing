import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/result_ui_state.dart';

void main() {
  group('ResultUiState.from', () {
    test('null result is loading', () {
      expect(ResultUiState.from<int>(null), isA<ResultLoading<int>>());
    });

    test('failure stays a failure even when the payload is null', () {
      final state = ResultUiState.from<int>(Result.failure('box closed'));

      expect(state, isA<ResultFailure<int>>());
      expect((state as ResultFailure<int>).error, 'box closed');
    });

    test('success with data is data', () {
      final state = ResultUiState.from<int>(Result.success(7));

      expect(state, isA<ResultData<int>>());
      expect((state as ResultData<int>).data, 7);
    });

    test('success with null payload is empty', () {
      expect(ResultUiState.from<int?>(Result.success(null)),
          isA<ResultEmpty<int?>>());
    });

    test('isEmpty predicate turns an empty list into empty, not data', () {
      final empty = ResultUiState.from<List<int>>(
        Result.success(const []),
        isEmpty: (data) => data.isEmpty,
      );
      final full = ResultUiState.from<List<int>>(
        Result.success(const [1]),
        isEmpty: (data) => data.isEmpty,
      );

      expect(empty, isA<ResultEmpty<List<int>>>());
      expect(full, isA<ResultData<List<int>>>());
    });

    test('failure is never treated as empty, even with an isEmpty predicate',
        () {
      final state = ResultUiState.from<List<int>>(
        Result.failure('read failed'),
        isEmpty: (data) => data.isEmpty,
      );

      expect(state, isA<ResultFailure<List<int>>>());
    });
  });
}
