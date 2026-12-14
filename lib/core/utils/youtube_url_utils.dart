import 'package:studyking/core/utils/string_extensions.dart';

/// Whether [value] is a YouTube URL, classified by parsed host rather than
/// substring matching.
///
/// Substring matching misroutes lookalike inputs such as
/// `https://cdn.example.com/lecture.mp3?ref=youtube.com`,
/// `https://notyoutube.com/watch?v=x`, or `https://youtube.com.evil.com/`:
/// the host must be exactly `youtube.com`, a `.youtube.com` subdomain, or
/// `youtu.be` (or a `.youtu.be` subdomain).
bool isYouTubeUrl(String value) {
  final uri = _uriWithHost(value);
  if (uri == null) return false;
  final host = uri.host.normalized;
  return host == 'youtube.com' ||
      host.endsWith('.youtube.com') ||
      host == 'youtu.be' ||
      host.endsWith('.youtu.be');
}

/// Extracts the video id from a YouTube URL, or `null` when [value] is not
/// a YouTube URL (by host) or carries no video id.
String? extractYouTubeVideoId(String value) {
  final uri = _uriWithHost(value);
  if (uri == null) return null;
  final host = uri.host.normalized;
  if (host == 'youtu.be' || host.endsWith('.youtu.be')) {
    return uri.pathSegments.isNotEmpty ? uri.pathSegments.first : null;
  }
  if (host == 'youtube.com' || host.endsWith('.youtube.com')) {
    final v = uri.queryParameters['v'];
    if (v != null && v.isNotEmpty) return v;
    // /shorts/<id>, /embed/<id>, /live/<id>
    final segments = uri.pathSegments;
    if (segments.length >= 2 &&
        const {'shorts', 'embed', 'live'}.contains(segments.first.normalized) &&
        segments[1].isNotEmpty) {
      return segments[1];
    }
    return null;
  }
  return null;
}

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
  // which correctly fails the strict host checks above.
  final withScheme = Uri.tryParse('https://$trimmed');
  if (withScheme != null && withScheme.host.isNotEmpty) return withScheme;
  return parsed;
}
