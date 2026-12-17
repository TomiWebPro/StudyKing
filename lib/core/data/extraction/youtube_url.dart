import 'package:studyking/core/utils/string_extensions.dart';

/// Domains that serve YouTube videos (subdomains included).
const _youTubeDomains = <String>[
  'youtube.com',
  'youtu.be',
  'youtube-nocookie.com',
];

/// Domain of the `youtu.be` short links.
const _youTubeShortDomain = 'youtu.be';

String _hostOf(String url) => Uri.tryParse(url)?.host.normalized ?? '';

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
