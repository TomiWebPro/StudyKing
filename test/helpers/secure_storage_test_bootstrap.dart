import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Installs the in-memory secure-storage mock for the global test bootstrap.
///
/// Lives under test/ so the @visibleForTesting member is used from test code;
/// called from `testExecutable` in flutter_test_config.dart.
void setUpSecureStorageMock() {
  FlutterSecureStorage.setMockInitialValues({});
}
