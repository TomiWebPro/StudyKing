import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/mentor/data/models/mentor_recommendation.dart';

void main() {
  group('MentorRecommendation', () {
    group('fromMap', () {
      test('parses a complete recommendation map', () {
        final result = MentorRecommendation.fromMap({
          'type': 'review',
          'priority': 'high',
          'message': 'Review the basics',
          'action': 'Review',
        });

        expect(result.isSuccess, isTrue);
        final recommendation = result.data!;
        expect(recommendation.type, 'review');
        expect(recommendation.message, 'Review the basics');
        expect(recommendation.priority, 'high');
        expect(recommendation.action, 'Review');
      });

      test('defaults priority and action when absent', () {
        final result = MentorRecommendation.fromMap({
          'type': 'onboarding',
          'message': 'Start practising',
        });

        expect(result.isSuccess, isTrue);
        expect(result.data!.priority, 'medium');
        expect(result.data!.action, isEmpty);
      });

      test('defaults priority and action when non-string', () {
        final result = MentorRecommendation.fromMap({
          'type': 'engagement',
          'message': 'Set a daily goal',
          'priority': 3,
          'action': null,
        });

        expect(result.isSuccess, isTrue);
        expect(result.data!.priority, 'medium');
        expect(result.data!.action, isEmpty);
      });

      test('returns failure when message is missing', () {
        final result = MentorRecommendation.fromMap({'type': 'review'});

        expect(result.isFailure, isTrue);
        expect(result.data, isNull);
        expect(result.error, contains('message'));
      });

      test('returns failure when type is missing', () {
        final result =
            MentorRecommendation.fromMap({'message': 'Review the basics'});

        expect(result.isFailure, isTrue);
        expect(result.data, isNull);
        expect(result.error, contains('type'));
      });

      test('returns failure when message is not a String', () {
        final result = MentorRecommendation.fromMap({
          'type': 'review',
          'message': 42,
        });

        expect(result.isFailure, isTrue);
        expect(result.error, contains('message'));
      });

      test('returns failure when type is not a String', () {
        final result = MentorRecommendation.fromMap({
          'type': ['review'],
          'message': 'Review the basics',
        });

        expect(result.isFailure, isTrue);
        expect(result.error, contains('type'));
      });

      test('returns failure when message is whitespace-only', () {
        final result = MentorRecommendation.fromMap({
          'type': 'review',
          'message': '   ',
        });

        expect(result.isFailure, isTrue);
        expect(result.error, contains('message'));
      });

      test('returns failure when type is empty', () {
        final result = MentorRecommendation.fromMap({
          'type': '',
          'message': 'Review the basics',
        });

        expect(result.isFailure, isTrue);
        expect(result.error, contains('type'));
      });

      test('never throws on a malformed map', () {
        expect(
          () => MentorRecommendation.fromMap(<String, dynamic>{}),
          returnsNormally,
        );
      });
    });
  });
}
