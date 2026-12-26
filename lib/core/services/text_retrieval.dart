import 'package:studyking/core/utils/string_extensions.dart';

/// Single lexical matching contract for search across the app.
///
/// Features used to hand-roll `text.toLowerCase().contains(...)` at every
/// call site (the architect review on #142 counted 10 sites across 6 files),
/// so case folding and empty-query behaviour could drift per screen.
/// Source-chunk retrieval layers semantic ranking on top of this predicate in
/// `SourceChunkIndex`; question search and the in-screen filters use the same
/// lexical definition here.
class TextRetrieval {
  const TextRetrieval._();

  /// Normalizes a user query once per search.
  ///
  /// Uses [StringExtension.searchFold] (normalised + Latin accent folding) so
  /// search stays accent-insensitive, matching the behaviour #3374 introduced
  /// for source and question search.
  static String normalizeQuery(String query) => query.searchFold;

  /// Whether [text] contains [normalizedQuery] after normalization.
  ///
  /// An empty query never matches: callers that mean "no filter" check for an
  /// empty query instead of relying on `String.contains('')`.
  static bool matches(String text, String normalizedQuery) =>
      normalizedQuery.isNotEmpty && text.searchFold.contains(normalizedQuery);

  /// Whether any field in [texts] matches the query (one record, many fields).
  static bool matchesAny(Iterable<String> texts, String normalizedQuery) =>
      texts.any((text) => matches(text, normalizedQuery));
}
