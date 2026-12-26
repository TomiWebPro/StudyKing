import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/features/onboarding/services/onboarding_service.dart';

final onboardingServiceProvider = Provider<OnboardingService>((ref) {
  return OnboardingService();
});

final onboardingNeededProvider = FutureProvider<bool>((ref) async {
  final result = await ref.read(onboardingServiceProvider).isOnboardingNeeded();
  // On a read failure (data == null) do not treat the user as new:
  // skip the dialog for this launch and retry on the next one.
  return result.data ?? false;
});

final isFirstLaunchProvider = FutureProvider<bool>((ref) async {
  final result = await ref.read(onboardingServiceProvider).isFirstLaunch();
  return result.data ?? false;
});
