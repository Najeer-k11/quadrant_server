# quadrant_server vs. Fastify, shelf and Dart Frog — 3 December 2026

Measured on one laptop, in performance mode on mains power. Higher req/s is
better. All quadrant numbers are quadrant_server 2.7.2, except the "before"
column in section 3, which is 2.7.1.

## In short

1. **quadrant is the fastest Dart framework measured.** On its own engine it
   handles about **3× as many requests as shelf** and **3.7× as many as Dart
   Frog**.
2. **Fastify (Node.js) is still 22–27% faster than quadrant.**
3. **Plain Dart cannot beat Fastify.** A Dart server that does no HTTP work at
   all, just raw sockets sending a fixed reply, tops out at 155,950 req/s. That
   is below Fastify's full HTTP stack (167,305). The limit is dart:io's socket
   layer, not quadrant's code.
4. **Today's changes made quadrant 1–14% faster** (8% on average), with the
   biggest gains on routes with middleware.

---

## 1. Framework comparison

Every framework serves the same two endpoints: `GET /plaintext` returns
`Hello, World!`, and `GET /json` returns `{"message":"Hello, World!"}`.
No logging.

### 1 worker (one CPU)

| Framework | `/plaintext` req/s | `/json` req/s | quadrant is… (`/plaintext`) |
|---|---:|---:|---|
| Fastify 5.12.8 (Node 26) | 167,305 | 164,808 | 0.82× (Fastify 22% faster) |
| **quadrant, quadrant engine** | **136,704** | **129,938** | — |
| quadrant, dart:io engine | 64,510 | 64,893 | 2.1× faster |
| shelf 1.4.3 + shelf_router 1.1.5 | 45,142 | 44,778 | **3.0× faster** |
| Dart Frog 1.2.8 | 36,450 | 35,053 | **3.75× faster** |

```
/plaintext, 1 worker (each █ ≈ 7,000 req/s)
Fastify (Node)              ████████████████████████  167,305
quadrant (quadrant engine)  ████████████████████      136,704
quadrant (dart:io engine)   █████████                  64,510
shelf + shelf_router        ██████                     45,142
Dart Frog                   █████                      36,450
```

### 2 workers (two CPUs)

| Framework | `/plaintext` req/s | `/json` req/s | quadrant is… (`/plaintext`) |
|---|---:|---:|---|
| Fastify (2 cluster workers) | 259,623 | 254,338 | 0.82× (Fastify 22% faster) |
| **quadrant, quadrant engine (2 isolates)** | **213,656** | **202,996** | — |
| quadrant, dart:io engine (2 isolates) | 109,673 | 109,403 | 1.9× faster |
| shelf + shelf_router (2 isolates) | 76,104 | 75,256 | **2.8× faster** |
| Dart Frog (2 isolates) | 62,462 | 60,227 | **3.4× faster** |

**What this means**

- shelf and Dart Frog both run on dart:io's `HttpServer`, which is their main
  limit. quadrant on that same dart:io engine is still about 1.4× faster than
  shelf, so quadrant's own framework layer is lighter too.
- Dart Frog handles about 20% fewer requests than shelf. It wraps every shelf
  request and response in its own objects, and its generated server adds a
  `Cascade` and two routers.
- quadrant's own engine skips dart:io's HTTP layer, which roughly doubles its
  throughput compared with running on dart:io.

---

## 2. Why Fastify still wins: the socket-layer ceiling

Same harness, one CPU, `/plaintext`. The two "no HTTP parsing" servers just
send a fixed reply to whatever arrives, which shows the most each language's
socket layer allows.

| Server | req/s | vs. raw Dart sockets |
|---|---:|---:|
| C++ epoll loop (no HTTP parsing) | 410,592 | 2.63× |
| Fastify (full HTTP plus framework) | 167,305 | 1.07× |
| **Raw Dart sockets (no HTTP parsing)** | **155,950** | **1.00× (the Dart ceiling)** |
| quadrant, quadrant engine | 136,704 | 0.88× |
| quadrant, dart:io engine | 64,510 | 0.41× |
| shelf + shelf_router | 45,142 | 0.29× |
| Dart Frog | 36,450 | 0.23× |

```
/plaintext, 1 CPU (each █ ≈ 13,700 req/s)
C++ epoll loop, no HTTP    ██████████████████████████████  410,592
Fastify (Node), full HTTP  ████████████                    167,305
Raw Dart sockets, no HTTP  ███████████                     155,950  ← Dart ceiling
quadrant (quadrant engine) ██████████                      136,704
quadrant (dart:io engine)  █████                            64,510
shelf + shelf_router       ███                              45,142
Dart Frog                  ███                              36,450
```

**What this means**

- quadrant already reaches **88% of the Dart ceiling**. Parsing, routing,
  middleware and building the response together cost under 1 µs per request.
- About 6.4 µs per request goes to dart:io's socket layer. Each socket event is
  passed from the VM's I/O thread to the isolate as a message, and each read
  allocates a new buffer. Node handles socket events on the same thread as the
  JavaScript, so it starts from a better baseline.
- Even a quadrant with zero overhead would still be about 7–11% behind Fastify
  (Fastify measured 167,305 in this run and 172,892 in an earlier one).
  **Beating Node needs a socket layer that bypasses dart:io**: calling epoll,
  read and write directly through FFI, as Node (libuv) and Rust (Tokio) do. The
  C++ result shows the kernel allows about 2.6× what dart:io reaches.
- Two separate quadrant processes performed the same as two isolates in one
  process (215,010 vs. 213,777 req/s), so the shared I/O thread is not the
  limit at 2 workers.

---

## 3. quadrant 2.7.1 vs. 2.7.2

quadrant engine, 1 isolate, measured with this repo's own runner
(`benchmark/run.dart`). "Before" is 2.7.1, as published on pub.dev. "After"
is 2.7.2.

| Scenario | Before req/s | After req/s | Change |
|---|---:|---:|---:|
| 5-middleware stack | 95,108 | 108,291 | **+13.9%** |
| helmet | 118,943 | 133,742 | **+12.4%** |
| 5 no-op middlewares | 138,254 | 150,984 | +9.2% |
| JSON | 129,681 | 141,187 | +8.9% |
| requestId | 125,464 | 136,239 | +8.6% |
| POST JSON body | 103,115 | 111,647 | +8.3% |
| plaintext, 64 connections | 142,061 | 153,581 | +8.1% |
| plaintext, 16 connections | 142,678 | 153,387 | +7.5% |
| plaintext, 256 connections | 155,746 | 166,876 | +7.1% |
| route param | 133,234 | 140,140 | +5.2% |
| plaintext, 1,024 connections | 164,687 | 166,599 | +1.2% |

In 6 of the 11 scenarios, even the slowest "after" run beat the fastest
"before" run. In the rest, the "before" runs varied by 6–12%, so those gains
are probable rather than certain. Raw data: `perf_before.json` and
`perf_after.json`.

The changes behind it:

1. Response headers that repeat on every response are cached once encoded.
2. Fewer clock reads per request.
3. The middleware chain no longer wraps each step in an extra Future.
4. Responses are written straight from a reused buffer, with no copy.
5. No Completer is created per response unless something waits on it.
6. The `Request` is built once per request instead of twice.
7. Routes without parameters are found with a single lookup.
8. Query strings are parsed in one pass.

Also fixed: a request for a path that is not a valid URI (such as `//[`) used
to hang the connection. It now gets a `400`.

---

## How it was measured

| Item | Value |
|---|---|
| Machine | Intel Core i7-13620H (6 performance + 4 efficiency cores, 16 threads), 15 GB RAM |
| OS | Arch Linux, kernel 7.3.6 |
| Power | Mains power, `performance` platform profile and CPU energy preference (checked before each run) |
| Dart | 3.14.0, every Dart server compiled with `dart compile exe` |
| Node | 26.13.1, Fastify 5.12.8 using `node:cluster`, logger off |
| Load generator | This repo's `benchmark/loader.dart` (compiled): 8 processes on CPUs 8–15, 64 keep-alive connections in total, each waiting for its response before sending the next request |
| Server CPUs | 1 worker: CPU 4. 2 workers: CPUs 4 and 6 (two separate performance cores, their hyperthreads left idle) |
| Per result | 2 s warm-up, then three 6 s runs. The middle run is reported. Zero errors in every run |
| quadrant server | The CI benchmark's `bin/server.dart` (from quadrant-benchmark), built against quadrant_server 2.7.2 |

Sections 1 and 2 used this harness. Section 3 used `benchmark/run.dart`, which
spreads the server over CPUs 0–7, so its quadrant numbers are a little higher.

## Caveats

- **Hello-world workloads.** No database and tiny responses: this measures
  framework and runtime overhead. Real apps are usually dominated by their own
  work.
- **Dart Frog's server was not built by its CLI.** `dart_frog_cli` is not
  installed, so I wrote the same code its `dart_frog build` generates: the
  route handlers, a `Cascade`, and a mounted `Router`.
- **One laptop.** The load generator ran on the same machine, over loopback. The
  GitHub Actions report (shared cloud VM, pub.dev 2.7.1) has different
  absolute numbers. It doesn't include shelf or Dart Frog, but it also puts
  Fastify ahead of quadrant.
- **The comparison scripts were temporary.** They are not in the repo, so these
  exact runs cannot yet be repeated from it.

## Next steps

1. Add shelf and Dart Frog to the quadrant-benchmark CI suite, so the public
   report shows this comparison.
2. To beat Node: prototype an FFI socket layer (Linux epoll), measured against
   the 167k Fastify line first. Only if the prototype clears it, build it into a
   new engine option.
