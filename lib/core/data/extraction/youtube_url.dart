/// Recognition and video-id extraction for YouTube URLs.
///
/// A single shared helper so the transcription extractor, the transcription
/// pipeline and the upload screen agree on what counts as a YouTube link
/// (#1641). Covers `youtube.com/watch?v=`, `/shorts/`, `/embed/`, `/live/`,
/// `/v/`, `youtu.be/<id>`, `youtube-nocookie.com/embed/` and
/// `music.youtube.com`.

library;

/// Hosts (and their subdomains) that serve YouTube video pages.
const List<String> youtubeHosts = [
  'youtube.com',
  'youtu.be',
  'youtube-nocookie.com',
];

/// True when [host] is one of [youtubeHosts] or a subdomain of one.
bool isYoutubeHost(String host) {
  final normalizedHost = host.toLowerCase();
  if (normalizedHost.isEmpty) return false;
  return youtubeHosts.any(
    (youtubeHost) =>
        normalizedHost == youtubeHost ||
        normalizedHost.endsWith('.$youtubeHost'),
  );
}

/// True when [url] points at a YouTube video page.
///
/// A missing scheme is tolerated (`youtube.com/watch?v=x`) because students
/// paste links without one; the host is what decides.
bool isYoutubeUrl(String url) {
  final uri = _asHttpUri(url);
  return uri != null && isYoutubeHost(uri.host);
}

/// Extracts the video id from a YouTube URL, or null when [url] is not a
/// recognised YouTube video link.
String? extractYoutubeVideoId(String url) {
  final uri = _asHttpUri(url);
  if (uri == null || !isYoutubeHost(uri.host)) return null;

  final segments =
      uri.pathSegments.where((segment) => segment.isNotEmpty).toList();

  // youtu.be/<id>
  if (_isHost(uri.host, 'youtu.be')) {
    return segments.isNotEmpty ? segments.first : null;
  }

  // youtube.com/watch?v=<id>
  final queryId = uri.queryParameters['v'];
  if (queryId != null && queryId.isNotEmpty) return queryId;

  // youtube.com/{shorts,embed,live,v,e}/<id>
  const pathPrefixes = {'shorts', 'embed', 'live', 'v', 'e'};
  if (segments.length >= 2 && pathPrefixes.contains(segments.first)) {
    return segments[1];
  }

  return null;
}

bool _isHost(String host, String expected) {
  final normalizedHost = host.toLowerCase();
  return normalizedHost == expected ||
      normalizedHost.endsWith('.$expected');
}

/// Parses [url] as an http(s) URI, retrying with an `https://` prefix when
/// the input has no scheme.
Uri? _asHttpUri(String url) {
  final trimmed = url.trim();
  if (trimmed.isEmpty) return null;

  final parsed = Uri.tryParse(trimmed);
  if (parsed != null && parsed.host.isNotEmpty) return parsed;

  return Uri.tryParse('https://$trimmed');
}
