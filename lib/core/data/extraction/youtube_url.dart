import 'package:studyking/core/utils/string_extensions.dart';

/// Domains that serve YouTube videos (subdomains included).
const _youTubeDomains = <String>[
  'youtube.com',
  'youtu.be',
  'youtube-nocookie.com',
];

/// Domain of the `youtu.be` short links.
const _youTubeShortDomain = 'youtu.be';

/// Parses [value] and returns a [Uri] with a host when one can be found.
///
/// Bare hosts without a scheme (`www.youtube.com/watch?v=x`) are parsed as
/// `https://` URLs. Local paths and `file://` URLs keep an empty host and
/// therefore never classify as YouTube.
Uri? _uriWithHost(String value) {
  final trimmed = value.trim();
  if (trimmed.isEmpty) return null;
  final parsed = Uri.tryParse(trimmed);
  if (parsed == null) return null;
  if (parsed.host.isNotEmpty) return parsed;
  if (parsed.scheme.isNotEmpty) return parsed;
  // Scheme-less input: try treating it as a bare host/path URL. A plain
  // filename such as `youtube.com.mp3` parses to host `youtube.com.mp3`,
  // which correctly fails the strict host checks below.
  final withScheme = Uri.tryParse('https://$trimmed');
  if (withScheme != null && withScheme.host.isNotEmpty) return withScheme;
  return parsed;
}

String _hostOf(String url) => _uriWithHost(url)?.host.normalized ?? '';

bool _matchesDomain(String host, String domain) =>
    host == domain || host.endsWith('.$domain');

/// True when [url] points at a YouTube domain, regardless of host casing or
/// subdomain, including the `youtube-nocookie.com` privacy-embed domain.
///
/// Matching happens on the parsed host (exact domain or subdomain suffix)
/// rather than on the raw URL string, so `https://www.YouTube.com/watch?v=…`
/// is recognised while lookalikes such as `youtube.com.evil.example` are not.
bool isYouTubeUrl(String url) {
  final host = _hostOf(url);
  if (host.isEmpty) return false;
  return _youTubeDomains.any((domain) => _matchesDomain(host, domain));
}

/// True when [url] is a `youtu.be` short link.
bool isYouTubeShortUrl(String url) =>
    _matchesDomain(_hostOf(url), _youTubeShortDomain);

/// Extracts the video id from a YouTube URL, or `null` when [value] is not
/// a YouTube URL (by host) or carries no video id.
String? extractYouTubeVideoId(String value) {
  final uri = _uriWithHost(value);
  if (uri == null) return null;
  final host = uri.host.normalized;
  if (_matchesDomain(host, _youTubeShortDomain)) {
    return uri.pathSegments.isNotEmpty ? uri.pathSegments.first : null;
  }
  if (_youTubeDomains.any((domain) => _matchesDomain(host, domain))) {
    final v = uri.queryParameters['v'];
    if (v != null && v.isNotEmpty) return v;
    // /shorts/<id>, /embed/<id>, /live/<id>, /v/<id>, /e/<id>
    final segments = uri.pathSegments;
    if (segments.length >= 2 &&
        const {
          'shorts',
          'embed',
          'live',
          'v',
          'e',
        }.contains(segments.first.normalized) &&
        segments[1].isNotEmpty) {
      return segments[1];
    }
    return null;
  }
  return null;
}
