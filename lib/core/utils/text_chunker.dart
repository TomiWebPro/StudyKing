/// Splits long document text into LLM-sized windows.
///
/// Content generators used to hard-truncate their input at a fixed character
/// count, silently dropping the tail of long sources. Chunking the input lets
/// each window be processed on its own and the results merged, so the whole
/// document is covered instead of only its first pages.
///
/// Every returned window is at most [maxChars] characters long and prefers to
/// break at the last newline (or space) inside the window, so words and
/// sections are not cut mid-token. Whitespace-only windows are dropped. A
/// non-positive [maxChars] disables splitting and returns [text] whole.
List<String> chunkText(String text, {required int maxChars}) {
  if (text.isEmpty) return const [];
  if (maxChars <= 0 || text.length <= maxChars) return [text];

  final chunks = <String>[];
  var start = 0;
  while (start < text.length) {
    var end = start + maxChars;
    if (end >= text.length) {
      final chunk = text.substring(start);
      if (chunk.trim().isNotEmpty) chunks.add(chunk);
      break;
    }
    final window = text.substring(start, end);
    var breakAt = window.lastIndexOf('\n');
    if (breakAt <= 0) breakAt = window.lastIndexOf(' ');
    if (breakAt > 0) {
      end = start + breakAt + 1;
    }
    final chunk = text.substring(start, end);
    if (chunk.trim().isNotEmpty) chunks.add(chunk);
    start = end;
  }
  return chunks;
}
