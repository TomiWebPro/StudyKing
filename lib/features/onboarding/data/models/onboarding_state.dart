class OnboardingState {
  final bool completed;
  final bool dontShowAgain;

  const OnboardingState({
    this.completed = false,
    this.dontShowAgain = false,
  });

  OnboardingState copyWith({
    bool? completed,
    bool? dontShowAgain,
  }) {
    return OnboardingState(
      completed: completed ?? this.completed,
      dontShowAgain: dontShowAgain ?? this.dontShowAgain,
    );
  }

  bool get isNeeded => !completed && !dontShowAgain;

  /// A dismissed-forever onboarding is not a first launch either, so this
  /// must agree with [isNeeded] (#1377).
  bool get isFirstLaunch => !completed && !dontShowAgain;

  Map<String, dynamic> toJson() => {
    'completed': completed,
    'dontShowAgain': dontShowAgain,
  };

  factory OnboardingState.fromJson(Map<String, dynamic> json) => OnboardingState(
    completed: json['completed'] as bool? ?? false,
    dontShowAgain: json['dontShowAgain'] as bool? ?? false,
  );
}
