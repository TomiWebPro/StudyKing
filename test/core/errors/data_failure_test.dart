import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/errors/data_failure.dart';

void main() {
  group('DataFailure', () {
    test('carries a code, params and technical detail', () {
      const failure = DataFailure(
        DataFailureCode.storagePut,
        params: {'box': 'badges'},
        technicalDetail: 'HiveError: disk full',
      );

      expect(failure.code, DataFailureCode.storagePut);
      expect(failure.params['box'], 'badges');
      expect(failure.debugDescription, 'storagePut: HiveError: disk full');
    });

    test('debugDescription is just the code without technical detail', () {
      const failure = DataFailure(DataFailureCode.llmUnavailable);
      expect(failure.debugDescription, 'llmUnavailable');
    });

    test('equality ignores technical detail but compares code and params', () {
      const a = DataFailure(
        DataFailureCode.storageGet,
        params: {'box': 'topics'},
        technicalDetail: 'first',
      );
      const b = DataFailure(
        DataFailureCode.storageGet,
        params: {'box': 'topics'},
        technicalDetail: 'second',
      );
      const c = DataFailure(
        DataFailureCode.storageGet,
        params: {'box': 'badges'},
      );

      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
      expect(a, isNot(equals(c)));
    });

    test('toString never leaks into user text by accident', () {
      const failure = DataFailure(DataFailureCode.unknown);
      expect(failure.toString(), 'DataFailure(unknown)');
    });
  });
}
