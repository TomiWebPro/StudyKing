import 'app_build_config.dart';
import 'timeouts.dart';
import 'package:studyking/core/errors/exceptions.dart';

class ApiSecrets {
  const ApiSecrets({
    required this.openRouterApiKey,
    required this.googleApiKey,
    required this.whisperApiKey,
  });

  final String openRouterApiKey;
  final String? googleApiKey;
  final String? whisperApiKey;

  factory ApiSecrets.fromRuntime({
    required String openRouterApiKey,
    String? googleApiKey,
    String? whisperApiKey,
  }) {
    if (openRouterApiKey.isEmpty && BuildConfig.environment == AppEnvironment.production) {
      throw AppException(message: 'Missing OPENROUTER_API_KEY in production.', type: ExceptionType.apiKeyMissing);
    }
    return ApiSecrets(
      openRouterApiKey: openRouterApiKey,
      googleApiKey: googleApiKey,
      whisperApiKey: whisperApiKey,
    );
  }

  // Distribution builds never embed provider credentials.
  factory ApiSecrets.fromEnvironment() => const ApiSecrets(
    openRouterApiKey:'', googleApiKey:null,whisperApiKey:null);

  @override
  String toString()=>'ApiSecrets(redacted)';
}

bool _isLoopbackOrLanHost(String host) {
  if(host=='localhost' || host=='::1') return true;
  // LAN mDNS hosts (Bonjour/Zeroconf, e.g. ollama.local) never leave the
  // local network, so plaintext http to them is acceptable for local
  // services (Ollama, self-hosted Whisper, custom loopback/LAN endpoints).
  if(host.endsWith('.local')) return true;
  final parts=host.split('.');
  if(parts.length!=4 || parts.any((s)=>!RegExp(r'^(0|[1-9][0-9]{0,2})$').hasMatch(s)||int.parse(s)>255))return false;
  final a=int.parse(parts[0]),b=int.parse(parts[1]);
  return a==127 || a==10 || (a==192 && b==168) || (a==172 && b>=16 && b<=31);
}

/// Whether [value] points at a loopback/LAN/mDNS host (localhost, ::1,
/// `*.local`, or a private IPv4 range) over http or https. Local
/// OpenAI-compatible servers (LM Studio, vLLM, llama.cpp) are typically
/// keyless and reached over plaintext http on such hosts.
bool isLoopbackOrLanEndpoint(String value) {
  final uri=Uri.tryParse(value);
  if(uri==null || !uri.hasAuthority || uri.host.isEmpty ||
     (uri.scheme!='http' && uri.scheme!='https')) { return false; }
  return _isLoopbackOrLanHost(uri.host);
}

bool isAllowedEndpoint(String value,{bool ollama=false,bool localService=false}) {
  final uri=Uri.tryParse(value);
  if(uri==null || !uri.hasAuthority || uri.host.isEmpty || uri.userInfo.isNotEmpty ||
     uri.hasQuery || uri.hasFragment || value.contains('\\') || RegExp(r'\s').hasMatch(value)) {
    return false;
  }
  if(uri.scheme=='https') return true;
  // Plaintext http is only allowed for local providers (Ollama, or a
  // custom provider) when the host is loopback/LAN/mDNS. Public hosts
  // over http stay rejected.
  if(!(ollama||localService) || uri.scheme!='http') return false;
  return _isLoopbackOrLanHost(uri.host);
}

class ApiConfig {
  const ApiConfig({
    required this.openRouterBaseUrl,
    required this.openRouterRequestTimeout,
    required this.youtubeBaseUrl,
    required this.youtubeRequestTimeout,
  });

  static const String openRouterBaseUrlString = 'https://openrouter.ai/api/v1';
  static const String openCodeGoBaseUrlString = 'https://opencode.ai/inference/go/openai/v1';
  static const String openCodeGoUserAgent = 'StudyKing/1.0';

  /// Normalizes user-entered or stored OpenCode Go base URLs to the
  /// OpenAI-compatible `/inference/go/openai/v1` base path.
  static String normalizeOpenCodeGoBaseUrl(String rawUrl) {
    var trimmed = rawUrl.trim().replaceFirst(RegExp(r'/+$'), '');
    if (trimmed.isEmpty) return openCodeGoBaseUrlString;
    if (trimmed.endsWith('/chat/completions')) {
      trimmed = trimmed.substring(0, trimmed.length - '/chat/completions'.length);
    }
    if (trimmed == 'https://opencode.ai/inference/go' ||
        trimmed == 'https://opencode.ai/inference/go/v1') {
      return openCodeGoBaseUrlString;
    }
    return trimmed;
  }

  static String get _ollamaUrlFromEnv => const String.fromEnvironment('OLLAMA_BASE_URL');
  static String get _openAIUrlFromEnv => const String.fromEnvironment('OPENAI_BASE_URL');
  static String get _whisperModelFromEnv =>
      const String.fromEnvironment('WHISPER_MODEL');

  static String get ollamaDefaultUrl =>
      _ollamaUrlFromEnv.isNotEmpty ? _ollamaUrlFromEnv : 'http://localhost:11434';
  static String get openAIDefaultUrl =>
      _openAIUrlFromEnv.isNotEmpty ? _openAIUrlFromEnv : 'https://api.openai.com/v1';

  /// Model name for the ASR endpoint: `WHISPER_MODEL` when set (self-hosted
  /// OpenAI-compatible servers often validate the model name), otherwise the
  /// OpenAI default `whisper-1`.
  static String get whisperModel =>
      _whisperModelFromEnv.isNotEmpty ? _whisperModelFromEnv : 'whisper-1';
  static const String youtubetranscriptBaseUrl = 'https://youtubetranscript.com';
  static const String youtubetranscriptApiUrl = 'https://youtubetranscript.com/api/transcript';
  static const String userAgent = 'Mozilla/5.0 (compatible; StudyKing/1.0)';
  static const String bearerAuth = 'Bearer ';

  final Uri openRouterBaseUrl;
  final Duration openRouterRequestTimeout;
  final Uri youtubeBaseUrl;
  final Duration youtubeRequestTimeout;

  static final Uri _openRouterBaseUrl = Uri.parse(openRouterBaseUrlString);
  static final Uri _youtubeBaseUrl = Uri.parse('https://www.googleapis.com/youtube/v3');

  factory ApiConfig.forEnvironment(AppEnvironment environment) {
    switch (environment) {
      case AppEnvironment.production:
        return ApiConfig(
          openRouterBaseUrl: _openRouterBaseUrl,
          openRouterRequestTimeout: Timeouts.openRouterTimeoutProduction,
          youtubeBaseUrl: _youtubeBaseUrl,
          youtubeRequestTimeout: Timeouts.youtubeTimeoutDefault,
        );
      case AppEnvironment.staging:
        return ApiConfig(
          openRouterBaseUrl: _openRouterBaseUrl,
          openRouterRequestTimeout: Timeouts.openRouterTimeoutStaging,
          youtubeBaseUrl: _youtubeBaseUrl,
          youtubeRequestTimeout: Timeouts.youtubeTimeoutDefault,
        );
      case AppEnvironment.development:
        return ApiConfig(
          openRouterBaseUrl: _openRouterBaseUrl,
          openRouterRequestTimeout: Timeouts.openRouterTimeoutDevelopment,
          youtubeBaseUrl: _youtubeBaseUrl,
          youtubeRequestTimeout: Timeouts.youtubeTimeoutDevelopment,
        );
    }
  }
}
