## 2.7.4

* The code follows the standard Dart formatter. No code changes.
* The README now says that the speed against shelf and Dart Frog is with the optional Quadrant engine.

## 2.7.3

* The source repository moved to [github.com/softpixel-in/quadrant_server](https://github.com/softpixel-in/quadrant_server). No code changes.

## 2.7.2

Nothing needs changing to upgrade: there are no API changes.

### Fixed

- **A request whose path is not a valid URI no longer hangs** — On `ServerEngine.quadrant`, a request such as `GET //[` threw before it reached any handler. The client never got a response, and the request stayed counted as in flight, which held up a graceful `close()`. It now gets a `400`.

### Changed

- **Faster, most of all with middleware** — In the included benchmark, `ServerEngine.quadrant` serves up to 14% more requests per second than in 2.7.1, 8% more on average: 13.9% more through a stack of five middlewares, 12.4% with `helmet()`, 8% on a plain route. Where the time went:
  - **Response headers are encoded once.** A header line sent again with the same value, such as `helmet()`'s or a route's content type, is reused instead of being checked and copied byte by byte. The cache is per isolate and bounded, and a header whose value changes on every response, such as `x-request-id`, stops being cached after 8 values.
  - **Responses are written without a copy.** The head, and a small body, go to the socket straight from a reused buffer; only what the socket does not take at once is copied.
  - **No `Completer` per response** unless something waits on `HttpResponse.done`.
  - **Fewer clock reads**: one instead of three for a request without a body.
- **Less work per request in the framework itself, on both engines** — The middleware chain hands on each middleware's own future instead of wrapping it in another. A request's `Request` is built once, after routing, instead of twice. A route without `:param` or `*` is found with a single lookup; the first registered match still wins. The query string is parsed in one pass, and only parts with `%`, `+` or non-ASCII characters are decoded; `req.query` holds the same as before.

### Docs

- **"Compared with other frameworks" in the README** — Results against Axum, Rocket, Fastify, Gin, FastAPI and Laravel, and against shelf and Dart Frog, which quadrant_server outpaces about 3 and 3.7 times. Full results and method in `benchmark/results/framework-comparison.md`.

## 2.7.1

**2.7.0 was published by mistake with the code of 2.6.0, and is retracted.** It has none of the changes below; upgrade from 2.6.0 straight to 2.7.1.

### Before you upgrade

Nothing needs changing for most apps. These can change what you see:

- `requestId()` IDs are still random UUID v4s, but no longer unpredictable. Do not use them as secrets.
- `logger()` without `output` prints the lines of one burst of requests together, a moment after them, instead of one at a time.

### Added

- **`QuadrantServer(engine: ServerEngine.quadrant)`** — An optional HTTP/1.1 engine written in pure Dart on raw sockets, in place of dart:io's `HttpServer`. In the included benchmark it serves about 1.8 to 2 times as many requests per second as the default engine, because it allocates far less per request. It needs no native code, and the package still has no dependencies. `req.raw` is still an `HttpRequest`, so middlewares, SSE, `StreamResponse`, WebSockets, `listenSecure()` and `QuadrantCluster` all work with it. The default is still `ServerEngine.dartIo`. See "A faster HTTP engine" in the README for how it differs.
- **`EngineOptions`**, passed as `QuadrantServer(engineOptions:)` — Limits for `ServerEngine.quadrant`: `maxConnections` (past it, new connections get `503`), `maxRequestsPerConnection` (then `connection: close`, which spreads long-lived clients across a cluster again), `idleTimeout`, `headerTimeout`, `bodyTimeout` (a body that stops arriving while the handler reads it gets `408`), `maxHeaderBytes`, `maxHeaderCount`, and `dateHeader`. `idleTimeout` also applies to `ServerEngine.dartIo`.
- **`benchmark/memory.dart`** — Measures a compiled server's memory: idle, per open connection, and with large bodies, on both engines.
- **`benchmark/soak.dart`** — Runs a server for minutes under mixed, partly hostile traffic and checks every answer, the memory, and that no connection is left open.

### Changed

- **`logger()` prints in batches by default** — Lines logged during one burst of work go out together in a single `print`, straight after it, instead of one system call per request. Each line still appears within about a millisecond. A custom `output` is still called once per line, as before.
- **`requestId()` generates IDs faster** — Still random UUID v4s, now from a fast generator seeded from `Random.secure()` once per isolate, instead of four calls to `Random.secure()` per request. IDs stay unique, but are no longer unpredictable, so do not use them as secrets.
- **`bodyParser()` decodes JSON straight from the bytes**, without building the body as a String first.
- **Less work per request in the framework itself, on both engines** — Middlewares hand context and parsed bodies to the rest of the chain through one object per request, instead of five `Expando` lookups at every step. Each route's middleware list is built once, not per request. The router looks only at the routes whose first path segment fits, instead of every route for the method; the first registered match still wins.
- **Less memory with large bodies on `ServerEngine.quadrant`** — Reads from a socket are capped at 64 KB. Uncapped, a fast upload on a busy server could take megabytes in one allocation, kept alive by the body chunks pointing into it: in `benchmark/memory.dart`, peaks of 210 to 230 MB came down to about 80 MB, in line with dart:io, and throughput rose by about 12%. A streamed response now waits once 256 KB is queued for a connection, instead of 1 MB, which bounds what each slow client can hold.
- **`bodyParser()` and `formParser()` read a body with a `content-length` straight into one buffer of that size**, instead of collecting chunks and copying them into one at the end, so a body is not held twice.
- **`RequestHolder` is only consulted if you use it** — The built-in parsers no longer go through it. `RequestHolder.instance.setParsedBody()` still works for parsers of your own.

## 2.6.0

### Before you upgrade

Nothing needs changing for most apps, but these can change what a client sees:

- `multipartParser()` now has limits it did not have before. An upload that does not fit in `maxBufferedBytes` (256 MB) gets a `503`, and a request over `maxParts` (1,000) or `maxFieldBytes` (10 MB) gets a `413`. Set any of them to `0` to turn it off.
- `multipartParser()` answers `400` for a body without its closing delimiter, which it used to accept.
- `Field.string()` answers `422` for a value that is not a string, such as `42`, which it used to accept. Use `Field.int_()` for a number, or send it as text.
- Global middleware now runs for requests that match no route. See **Changed** below.

### Security

- **`rateLimit()` could be bypassed over IPv6** — Each address had its own count, and a single client usually controls a whole /64. IPv6 clients are now grouped by /64, and IPv4-mapped addresses count as the IPv4 address they carry. This only affects the default key, not a `keyExtractor`.
- **`rateLimit()` could use unlimited memory** — A flood of distinct keys all stayed in memory until the window passed. See `maxKeys` below.
- **The streaming example in the README and in the `StreamResponse` docs allowed path traversal** — It built a file path from `req.params`, and params are URL-decoded, so `/download/..%2Fsecret.txt` could read files outside the intended directory. The examples are fixed. **If you copied that example, check your code**: use `staticFiles()` for files chosen by the client.

### Added

- **`multipartParser(diskThreshold:, tempDirectory:)`** — Files above the threshold go to a temporary file, deleted once the response is ready. Adds `UploadedFile.moveTo()`, `openRead()`, `readAsBytes()`, `isInMemory` and `path`. By default files stay in memory and `bytes` works as before; with `diskThreshold`, it throws for a file on disk.
- **`multipartParser(maxBufferedBytes:, maxParts:, maxFieldBytes:)`** — Limits on the upload data one isolate holds in memory (256 MB), the parts in a request (1,000) and the text fields in a request (10 MB). **Check these if you accept very large uploads in memory or forms with many parts**: they answer `503` and `413`, and `0` turns them off.
- **`rateLimit(maxKeys:)`** — The most clients tracked at once. Defaults to 100,000.
- **`QuadrantCluster`** — Runs one server per isolate on the same port. In the included benchmark, a typical middleware stack went from about 45,000 to 121,000 requests per second on 8 isolates, and handlers with 1 ms of CPU work scaled 7.5x. See the README for what is and is not shared between isolates.
- **Restarting isolates** — A `QuadrantCluster` isolate that dies is replaced, with a growing delay, giving up after `maxRestarts` failures in a row. Adds `maxRestarts`, `restartDelay`, `onIsolateExit` and `runningIsolates`.
- **`WebSocketGroup(name:)` and `WebSocketGroup.local()`** — Named groups broadcast across the isolates of a cluster. Outside a cluster nothing changes, and existing `WebSocketGroup()` calls still work.
- **`Field.object()` and `ListField.of()`** — Nested validation, with errors keyed by path such as `address.city` and `scores[2]`.
- **`req.context['validated']`** — After `validate()`, holds the declared fields coerced to their types. `req.body` is unchanged.
- **Schemas in the API docs** — A `validate()` on a route's own `middlewares` now appears as its request body at `/quadrant_docs`.
- **`rateLimit(trustedProxyHops:)` and `ipFilter(trustedProxyHops:)`** — Read the client IP from the `X-Forwarded-For` entries your own proxies appended, so behind a proxy clients no longer share one limit or get judged by the proxy's IP. `ipFilter()` denies a request if that IP is missing or is not a plain address.
- **CI** — A workflow runs the analyzer and tests on pushes to `main` and on pull requests.
- `listen(shared:)`, `listenSecure(shared:)` and `QuadrantServer.requestCount`.
- `benchmark/` — A repeatable load test comparing the framework with plain `dart:io`, raw sockets and a bare C++ server, with an HTML report.

### Changed

- **`multipartParser()` parses uploads as they arrive** — A file over `maxFileSize` is rejected as soon as it passes the limit, not after the whole body has been read. A line that starts with the delimiter but continues with something else now gets a `400`; the multipart format does not allow one inside a part. A disk error is a server error, not a `400`.
- **Global middleware now runs for requests that match no route** — `404`, `405` and malformed-path responses now get headers from `helmet()` and `cors()`, and `logger()` records them. Check this if you rely on the old behaviour: a global `bearerAuth()` now answers `401` instead of `404` for unknown paths, a global `rateLimit()` counts those requests, and a global `ipFilter()` blocks them.

### Fixed

- **`Field.string()` accepted any JSON type** — `{"name": 42}` or `{"name": {"a": 1}}` passed `validate()` and reached the handler unchanged, so `as String` there answered `500`. It now gets a `422`.
- **`multipartParser()` turned handler errors into `400`s** — An exception from anything after it, including the handler, returned `400 Invalid multipart body` and skipped `onError`. It now reaches the usual error handling.
- **A `413` from `bodyParser()`, `formParser()` and `multipartParser()` could be lost** — If the body was still arriving when it passed the limit, the connection closed with no response. If the declared size was over the limit, the whole body was read first. The response now goes out straight away, and the connection then closes. `bodyParser()` and `formParser()` also reject a declared size over the limit now.
- **`multipartParser()` could take a file's `name` from its `filename`** — When `filename` came first in the header, as in `filename="a.txt"; name="f"`, `fieldName` was `a.txt`.
- **`multipartParser()` accepted truncated uploads** — A body without its closing delimiter reached the handler as if complete, with a cut-off last file. It now gets a `400`. **Check this if a client of yours omits the closing delimiter.**
- **`cors()` preflight did not work** — A real `OPTIONS` request got a `405` before any middleware ran, so browsers blocked cross-origin requests that need a preflight, such as JSON `POST`s. It now gets a `204`, with `cors()` used globally, on a route, or on a `QuadrantRouter`. Route auth does not run on these requests, because browsers send no credentials with a preflight.
- **Non-ASCII responses were corrupted or empty** — `Response.ok()`, `validate()` and any response without a charset in its `content-type` were encoded as Latin-1. A name like `Zoë` arrived as invalid UTF-8, and text outside Latin-1, such as `日本語` or the `≥` in `validate()`'s own error messages, produced an empty body with no error. These responses are now UTF-8, and an explicit charset is still respected.
- **A stream that fails to start hung the request** — A `StreamResponse` whose stream was already in use left the request, and so `close()`, waiting forever. The connection is now dropped.
- **Malformed path params answered `500`** — A request such as `/users/%FF` now gets `400`, without calling `onError`.
- **`rateLimit()` slowed down with large limits** — It scanned every stored timestamp on each request. It now only touches the expired ones.
- **`close()` hung on open WebSockets and SSE streams** — They counted as in-flight requests but nothing ended them, so `close()` waited until the clients left. It now closes WebSockets with code `1001` and ends SSE streams first.
- **`close()` did not wait for `StreamResponse`** — It could return while a stream was still sending, and exiting then cut the response short. Requests now count as in flight until the response is written.
- **`staticFiles()` lost middleware headers** — It wrote straight to the socket, so headers from `helmet()`, `cors()` and `requestId()` were never sent. It now returns a `StreamResponse`. `HEAD` requests no longer read the file.
- **WebSocket callbacks lost middleware context** — `ctx.request.context` was always empty, so a WebSocket route could not see the `bearerAuth()` user or the `requestId()` value. It now holds everything the middlewares added.
- **Calling `close()` twice** while draining could leave the first call waiting forever.

### Performance

Measured with `benchmark/run.dart` on one isolate.

- **Router** — Route patterns are split once at startup and the request path once per request. An app with 100 routes went from about 28,000 to 62,000 requests per second when matching its last route. Matching rules did not change: the first registered route still wins.
- **`requestId()`** — About 12% more requests per second, by making fewer calls to the secure random generator. IDs are still UUID v4 from the same generator.
- **Simple routes are slightly slower** — Plain, JSON and small POST routes lost 2–4%. The likely cause is that each request now stays in flight until its response is written, which graceful shutdown needs, though the cost was not isolated.

### Added

- `Request.setContext()` — Lets your own middleware pass values downstream. Before, only the built-in middlewares could: `Next` takes no arguments, and the old doc comment showing `next(req.copyWith(...))` did not compile.
- `close(timeout:)` — stops waiting after a deadline and destroys the remaining connections.
- `QuadrantRouter.ws(heartbeat:)` — was only available on `WebSocketRoute`.

## 2.5.2

### Fixed

- **Memory spikes on request bodies** — `bodyParser()`, `formParser()` and `multipartParser()` collected the body in a `List<int>`, which takes 8 bytes per byte plus room to grow. They now use `BytesBuilder`, and `multipartParser()` no longer copies each file twice. A 45 MB multipart upload (rejected with `413` by the default 10 MB file limit) used to raise process memory to about 640 MB; it now stays around 140 MB.
- **`staticFiles()` loaded whole files into memory** — Files are now streamed from disk. Serving a 200 MB file used to take the process to 256 MB of memory; it now stays at 12 MB.
- **`WebSocketGroup` kept closed connections** — A closed connection stayed in its group until the next `broadcast()`, unless `onClose` called `remove()`. Members now leave the group by themselves when the connection closes. To make this work, the server now closes its side of a WebSocket when the client leaves, so `socket.done` completes. Calling `remove()` still works.
- **Errors in user callbacks crashed the server** — An exception thrown in a WebSocket `onMessage` or `onClose` callback, or in the server's own `onError`, ended the whole process. WebSocket callback errors now go to the route's `onError` (or are printed). A throwing `onError` now produces a plain `500`. A throwing `onClose` no longer makes `close()` hang. If `onStart` throws, the socket is now closed with code `1011`; before, it stayed open with nobody listening.
- **Malformed query strings crashed the server** — A request such as `/?a=%FF` (invalid UTF-8) threw before any handler ran, so any client could stop the process. Such bytes are now decoded as `U+FFFD`.

### Documentation

- **`SseContext.from(keepAliveInterval:)`** — Disabling the keep-alive pings means a client that went away is only noticed on the next `send()`, so the handler stays in memory until then. This is now documented.

## 2.5.1

### Security

- **Swagger UI SRI** — The `integrity` values shipped in 2.5.0 for `/quadrant_docs` were malformed and the CDN URL used a floating `@5` tag. The page now pins `swagger-ui-dist@5.33.1` with valid SHA-384 hashes.
- **`staticFiles()`** — The root-boundary check now requires a path separator, so a sibling directory whose name starts with the root's name (for example `/srv/public-private` for root `/srv/public`) is no longer reachable.
- **`multipartParser()`** — New `maxTotalBytes` option (default 50 MB) caps the whole request body, checked against `Content-Length` and again while streaming. Previously only per-file size was checked, after the full body had been buffered.

### Fixed

- **Dropped cookies** — `cors()` and `rateLimit()` no longer discard `Set-Cookie` values set with `Response.withCookie()`.
- **`StreamResponse` through middleware** — `helmet()`, `cors()`, `requestId()` and `rateLimit()` no longer replace a `StreamResponse` with an empty body.
- **`compress()` middleware order** — Compressed bodies now survive outer middlewares. Previously `compress()` only worked when it was the first middleware; otherwise clients received a gzip header with an empty body.
- **`bodyParser()` / `formParser()` 413 path** — Removed `req.raw.drain()` calls that ran after the request stream was already cancelled.
- **`rateLimit()`** — Idle clients are now evicted from memory. The docs now call it a sliding-window limiter (it never used a token bucket).

### Added

- `Response.copyWith()`, overridden by `StreamResponse`; `StreamResponse` now accepts `cookies`.
- `multipartParser(maxTotalBytes: ...)`.

### Changed

- `compress()` now returns a `StreamResponse`. The internal `consumeCompressedBody` helper was removed.

## 2.5.0

### Security & Hardening

- **`Response.redirect()` validation** — Replaced `assert` with runtime `ArgumentError` validation so invalid status codes throw in release mode.
- **`bodyParser()` error propagation** — Narrowed body parser try-catch to `on FormatException` so low-level socket and connection errors are not swallowed. Added `maxBodyBytes` guard to defend against body-size DoS (returns `413 Payload Too Large`).
- **`cors()` preflight caching** — Added `maxAge` parameter (defaults to 86,400s) emitting `Access-Control-Max-Age` header on OPTIONS preflights to prevent repeated OPTIONS round-trips.
- **`docs.dart` CDN asset integrity** — Added Subresource Integrity (SRI) hashes (`integrity` & `crossorigin`) to Swagger UI CDN scripts and stylesheets.
- **Static files path traversal security** — Path resolution in `staticFiles()` now normalizes paths with URI semantics to prevent directory traversal escapes (`..`).
- **`docsLocalOnly` option wiring** — Fixed constructor parameter passthrough in `QuadrantServer` so `docsLocalOnly: false` is honored when intentionally deployed behind a proxy.

### Added

- **`helmet()` middleware** — Injects 8 essential HTTP security headers (`X-Content-Type-Options`, `X-Frame-Options`, `Referrer-Policy`, etc.).
- **`requestId()` middleware** — Generates and forwards `X-Request-ID` (UUID v4) for distributed request tracing, exposed in `req.context['requestId']`.
- **`rateLimit()` middleware** — Sliding-window rate limiting per client IP or custom key with `X-RateLimit-*` and `Retry-After` headers.
- **`bearerAuth()` middleware** — Extracts bearer token, validates against async callback, and injects principal into `req.context['user']`.
- **`ipFilter()` middleware** — Allow-list or deny-list client IP addresses supporting exact match and IPv4/IPv6 CIDR ranges.
- **`cookieParser()` middleware & Response cookie helpers** — Parses `Cookie` header into `req.context['cookies']`; added `Response.withCookie()` and `Response.clearCookie()` with `Set-Cookie` generation.
- **`formParser()` middleware** — Decodes `application/x-www-form-urlencoded` payloads into `req.body` with configurable byte limits.
- **`multipartParser()` middleware** — Handles multipart file uploads and form fields, exposing typed `UploadedFile` instances in `req.context['files']`.
- **`compress()` middleware** — Response gzip compression using `dart:io` `GZipCodec` with `Accept-Encoding` negotiation.
- **`etag()` middleware** — Generates weak ETags and handles `If-None-Match` conditional requests returning `304 Not Modified`.
- **`SseContext`** — Push-based Server-Sent Events (SSE) compatible with browser `EventSource` and automatic keep-alive comment pings.
- **`StreamResponse`** — Response subclass for streaming raw bytes directly to client sockets without memory buffering.
- **Request validation DSL** — `BodySchema` and `Field` (`string`, `int_`, `double_`, `bool_`, `list`) with `validate()` middleware returning `422 Unprocessable Entity`.
- **`listenSecure()`** — First-class HTTPS/TLS binding with `certificateChain` and `privateKey` files.
- **Health check endpoint** — Optional built-in `/health` reporting uptime, request counts, and RSS memory usage.
- **WebSocket heartbeats** — Configurable `heartbeat` duration on `WebSocketRoute` for automatic ping/pong keepalive.
- **Graceful in-flight request draining** — `app.close()` drains active requests before terminating.
- **`timeout(Duration, {onTimeout})` middleware** — Races the handler chain against a deadline; returns `408` with `{"error":"Request Timeout","timeoutMs":…}` or your `onTimeout` response.
- **`staticFiles(rootDir, {indexFallback})` route handler** — MIME detection, `ETag`/`Last-Modified` with `304` for `If-None-Match`/`If-Modified-Since`, `Cache-Control: public, max-age=3600`, `index.html` fallback.
- **`healthCheckPath` option** — Default `/health`. The endpoint is answered before middleware runs, so it skips auth, rate limiting and logging.
- **`app.close({force})`** — `force: true` skips draining in-flight requests.
- **TLS/binding options** — `listenSecure(password:)` for encrypted keys; `listen`/`listenSecure` accept `address`.
- **Validation rules** — `required`, `minLength`, `maxLength`, `matches(RegExp)`, `email`, `oneOf`, `min`, `max`, `minItems`, `maxItems`. String inputs are coerced for int/double/bool fields. Failures return `422 {"errors": {field: message}}`.
- **`SseContext` API** — `send(id:, retry:)`, `sendComment()`, `close()`, `isOpen`, `keepAliveInterval` (default 15 s, `Duration.zero` disables), `X-Accel-Buffering: no`.
- **`WebSocketGroup`** — `exclude:` on `broadcast`/`broadcastJson`, plus `isEmpty`, `isNotEmpty`, `length`, `members`.
- **Middleware options** — `bearerAuth(contextKey, realm)` with `WWW-Authenticate` on 401; `ipFilter(onDeny)`; `multipartParser(maxFileSize, filesContextKey, fieldsContextKey)` returning `413` for oversized files; `bodyParser`/`formParser` accept `maxBodyBytes: 0` to disable the limit; all 8 `helmet()` headers are overridable and `null` removes one.

### Fixed

- **WebSocket upgrade error handling** — Upgrades failing in `onError` now return an HTTP error response to the client rather than leaving the connection hanging.
- **WebSocket middleware chain sentinel** — Replaced dummy 200 response with `Response(204)` sentinel.
- **Connection close resilience** — Guarded `_writeResponse` against writing to already-closed HTTP sockets.
- **Banner ASCII padding** — Handled high route counts safely with `max(0, ...)`.

## 2.0.0

### Added

- **`QuadrantRouter`** — prefix-mounted route grouping; organise large apps without repeating path prefixes. Supports router-level middlewares applied to all routes in the group.
- **`WebSocketGroup`** — built-in broadcast/room utility. `add()`, `remove()`, `broadcast()`, `broadcastJson()`, `closeAll()` with lazy cleanup of stale connections.
- **`WebSocketContext.isOpen` / `isClosed`** — check connection state before sending to avoid throwing on a closed socket.
- **`WebSocketContext.sendJson()`** — convenience JSON-encode-and-send shortcut.
- **Wildcard route segments** — `Route.get(path: '/files/*', ...)` captures the full remaining path as `req.params['*']`.
- **`Response.redirect()`** — 301/302/307/308 redirect with `location` header.
- **`Response.text()`** — plain-text response with `content-type: text/plain`.
- **`Response.html()`** — HTML response with `content-type: text/html`.
- **`Response.conflict()`** — 409 Conflict.
- **`Response.unprocessableEntity()`** — 422 Unprocessable Entity.
- **Typed query helpers on `Request`** — `queryString()`, `queryInt()`, `queryDouble()`, `queryBool()` with default value support.
- **`Request.bodyAsMap` / `bodyAsList`** — safe typed casts for the parsed body.
- **`app.close()`** — graceful shutdown that waits for in-flight requests.
- **`docsLocalOnly` parameter** — control whether `/quadrant_docs` is loopback-only (default: `true`).
- **`logger()` output sink** — injectable log destination: `logger(output: myLogger.info)`.
- **`cors()` named parameters** — `methods` and `allowedHeaders` now configurable.
- **Startup banner** — printed when `docs: true` showing host, route counts, and docs URL.
- Unit test suite (`test/quadrant_server_test.dart`) covering router, response factories, QuadrantRouter, and middleware.
- `analysis_options.yaml` with `lints/recommended` and strict type-checking.

### Fixed

- **`RequestHolder` hash collision** — replaced `hashCode`-based `Map` key with `Expando<Object>` keyed on the `HttpRequest` object itself. Eliminates body cross-contamination under concurrent load.
- **`bodyParser` silently dropped JSON array bodies** — `req.body` is now `dynamic` and accepts top-level `List` payloads.
- **Plain-string responses lacked `Content-Type`** — all string response bodies now carry `content-type: text/plain; charset=utf-8`.
- **WebSocket upgrade errors silently swallowed** — upgrade failures now delegate to `onError` or print a warning.
- **`/quadrant_docs` accessible from external IPs** — loopback guard is now active by default (`docsLocalOnly: true`).
- **`internalServerError` leaked raw exception messages** — default error handler now returns a generic safe message; users opt in to detail via `onError`.

### Improved

- **`cors()`** now sets `Vary: Origin` when `origin != '*'` for correct CDN/proxy caching behaviour.
- **`WebSocketContext.send()`** is now a no-op when the socket is closed instead of throwing.

## 1.2.0


### Added

- **WebSocket support** — declarative `WebSocketRoute` with four named callbacks (`onStart`, `onMessage`, `onClose`, `onError`)
- **`WebSocketContext`** — per-connection context with `send()`, `close()`, and access to the original upgrade request (params, query, headers)
- **`webSocketRoutes` parameter** on `QuadrantServer` — declare WS endpoints alongside HTTP routes
- **Middleware support for WebSocket** — route-level middlewares run before upgrade; rejection prevents the upgrade entirely
- **Path parameters on WS routes** — `/ws/chat/:roomId` extracts params just like HTTP routes
- **`MatchedWebSocket` sealed type** — router distinguishes WS upgrades from HTTP requests at the type level
- **Docs: WebSocket section** — `/quadrant_docs` now renders WS endpoints in a table below Swagger UI

### Improved

- **Router** — `match()` accepts `isUpgradeRequest` flag; WS upgrades never fall through to HTTP GET routes

## 1.1.1

### Added

- **`/quadrant_docs` endpoint** — opt-in interactive API explorer powered by Swagger UI (CDN-loaded), enabled via `docs: true`
- **405 Method Not Allowed** — router now distinguishes "path exists, wrong method" from "path not found", returns proper `Allow` header
- **HEAD request support** — HEAD automatically falls back to GET handlers per HTTP spec
- **Trailing slash normalization** — `/users/` and `/users` now match the same route
- **URI-decoded path params** — `%20` and other encoded characters decoded automatically
- **`Route.paramNames` getter** — extracts parameter names from path pattern for introspection

### Improved

- **Router performance** — routes grouped by HTTP method for faster lookup (O(n/m) vs O(n))
- **Method normalization** — `'get'` and `'GET'` both resolve correctly

### Security

- `/quadrant_docs` locked to loopback addresses only — external IPs always get 404
- Docs route excluded from generated OpenAPI spec (no self-referencing)

## 1.0.0

- Initial release
- Core framework: `QuadrantServer`, `Request`, `Response`, `Route`, `Router`
- Middleware system with global and route-level support
- Built-in middlewares: `cors()`, `logger()`, `bodyParser()`
- Path parameter extraction (`:param` segments)
- Immutable response pattern with static constructors
- Zero external dependencies — built entirely on `dart:io`
