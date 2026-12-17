import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/services/notification_service.dart';

/// Unit tests for the OS notification-permission contract of
/// [NotificationService.init] (#1444).
///
/// Runs as the Darwin platform because that is the implementation whose
/// `initialize` returns the authorization grant as a nullable bool: an
/// explicit `false` is a denial, while `null` (platforms that return
/// nothing) and `true` are grants. Android's implementation declares a
/// non-null result, so the nullable cases cannot flow through it.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('dexterous.com/flutter/local_notifications');
  final List<MethodCall> calls = [];

  setUp(() {
    calls.clear();
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
  });

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  void mockInitialize(bool? Function() grant) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall methodCall) async {
          calls.add(methodCall);
          if (methodCall.method == 'initialize') return grant();
          return null;
        });
  }

  test(
    'an explicit false from the OS is a denial, and a later init retries',
    () async {
      var grant = false;
      mockInitialize(() => grant);
      final service = NotificationService();

      final denied = await service.init();

      expect(denied.isFailure, isTrue);
      expect(denied.error, contains('notification permission denied'));

      // The denial must not be cached as initialization: once the student
      // re-enables notifications, the next init succeeds.
      grant = true;
      final retried = await service.init();

      expect(retried.isSuccess, isTrue);
      expect(calls.where((c) => c.method == 'initialize'), hasLength(2));
    },
  );

  test('a null initialize result still counts as success', () async {
    mockInitialize(() => null);
    final service = NotificationService();

    final result = await service.init();

    expect(result.isSuccess, isTrue);
  });

  test('a true initialize result counts as success', () async {
    mockInitialize(() => true);
    final service = NotificationService();

    final result = await service.init();

    expect(result.isSuccess, isTrue);
  });
}
