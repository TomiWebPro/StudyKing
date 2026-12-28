import 'package:characters/characters.dart';

extension StringExtension on String {
  String get normalized => trim().toLowerCase();

  /// Truncates to at most [maxLength] grapheme clusters, appending [suffix]
  /// only when something was cut.
  ///
  /// Unlike [String.substring] this never splits a UTF-16 surrogate pair, an
  /// emoji ZWJ sequence, a flag or a letter plus its combining marks, so the
  /// shortened text cannot turn into mojibake (#318).
  String truncateGraphemes(int maxLength, {String suffix = '...'}) {
    final clusters = characters;
    if (clusters.length <= maxLength) return this;
    return '${clusters.take(maxLength)}$suffix';
  }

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
