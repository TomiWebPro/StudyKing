import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/teaching/services/voice_input_service.dart';

void main() {
  group('VoiceInputService', () {
    late VoiceInputService service;

    setUp(() {
      service = VoiceInputService();
    });

    test('can be constructed', () {
      expect(service, isA<VoiceInputService>());
    });

    test('prepareTranscript trims surrounding whitespace', () {
      final result = service.prepareTranscript('  hello tutor  ');
      expect(result.isSuccess, isTrue);
      expect(result.data, 'hello tutor');
    });

    test('prepareTranscript rejects blank input without emitting a message', () {
      for (final blank in ['', '   ', '\n\t ']) {
        final result = service.prepareTranscript(blank);
        expect(result.isFailure, isTrue,
            reason: 'blank input should not become a student message');
        expect(result.error, 'empty');
      }
    });

    test('prepareTranscript truncates overlong transcripts to bound LLM input', () {
      final long = 'a' * (VoiceInputService.maxTranscriptLength + 50);
      final result = service.prepareTranscript(long);
      expect(result.isSuccess, isTrue);
      expect(result.data!.length,
          lessThanOrEqualTo(VoiceInputService.maxTranscriptLength));
      expect(result.data, long.substring(0, VoiceInputService.maxTranscriptLength));
    });

    test('prepareTranscript keeps transcripts at the limit untouched', () {
      final atLimit = 'b' * VoiceInputService.maxTranscriptLength;
      final result = service.prepareTranscript(atLimit);
      expect(result.isSuccess, isTrue);
      expect(result.data, atLimit);
    });

    test('canStartListening allows a ready device', () {
      final result = service.canStartListening(
        isAvailable: true,
        isListening: false,
        isBusy: false,
      );
      expect(result.isSuccess, isTrue);
    });

    test('canStartListening blocks while a tutor turn is streaming', () {
      final result = service.canStartListening(
        isAvailable: true,
        isListening: false,
        isBusy: true,
      );
      expect(result.isFailure, isTrue);
      expect(result.error, 'busy');
    });

    test('canStartListening reports already-listening instead of double start', () {
      final result = service.canStartListening(
        isAvailable: true,
        isListening: true,
        isBusy: false,
      );
      expect(result.isFailure, isTrue);
      expect(result.error, 'already_listening');
    });

    test('canStartListening reports unavailable devices for user messaging', () {
      final result = service.canStartListening(
        isAvailable: false,
        isListening: false,
        isBusy: false,
      );
      expect(result.isFailure, isTrue);
      expect(result.error, 'unavailable');
    });
  });
}
