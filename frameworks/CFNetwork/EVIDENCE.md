# CFNetwork wrapper: evidence

## CFHTTPMessageCopyRequestURL of a received request (2026-12-12)
Test program on the Mac VM (macOS 26.7.2): `CFHTTPMessageCreateEmpty(NULL, true)`, append
`GET /preview/abc%20d/index.html?x=1 HTTP/1.1` with `Host: 127.0.0.1:1234`, then `CFHTTPMessageCopyRequestURL`:
- macOS: relativeString `/preview/abc%20d/index.html?x=1`, absoluteString `http://127.0.0.1:1234/preview/abc%20d/index.html?x=1`,
  path `/preview/abc d/index.html`, baseURL `http://127.0.0.1:1234/`.
- Reef (26 Nov package): relativeString is the absolute URL, baseURL nil (path and absoluteString the same as macOS).
CocoaHTTPServer passes `[[request url] relativeString]` as the URI to `httpResponseForMethod:URI:`; Tumult Hype's preview
server takes path component 1 ("preview") of it and answered 404 to every request under Reef.
