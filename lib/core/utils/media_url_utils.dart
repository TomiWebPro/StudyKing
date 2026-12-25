import 'package:studyking/core/utils/string_extensions.dart';

/// File extensions that identify a direct video stream or container.
const _videoExtensions = <String>{
  'mp4',
  'm4v',
  'webm',
  'mov',
  'mkv',
  'avi',
  'm3u8',
  'mpd',
};

/// Hosts that serve video content (subdomains included).
const _videoHosts = <String>[
  'vimeo.com',
  'dailymotion.com',
  'twitch.tv',
];

/// Parses [value] and returns a [Uri] with a host when one can be found.
///
/// Bare hosts without a scheme (`vimeo.com/123`) are parsed as `https://`
/// URLs. Local paths and `file://` URLs keep an empty host and therefore
/// never classify as a video page.
Uri? _uriWithHost(String value) {
  final trimmed = value.trim();
  if (trimmed.isEmpty) return null;
  final parsed = Uri.tryParse(trimmed);
  if (parsed == null) return null;
  if (parsed.host.isNotEmpty) return parsed;
  if (parsed.scheme.isNotEmpty) return parsed;
  final withScheme = Uri.tryParse('https://$trimmed');
  if (withScheme != null && withScheme.host.isNotEmpty) return withScheme;
  return parsed;
}

String _hostOf(String url) => _uriWithHost(url)?.host.normalized ?? '';

bool _matchesDomain(String host, String domain) =>
    host == domain || host.endsWith('.$domain');

/// True when [url] points at a video page (known video host) or at a direct
/// video stream/container URL (by file extension), independent of YouTube.
///
/// Matching happens on the parsed host (exact domain or subdomain suffix)
/// rather than on the raw URL string, so `https://www.Vimeo.com/123` is
/// recognised while lookalikes such as `vimeo.com.evil.example` are not.
bool isVideoUrl(String url) {
  final trimmed = url.trim();
  if (trimmed.isEmpty) return false;

  final host = _hostOf(trimmed);
  if (host.isNotEmpty) {
    if (_videoHosts.any((domain) => _matchesDomain(host, domain))) {
      return true;
    }
    // Coursera serves video on lecture pages; course/landing pages stay web
    // pages so they are still scraped instead of failing as a video.
    if (_matchesDomain(host, 'coursera.org') &&
        (_uriWithHost(trimmed)?.path.normalized.contains('/lecture/') ??
            false)) {
      return true;
    }
  }

  final path = Uri.tryParse(trimmed)?.path ?? '';
  final lastSegment = path.split('/').last.normalized;
  final dot = lastSegment.lastIndexOf('.');
  if (dot <= 0 || dot == lastSegment.length - 1) return false;
  return _videoExtensions.contains(lastSegment.substring(dot + 1));
}
