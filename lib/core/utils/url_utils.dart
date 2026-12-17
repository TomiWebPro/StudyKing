/// Removes every trailing slash from [url] so an endpoint path can be
/// appended without producing a double slash (`https://host//models`).
///
/// Used by the LLM services that build request URLs from a user-entered base
/// URL: a stored `https://host/` must request `https://host/models`, exactly
/// like the chat service already normalizes its base URL (#1426).
String stripTrailingSlashes(String url) => url.replaceFirst(RegExp(r'/+$'), '');
