import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/services/llm/llm_model_service.dart';
import 'package:studyking/features/settings/presentation/api_config_screen.dart';

void main() {
  group('classifyModelLoadError (#1491)', () {
    test('maps the custom-provider base URL failure', () {
      expect(
        classifyModelLoadError(ModelListingService.baseUrlRequiredError),
        ModelLoadErrorKind.baseUrlRequired,
      );
    });

    test('maps the insecure endpoint failure', () {
      expect(
        classifyModelLoadError(ModelListingService.insecureEndpointError),
        ModelLoadErrorKind.insecureEndpoint,
      );
    });

    test('maps unknown and missing errors to unknown', () {
      expect(
        classifyModelLoadError('SocketException: connection refused'),
        ModelLoadErrorKind.unknown,
      );
      expect(classifyModelLoadError(null), ModelLoadErrorKind.unknown);
      expect(classifyModelLoadError(''), ModelLoadErrorKind.unknown);
    });
  });
}
