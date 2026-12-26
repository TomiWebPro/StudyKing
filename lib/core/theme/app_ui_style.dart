/// Interface styles a student can pick while experimental mode is on.
///
/// [storageKey] is what the settings record persists, so it must never be
/// renamed; an unknown value (a newer build, a damaged backup) falls back to
/// [standard] instead of failing startup.
enum AppUiStyle {
  /// The regular StudyKing interface.
  standard('standard'),

  /// Rain, paper, hairlines and Didone type: the 1999 archive interface.
  archive1999('1999'),

  /// Cut corners, one cyan and one yellow: the same room in the city of 2077.
  city2077('2077');

  const AppUiStyle(this.storageKey);

  final String storageKey;

  static AppUiStyle fromStorage(Object? value) => values.firstWhere(
    (style) => style.storageKey == value,
    orElse: () => standard,
  );
}
