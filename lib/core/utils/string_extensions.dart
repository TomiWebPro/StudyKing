extension StringExtension on String {
  String get normalized => trim().toLowerCase();

  /// Search only. Fold common Latin accents, including decomposed input,
  /// without changing identifiers, stored text or answer comparisons.
  String get searchFold => normalized.replaceAllMapped(_accent, (match) {
    final letter = match[0]![0];
    return _baseLetters[letter] ?? letter;
  });

  static final _baseLetters = <String, String>{
    for (final group in const [
      'aàáâãäåāăą', 'cçćč', 'dď', 'eèéêëēėęě', 'gğ', 'iìíîïīį',
      'lĺľ', 'nñńň', 'oòóôõöøōő', 'rŕř', 'sśşš', 'tťţ', 'uùúûüūůű',
      'yýÿ', 'zźżž',
    ])
      for (final letter in group.substring(1).split('')) letter: group[0],
  };
  static final _accent = RegExp(
    '[${_baseLetters.keys.join()}][\u0300-\u036f]*|[a-z][\u0300-\u036f]+',
  );
}
