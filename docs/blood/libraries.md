# Blood Libraries

Two layers: **`std`** (always available, no dependency) and **119 first-party packages** (added with
`blood pkg add`). Measured on `blood 0.0.26`:

| Layer | Public definitions | Notes |
|---|---:|---|
| `std` | 6,714 | 68 top-level `std.*` namespaces, plus prelude types resolvable bare |
| first-party `pkg/` | 19,249 | 91 packages, catalogued in `blood pkg search` |

Find any name offline: `blood map --sig 'std.json.*'`, `blood show --docs std.text.trim`,
`blood pkg search`, `rg -i WORD ~/.blood/toolchains/v0.0.26/share/skill/std.sig`.

## What is in `std` (no `pkg add`)

| Area | Namespaces |
|---|---|
| OS / services | `std.sys` (1,080 defs), `std.os` (714), `std.sim` (220), `std.hot`, `std.cpu`, `std.perf` (132) |
| Data structures | `std.Vec` (123), `std.Map`, `std.Set`, `std.OrderedMap`, `std.SecureMap`, `std.BTreeMap`, `std.BTreeSet`, `std.BinaryHeap`, `std.SlotMap`, `std.MmapTable`, `std.NonEmptyVec`, `std.BitSet`, `std.BitMatrix`, `std.Flags{,8,16,32}`, `std.Redacted`, `std.Box`, `std.arena`, `std.cell` |
| Text | `std.text` (191), `std.url` (41), `std.enc` (45), `std.utf16`, `std.mime`, `std.uuid` |
| Bytes | `std.bytes` (201), `std.buf` (25), `std.slice` (38), `std.io` (39) |
| Numerics | `std.num`, `std.bigint` (36), `std.math`, `std.simd` (598), `std.f32`/`f64`/`i8`…`u64`, `std.sort`, `std.iter`, `std.rand` |
| Encoding & formats | `std.json` (271), `std.compress` (171: deflate, gzip, zstd), `std.hash`, `std.crc32_ieee_update` |
| Concurrency | `std.sync` (156), `std.tasks` (65), `std.sim` |
| Testing | `std.test` (71), `std.tape` (29), `std.Tape` |
| Reflection / codegen | `std.meta` (193), `std.meta.derive`, `std.meta.json` |
| Crypto (unaudited) | `std.crypto` (397) |
| FFI | `std.ffi` (67), `std.bind` (`Pack`, scalars, tuples) |
| CLI / WebSocket | `cli` (`cli.Command`, `cli.Spec`, `cli.RawOperand`), `std.ws` |

Predule types resolve bare: `Vec`, `Box`, `Option`, `Result`, `Map`, `Set`, `Ordering`, `NotFound`,
`Eq`, `Copy`, `Storable`, `Shared`, `Mutex`, `Atomic`.

Also already in `std`, so don't re-implement: `std.Redacted` (secrets), `std.sync.SingleFlight`
(in-flight dedup), `std.tasks` (structured concurrency + `SimClock`), `std.sys.Clock.{Test,Fixed}`,
`std.sys.MemFs` (in-memory FS for tests), `std.Log` (a service), `std.compress`, `std.json`,
`std.url`, `std.SecureMap`.

## Adding a package

```sh
blood pkg add sql --caps Clock          # direct dep, caps printed when required
blood pkg add http --caps Clock,Fs,Net,Process,Random,Scheduler
blood pkg lock                          # after grants are in place
```

`blood pkg add` never edits files when authority is missing: it prints the exact `Dep`, `Grant`,
`--caps`, `--allow-ffi` and `--allow-callback` lines to add. Verified trace:

```
$ blood pkg add http --dry-run
pkg: authority approval required (no files modified)
  direct dependency 'http' requires caps: [.Clock, .Fs, .Net, .Process, .Random, .Scheduler]
    manifest: Dep { name: "http", source: .Blood, caps: [.Clock, .Fs, .Net, .Process, .Random, .Scheduler] }
    flags:    --caps Clock,Fs,Net,Process,Random,Scheduler
  transitive dependency 'schedule' (via http -> schedule) requires caps: [.Clock]
    grants:   Grant { via: ["http", "schedule"], caps: [.Clock] }
  transitive dependency 'tls' (via http -> tls) requires caps: [.Fs]
    grants:   Grant { via: ["http", "tls"], caps: [.Fs] }
  transitive dependency 'tls.io' (via http -> tls.io) requires caps: [.Fs, .Net]
    grants:   Grant { via: ["http", "tls.io"], caps: [.Fs, .Net] }
```

Adding the grant to `package.blood` first, then re-running `add`, works:

```blood
Package {
    name: "probe"
    version: "0.1.0"
    entry: "probe.main"
    deps: [
        Dep { name: "sql", source: .Blood, caps: [.Clock] },
        Dep { name: "sql.sqlite", source: .Blood, caps: [.Clock, .Fs, .Stdio] },
    ]
    grants: [Grant { via: ["sql.sqlite", "bsqlite"], caps: [.Clock, .Fs, .Stdio] }]
}
```

Package catalog, `blood pkg search` (`(early)` = less tested, changes more often; `workspace-only`
= cannot be fetched as an external `.Blood` dependency; `ffi` = declares its own `ffi:` block):

| Package | Defs | Authority | Purpose | Status |
|---|---:|---|---|---|
| `abi` | 25 | pure | C, Metal, WGSL and HLSL headers from Blood structs | stable |
| `ansi` | 6 | pure | finds terminal control sequences in text | stable |
| `arrow` | 470 | pure | Apache Arrow arrays, record batches, compute kernels and IPC files | early |
| `audio` | 800 | pure | sound synthesis, scores and ready-made effects | stable |
| `audio.sfx` | 64 | pure | sound synthesis, scores and ready-made effects | stable |
| `binfmt` | 385 | pure | ELF, Mach-O, PE, archives and DWARF line tables | stable |
| `bitmap` | 89 | pure | Roaring bitmaps | early |
| `blas` | 30 | pure | vector and matrix routines, in Blood or on Accelerate and OpenBLAS | early |
| `blas.cblas` | 1 | ffi | vector and matrix routines, in Blood or on Accelerate and OpenBLAS | early |
| `blood_core` | 97 | pure | shared types for assets, snapshots and caches | stable |
| `bls` | 59 | ffi | BLS12-381 signatures, through the native `blst` library | early |
| `brotli` | 18 | pure | Brotli codec | stable |
| `bsqlite` | 444 | Clock, Fs, Stdio | reads and writes SQLite 3 files, also from C and WebAssembly | stable |
| `bsqlite.cabi` | 81 | Clock, Fs, Stdio, ffi | reads and writes SQLite 3 files, also from C and WebAssembly | stable, workspace-only |
| `cache` | 109 | pure | bounded LRU/TinyLFU caches with TTL/TTI and single-flight loading | early |
| `cbor` | 175 | pure | CBOR encoding and decoding | early |
| `color` | 61 | pure | color spaces, corrections and `.cube` LUTs | stable |
| `config` | 66 | Env, Fs | settings from `.env` (dotenv) and TOML, secrets kept out of errors | stable |
| `crypto` | 46 | pure | swappable `Crypto` service | early |
| `crypto.openssl` | 1 | ffi | Linux OpenSSL 3 `crypto.Crypto` | early |
| `csv` | 84 | pure | CSV and TSV reading and writing | stable |
| `decimal` | 98 | pure | exact decimal arithmetic for money | early |
| `diff` | 151 | ffi | diffs, patches and three-way merges | stable |
| `ffv1` | 24 | pure | reads and writes FFV1 lossless video frames | early |
| `flac` | 30 | pure | reads and writes FLAC audio | early |
| `fuzzy` | 39 | pure | scored fuzzy matching for pickers | stable |
| `gguf` | 74 | pure | GGUF model headers, metadata and tensor tables | early |
| `git` | 215 | Env, Fs | reads a local Git repository: index, objects, refs, history, diffs and status | early |
| `git.config` | 5 | pure | lexes Git config bytes | early |
| `gpu` | 217 | pure | building blocks for GPU hosts, with a simulator for tests | stable |
| `grammar` | 40 | ffi | constrains model output to a JSON Schema, regex or EBNF grammar | stable |
| `graph` | 225 | pure | graphs, traversals and shortest paths | early |
| `grpc` | 261 | Clock, Fs, Net, Process, Random, Scheduler | gRPC clients and servers | stable |
| `html` | 198 | pure | entities and escaping | early |
| `http` | 1959 | Clock, Fs, Net, Process, Random, Scheduler | HTTP/1.1 and HTTP/2 clients/servers, routing, OpenAPI, SSE and WebSockets | stable |
| `http.h3` | 202 | Clock, Fs, Net, Process, Random, Scheduler, ffi (via dep) | HTTP/3 over `quic` | early |
| `http.tls` | 1 | Clock, Fs, Net, Process, Random, Scheduler | HTTPS for `http` clients | stable |
| `image` | 410 | pure | decodes, resizes and encodes images, also from C and WebAssembly | stable |
| `image.cabi` | 3 | ffi | decodes, resizes and encodes images, also from C and WebAssembly | stable |
| `jni` | 183 | ffi | Java Native Interface bindings | early, workspace-only |
| `jsonrpc` | 183 | pure | JSON-RPC 2.0 messages, clients and servers | early |
| `jwt` | 72 | pure | signs and verifies JSON Web Tokens | early |
| `kmeans` | 18 | Scheduler | k-means clustering | stable |
| `kv` | 204 | Fs | an embedded key-value store | stable |
| `kzg` | 125 | ffi | KZG polynomial commitments, through `blst` | early |
| `log` | 65 | Clock, Env, Fs, Stdio | where `std.Log` output goes: stderr, files or memory | stable |
| `lua` | 44 | pure | sandboxed Lua 5.1 interpreter | early |
| `lz4` | 36 | pure | LZ4 blocks and frames | early |
| `materials` | 10 | pure | twenty OpenPBR materials and procedural surfaces | stable |
| `math` | 544 | pure | 2D and 3D vectors, matrices and quaternions | stable |
| `math.tex` | 128 | pure | parses and lays out LaTeX math | stable |
| `mcp` | 120 | pure | MCP server and stdio | early |
| `mcp.stdio` | 10 | Stdio | MCP server and stdio | early |
| `md` | 57 | pure | Markdown and GFM to HTML or terminal text | stable |
| `merkle` | 60 | pure | Merkle trees and inclusion proofs | early |
| `mermaid` | 134 | pure | Mermaid diagrams, laid out and exported as SVG | stable |
| `metrics` | 174 | pure | Prometheus counters, gauges and histograms | early |
| `motion` | 80 | pure | springs, easing curves and sequences | stable |
| `msgpack` | 210 | pure | MessagePack encoding and decoding | early |
| `noise` | 51 | pure | seeded procedural noise | stable |
| `objc` | 135 | ffi | Objective-C interop | stable, workspace-only |
| `otel` | 279 | Clock, Env, Random | OpenTelemetry tracing and codecs | early |
| `otel.grpc` | 12 | Clock, Env, Fs, Net, Process, Random, Scheduler | OTLP/gRPC export for traces, metrics and logs | early |
| `otel.http` | 46 | Clock, Env, Fs, Net, Process, Random, Scheduler, Stdio | OTLP/HTTP export and `std.Log` sink | early |
| `parquet` | 49 | pure | reads Apache Parquet files | early |
| `pdf` | 58 | pure | reads, splits and merges PDFs, and extracts raw text | stable |
| `pg` | 213 | Clock, Fs, Net, Random | a PostgreSQL client | stable |
| `pool` | 45 | pure | bounded pools for connections and other resources | stable |
| `proto` | 245 | pure | Protobuf encoding, decoding and code generation | stable |
| `proto.gen` | 102 | pure | Protobuf encoding, decoding and code generation | stable |
| `pty` | 34 | ffi | starts programs in a pseudo-terminal | stable |
| `quic` | 152 | Clock, Fs, Net, ffi | QUIC through ngtcp2 and OpenSSL | early |
| `ratelimit` | 129 | pure | token-bucket and GCRA rate limits | early |
| `rational` | 64 | pure | exact fractions | early |
| `redis` | 208 | Clock, Fs, Net, Random | a Redis client | early |
| `regex` | 242 | pure | regular expressions | stable |
| `schedule` | 83 | Clock | retry/repeat schedules: backoff, jitter and 5-field cron | stable |
| `secp256k1` | 38 | ffi | ECDSA verification and key recovery, through `libsecp256k1` | early |
| `semver` | 49 | pure | semantic versions and version requirements | early |
| `shader` | 167 | pure | WGSL fragment shaders that also run on the CPU | stable |
| `sketch` | 132 | pure | Bloom and cuckoo filters, HyperLogLog, Count-Min and KLL | early |
| `snappy` | 38 | pure | Snappy blocks and frames | early |
| `sql` | 371 | Clock | one interface for SQL databases, on `bsqlite` or `pg` | stable |
| `sql.pg` | 31 | Clock, Fs, Net, Random | one interface for SQL databases, on `bsqlite` or `pg` | stable |
| `sql.sqlite` | 17 | Clock, Fs, Stdio | one interface for SQL databases, on `bsqlite` or `pg` | stable |
| `svg` | 87 | pure | parses SVG and draws it on the CPU | stable |
| `syntax` | 12 | pure | a fast lexer for highlighting ten languages | stable |
| `tar` | 46 | pure | tar archives (USTAR, PAX and GNU) | stable |
| `terminal` | 438 | Env, ffi | terminal screens, input decoding and drawing, under `tui` | stable |
| `time` | 21 | Fs | time zones | stable |
| `timeline` | 81 | pure | frame and shutter timing for video | stable |
| `tls` | 353 | Fs | TLS 1.3 and certificate checks; only `tls.io` uses sockets | stable |
| `tls.io` | 66 | Fs, Net | TLS 1.3 and certificate checks; only `tls.io` uses sockets | stable |
| `tls.openssl` | 1 | Fs, Random, ffi | Linux OpenSSL 3 `tls.Tls` | early |
| `toml` | 265 | pure | parses, edits and formats TOML, keeping comments | stable |
| `tree_sitter` | 248 | Random | runs Tree-sitter grammars, with incremental edits | stable |
| `trie` | 143 | pure | radix tries and IP routing tables | early |
| `tui` | 418 | Env, ffi | full-screen and inline terminal apps | stable |
| `ui` | 3473 | ffi | native windows on macOS, Linux and Windows, plus iOS, Android and the web | stable |
| `ui.android` | 91 | ffi (via dep) | the Android and browser hosts | stable |
| `ui.app` | 109 | ffi (via dep) | runs a desktop `ui` app | stable |
| `ui.authority` | 74 | pure | the parts `ui` and `tui` are built from | stable |
| `ui.desktop` | 97 | ffi | file dialogs, links, dock badges and notifications on macOS; dialogs and links on Windows | stable |
| `ui.doc` | 38 | pure | the parts `ui` and `tui` are built from | stable |
| `ui.handoff` | 35 | pure | the parts `ui` and `tui` are built from | stable |
| `ui.render_plan` | 25 | pure | the parts `ui` and `tui` are built from | stable |
| `ui.terminal` | 258 | Clock, Fs, Net, Process, Random, Scheduler, ffi | a terminal pane for `ui` | stable |
| `ui.tokens` | 217 | pure | the parts `ui` and `tui` are built from | stable |
| `ui.web` | 48 | pure | the Android and browser hosts | stable |
| `uint` | 358 | pure | 128, 256 and 512-bit unsigned integers | early |
| `verify` | 190 | pure | property tests, model checking and simulation | stable |
| `vt` | 664 | pure | a terminal emulator without a window | stable |
| `walk` | 156 | Env, Fs, ffi | walks directories, following `.gitignore` | stable |
| `watch` | 115 | Clock, Env, Fs, ffi | watches a directory tree for changes, also from C | stable |
| `watch.cabi` | 5 | Clock, Env, Fs, ffi | watches a directory tree for changes, also from C | stable, workspace-only |
| `xml` | 39 | pure | scans XML 1.0 a chunk at a time | stable |
| `xz` | 21 | pure | XZ and LZMA2 | early |
| `yaml` | 87 | pure | parses and writes YAML 1.2.2 | early |
| `zip` | 28 | pure | ZIP archives | stable |

## Coverage summary

Counted from `blood pkg search`: **119 packages**, of which **46 carry `(early)`**, **4 are
workspace-only**, **25 mention ffi**, and **71 are pure** (no host capability at all — they run the
same in a test, a binary or WebAssembly).

Pure-by-design is the striking property: the compression codecs, image decoder, regex engine,
Protobuf/CBOR/MessagePack, the SQLite implementation, the Lua interpreter, the terminal emulator
(`vt`, 664 defs), the WGSL shader evaluator, the audio synthesizer and the LaTeX math layout all
declare no OS access. That is what makes `blood test` deterministic without a network or a real
filesystem.

### The heaviest namespaces (from `pkg.sig`)

```
ui 3473 · http 1959 · audio 800 · vt 664 · math 544 · arrow 470 · bsqlite 444
terminal 438 · tui 418 · image 410 · binfmt 385 · sql 371 · uint 358 · tls 353
otel 279 · toml 265 · grpc 261 · tree_sitter 248 · proto 245 · regex 242 · graph 225
git 215 · gpu 217 · pg 213 · msgpack 210 · redis 208 · kv 204 · html 198 · verify 190
```

## Library notes worth knowing before you pick

- **`ui`** is the single largest package (3,473 defs). Its authority is `ffi` (13 C sources, 20 libs,
  one callback `blood_ui_live_relayout_cb`), so `blood pkg add ui` needs `--allow-ffi` and the
  callback grant. macOS needs Xcode CLT 16.3+; Linux needs Clang 19+, a Vulkan driver, wgpu-native
  v29 and the Wayland/XCB/xkbcommon/FreeType/HarfBuzz/Fontconfig dev packages. Browser apps use the
  separate, pure `ui.web`.
- **`tui`** needs `Env` + `ffi`; `terminal` (438 defs) is its engine; `vt` (664 defs) is a pure
  terminal emulator you can drive headless in tests.
- **`sql` + `sql.sqlite` + `sql.pg`** share one interface; `bsqlite` is a SQLite 3 implementation
  written in Blood. Verified end to end: `@derive(sql.Row)` + `sql.query_as<Order>` against
  `sql.sqlite.Memory` passes in the VM.
- **`http`** needs six capabilities (`Clock, Fs, Net, Process, Random, Scheduler`) plus three
  transitive grants. `@derive(http.Api)` generates a router and a client from one `service`
  declaration, and `http.Call.Loopback` tests it with no socket — verified locally.
- **`verify`** is the model checker and property-testing framework that backs `blood test`'s seeds,
  fuzzing and shrinking. A model you write here is checked in every reachable state.
- **`crypto` / `tls` / `bls` / `kzg` / `merkle` / `secp256k1` / `jwt`** are early and **unaudited**.
  Treat them as experiment-only.
- **`objc`, `jni`, `*.cabi`, `watch.cabi`** are workspace-only — you cannot fetch them as external
  dependencies, only use them inside the Blood repo.
- **`lua`** is a sandboxed Lua 5.1 interpreter (44 defs) — an embedding point for user-written scripts.
- **`binfmt`** parses ELF, Mach-O, PE, archives and DWARF line tables (385 defs) — a debugging or
  binary-inspection tool in Blood is a few hundred lines.
