# Blood: Language, Libraries and Ecosystem — Research Report

**Date:** 2025-12-30 · **Version tested:** `blood 0.0.26 (#26b18274, store vintage #33f2e756)` ·
**Host:** macOS 15 arm64, Apple clang 21.0.0 · **Method:** read the shipped skill and guides, then
compiled, tested and built code against the installed toolchain.

---

## 1. Summary

Blood is a general-purpose, natively-compiling language whose selling point is not a new syntax but a
new set of **defaults**: ownership checked at compile time with no GC and no lifetime parameters;
effects (`needs`, `fails`) written into the signature so tests can substitute services; structured
concurrency with `linear` task and channel types; and compile-time code generation strong enough to
derive JSON, CLI parsers, HTTP routers and clients, SQL row mappers and C headers from one declaration.

The claim that surprised me most is the library story. For a pre-alpha language at `0.0.26`, the
first-party surface is **119 packages and 19,249 public definitions**, on top of a **6,714-definition
standard library**. Coverage includes HTTP/1.1 + HTTP/2 + gRPC, a SQLite 3 implementation written in
Blood, Arrow/Parquet, image and audio codecs, a GPU-backed native UI kit, a terminal emulator, a
sandboxed Lua interpreter, model checking, and DWARF/ELF/Mach-O parsing. A majority of packages are
**pure** — no host capability at all — which is precisely what makes `blood test` deterministic.

**Verdict.** Blood is a credible, fast, unusually well-equipped pre-alpha. It is worth building on
now for tools, CLIs, services, data pipelines, terminal apps and Wasm modules; it is not yet a place
for production cryptography, cross-OS release engineering, or anything that cannot absorb API churn.

---

## 2. What I ran (evidence table)

| Experiment | Command | Result |
|---|---|---|
| Scaffold and pass a test | `blood new probe && cd probe && blood test` | ✅ `passed=1`, 2.05 s cold |
| Build a native binary | `blood build` | ✅ `ok: built probe.main -> probe`, 0.90 s, 152 KB binary |
| Build for WebAssembly | `blood build --target wasm32-unknown-unknown` | ✅ 2,815-byte `.wasm` |
| Cross-compile to Linux from macOS | `blood build --target x86_64-unknown-linux-gnu` | ❌ missing sysroot: `unable to find library -lgcc_s`, `cannot open crtendS.o`; the compiler prints the `BLOOD_CC` wrapper fix |
| Cross-compile within arm64 | `--target aarch64-apple-darwin` | ✅ |
| Add a package with capabilities | `blood pkg add sql --caps Clock` | ✅ added; also proved the refusal path (`authority approval required (no files modified)`) |
| Multi-dep + grants | `blood pkg add sql.sqlite --caps Clock --caps Fs --caps Stdio` after editing `package.blood` | ✅ |
| Lock the graph | `blood pkg lock` | ✅ `pkg: 8 verified dependencies` |
| Property test + shrink | seed/Tape test with a wrong `page_count` | ✅ generated 535, shrank to 1, emitted a `--replay` token |
| Service substitution | `provide { std.sys.MemFs }` around an `Fs`-using function | ✅ |
| Derived HTTP API test | `@derive(http.Api)` + `http.Call.Loopback` | ✅ passed with no socket |
| SQL with derived rows | `@derive(sql.Row)` + `sql.sqlite.Memory` | ✅ passed in the VM |
| Check / lint gates | `blood check`, `blood lint`, `blood lint --dead` | ✅ check clean; lint reported 2 `unwired_export` warnings and correctly listed 4 test-only definitions |
| Catalog query | `blood pkg search` | ✅ 119 packages, offline, no workspace needed |

Artifacts of these runs live in `/tmp/bloodprobe/probe` (scratch, not part of this repo).

---

## 3. The language

Detail: [language.md](language.md). The four ideas that shape every line you write:

### 3.1 Ownership without lifetime syntax

`buf<T>` is 24 bytes (`{ ptr, len, cap }`), `str` is 24 bytes with up to 23 bytes inline, and heap
storage has exactly one owner. There are no hidden refcounts or copy-on-write. Access is stated at the
**call site**, not the declaration site:

```blood
fn f(x: T)          // read borrow
fn f(mut x: T)      // exclusive borrow  — called as f(mut x)
fn f(move x: T)     // takes ownership  — called as f(move x)
```

`let x: u64 = 0` is already mutable (`let mut` is rejected as old syntax); a local's last use moves it
for free; `@derive(Copy)` types copy bitwise; `linear struct`/`linear enum` must be consumed exactly
once. Sharing crosses into atomic RC types (`Shared<T>`, `Channel<T>`, `Sink<T>`) that are themselves
linear, so the compiler still sees who releases them.

The honest caveat is in the project's own `SECURITY.md`: the ownership checker has **known gaps**.

### 3.2 Effects in the signature

`needs { S }` names the services a function touches; `fails { E }` names the errors it can raise.
Both are checked, both appear after the return type, and both are what makes testing pleasant:

```blood
fn page_size() -> u64 needs { std.sys.Fs } {
    let text = std.sys.Fs.read_text("page_size.txt") ?? ""
    std.num.parse_u64(text.trim()) ?? 25
}

test "read the page size from a file" {
    provide { std.sys.MemFs } {
        std.sys.write_text("page_size.txt", "50\n")?
        assert page_size() == 50
    }
}
```

`provide` is a lexical block, not a mock framework. The same mechanism swaps the clock
(`std.sys.Clock.Fixed`, `.Test`), stdio (`Stdio.Capture`, `.Null`, `.BrokenPipe`, `.Full`), the
environment (`Env.Test`), process spawning (`Process.Test`), the network (`std.sim.NetEnv`) and the
task scheduler (`std.tasks.Tasks.Deterministic`). Layers compose with middleware semantics —
`provide { S.Live, S.Auth, S.Log }` needs no nesting — and forwarding layers delegate omitted ops with
`layer S.Wrap: S needs { S } { … .. }`.

### 3.3 Structured concurrency

A `scope` cannot return until its tasks have. `all` joins arms into a tuple, `race` keeps the first
result and joins the losers, `race_ok` keeps the first success, `with_timeout` cancels and joins.
`Task`, `Channel`, `Mutex` and `Shared` are linear, so a leaked task is a type error rather than a
hang you discover in production. On the VM, tasks run on seeded fibers with a virtual clock — which is
how the docs' `race` example is testable without sleeping.

### 3.4 Compile-time code generation

`@derive(...)` is the highest-leverage feature in the language. Confirmed derives, all exercised or
quoted from working code in this session: `std.Json`, `sql.Row`, `http.Api` (router **and** client
from one `service`), `cli.Command`, `abi.C` (plus Metal, WGSL, HLSL, Swift header emitters),
`Copy`, `Eq`, `Hash`, `Show`, `std.Json(omit_empty)`. The pattern is consistent: you write the data
shape or the interface once, and the compiler writes the boilerplate you would otherwise get wrong.

---

## 4. The libraries

Detail: [libraries.md](libraries.md).

**Scale.** `std` = 6,714 public definitions across 68 top-level namespaces. `pkg/` = 19,249 public
definitions across 119 packages. The heaviest namespaces: `ui` 3,473, `http` 1,959, `audio` 800,
`vt` 664, `math` 544, `arrow` 470, `bsqlite` 444, `terminal` 438, `tui` 418, `image` 410.

**Composition of the catalog** (from `blood pkg search`): 46 of 119 packages are marked `(early)`;
4 are workspace-only (`objc`, `jni`, `bsqlite.cabi`, `watch.cabi`); 25 declare or depend on FFI; and
**71 are `pure`** — zero host capabilities. Those pure packages include the surprising ones: the
compression codecs, the image decoder, the regex engine, CBOR/MessagePack/Protobuf, the SQLite
implementation, the Lua interpreter, the terminal emulator, the WGSL shader evaluator, the audio
synthesizer and the LaTeX math layout.

**The capability model is the ecosystem's best idea.** Every `Dep` carries `caps`; a transitive
dependency needs an explicit `Grant { via: [...] }`; downloaded packages are checked like your own;
and `blood pkg add` refuses to write anything until authority is granted, printing the exact lines:

```
$ blood pkg add http --dry-run
pkg: authority approval required (no files modified)
  direct dependency 'http' requires caps: [.Clock, .Fs, .Net, .Process, .Random, .Scheduler]
    manifest: Dep { name: "http", source: .Blood, caps: [.Clock, .Fs, .Net, .Process, .Random, .Scheduler] }
    flags:    --caps Clock,Fs,Net,Process,Random,Scheduler
  transitive dependency 'tls' (via http -> tls) requires caps: [.Fs]
    grants:   Grant { via: ["http", "tls"], caps: [.Fs] }
```

One real limitation, stated in the guide: `caps` does **not** bound caller-passed access. A function
whose signature says `needs { std.sys.Env }` can read the environment from a package whose own `caps`
is `[]`. Capabilities gate what a package *provides* and what its `main` *needs*, not what it is
handed.

**What is missing.** There is no central package registry — third-party dependencies are
`blood pkg add github:owner/repo@tag`. There is no `serde`-style ecosystem of community crates; the
first-party set is the ecosystem. And the crypto/TLS families are explicitly unaudited.

---

## 5. The ecosystem and toolchain

Detail: [ecosystem.md](ecosystem.md).

- **Store-backed compiler.** Sources and *verdicts* live in a content-addressed store
  (`~/.cache/blood`, overridable with `--db`/`$BLOOD_DB`). Because results are cached by content and
  the store is external, `blood check`, `blood test` and `blood build` leave your tree **byte-for-byte
  unchanged** — no generated files, no lockfile churn beyond `package.lock`. The project's headline
  incremental number (≈0.2 s to re-check one changed compiler function in 3.6M lines) follows from
  this design.
- **One CLI for the whole loop.** 13 verbs on the surface, plus `load`, `rewrite`, `cache`, `update`,
  `lsp`, `guide` under `--help-all`: `new`, `check`, `test`, `build`, `run`, `lint`, `map`, `show`,
  `profile`, `bench`, `pkg`, `toolchain`, `guide`. `--json` on all of them.
- **Profiling is first-class.** `blood profile ENTRY --lines | --alloc | --heap-live | --static |
  --asm | --compare TAG | --against CMD`, plus in-code `std.perf.{now_ns,heap_allocs,heap_bytes,
  buffer_copies}` and `@budget(max_heap_allocs: 0)` runtime budgets.
- **Benchmarks are a gate, not a report:** `blood bench --save TAG` then `--compare TAG` exits 2 if
  instructions, allocations or copies rise.
- **Targets:** native macOS arm64 and Linux on x86-64-v3/arm64, WebAssembly, plus
  `--emit exe|dylib|cdylib|staticlib|ir` and `--export-rt` for hot-reload images. Windows is
  experimental. Intel macOS is cross-compile only.
- **Governance:** MIT; bug reports welcome, **outside pull requests are not accepted**; no telemetry
  and no self-update check.

---

## 6. What you can build — ranked by fit

Detail with code: [what-you-can-build.md](what-you-can-build.md).

| Fit | Project shape | Why it fits | Risk |
|---|---|---|---|
| ★★★★★ | CLI tools, formatters, linters, `jq`/`rg`-style data tools | `@derive(cli.Command)`, native binary, `Stdio.Capture` tests, `walk`/`watch`/`regex`/`diff`/`binfmt` all present | API churn |
| ★★★★★ | HTTP/JSON services and API clients | `@derive(http.Api)` generates server + client; `http.Call.Loopback` makes them testable; `otel`/`metrics`/`ratelimit`/`cache`/`schedule`/`pool` already written | `http` needs 6 caps + 3 grants |
| ★★★★★ | SQL-backed apps | `bsqlite` is SQLite in Blood; `@derive(sql.Row)`; `sql.sqlite.Memory` for tests; `sql.pg` to swap | `pg` is less exercised here |
| ★★★★☆ | Data pipelines: Arrow, Parquet, CSV, Proto, CBOR | 470-def Arrow, Parquet reader, all pure — deterministic tests | `arrow`/`parquet` marked early |
| ★★★★☆ | Terminal apps and terminal tooling | `tui` + `terminal` + pure `vt` emulator + `pty` + `ansi` + `fuzzy` | needs `Env` + `ffi` |
| ★★★★☆ | Wasm modules and browser logic | 2.8 KB baseline; 25–27% smaller than Rust per project benchmark; `ui.web` is pure | wasm32 tasks run in turn — blocking `Channel.recv` deadlocks |
| ★★★★☆ | Network daemons, protocols | `kqueue_server.blood` recipe (std-only epoll/kqueue); `grpc`, `quic`, `jsonrpc` | hand-rolled loop is on you |
| ★★★☆☆ | Media: image, audio, shader, video frames | `image`, `audio` (800), `flac`, `ffv1`, `shader` (CPU-evaluable), `gpu` (with simulator) | media codecs are single-maintainer territory |
| ★★★☆☆ | Native desktop GUI | `ui` is 3,473 defs with an Elm-shaped app model | heaviest setup cost: FFI + callback grant + Xcode 16.3+ / Vulkan stack |
| ★★★☆☆ | Embedding / extending a host app | `--emit cdylib\|staticlib`, `@export`/`@c_fn`, `abi` header generation, `lua` sandbox | C ABI discipline required; no mutable globals |
| ★★☆☆☆ | Compilers, interpreters, dev tools | `tree_sitter`, `syntax`, `binfmt`, `git`, `diff`, `blood lsp` | you are building in the same pre-alpha you depend on |
| ★☆☆☆☆ | Anything needing production crypto/TLS | `std.crypto`/`tls`/`bls`/`kzg`/`secp256k1`/`jwt` exist | **unaudited — not for production** |

---

## 7. Risks and gaps (the part that decides adoption)

1. **Pre-alpha with no back-compat before 1.0.** Budget for `blood guide upgrading`, `api-diff.txt`,
   `blood rewrite` and `blood pkg update` every release. Do not build libraries you intend to keep for
   years without a compatibility layer of your own.
2. **Ownership checker has known gaps**, documented by the project. Memory safety is a strong default,
   not a proof.
3. **Cryptography and TLS are unaudited.** The guides repeat this in the skill, the package reference
   and the README — take it at face value.
4. **Unseeded `Map`/`Set`/`OrderedMap`** are not HashDoS-safe. `std.SecureMap` exists for untrusted
   keys; choose it deliberately.
5. **No cross-compilation sysroot out of the box.** My Linux cross-build failed on missing `crtendS.o`
   and `-lgcc_s`; the fix is a `BLOOD_CC` wrapper pointing at a target sysroot. Build on Linux, or
   install the sysroot and wire it.
6. **FFI-adjacent packages carry real setup cost.** `ui` needs 13 C sources, 20 libraries and a
   callback grant; Linux needs wgpu-native v29 plus half a dozen dev packages.
7. **46 of 119 packages are marked early**, including `arrow`, `parquet`, `git`, `metrics`, `otel`,
   `redis`, `quic`, `http.h3` and the whole crypto family. The stable set — `http`, `sql`, `bsqlite`,
   `grpc`, `regex`, `toml`, `csv`, `image`, `tui`, `ui`, `verify`, `pg`, `kv`, `md`, `pdf`, `zip` — is
   still comfortably the majority.
8. **No outside PRs accepted.** You can depend on Blood; you cannot easily ship a patch upstream.
9. **No central registry.** Third-party sharing is `blood pkg add github:owner/repo@tag`.
10. **WebAssembly concurrency differs**: tasks run in turn, and a blocking `Channel.recv` that needs a
    later task never returns — use `recv_timeout`.

---

## 8. Recommendation

**Use Blood now for**: internal tools, CLIs, HTTP/JSON services, SQLite-backed applications, data
format converters, terminal UIs, Wasm modules, and anything where native startup time, deterministic
tests and a small binary matter more than the breadth of a mature ecosystem.

**Do not use Blood yet for**: production cryptography or TLS, public-facing releases that must build
for Windows and Linux from a macOS host, or long-lived libraries whose API you cannot afford to churn.

**The one thing to copy even if you never ship Blood** is the capability model: a dependency manifest
where every edge declares what it may touch, checked at compile time, with the tool refusing to write
anything until you grant it.

---

## 9. Reference: where the knowledge lives

```
~/.blood/toolchains/v0.0.26/
├── bin/{blood,blood-dev}
├── std-store/k2-std/<hash>/{sysroot.k2,std.catalog,std.names,std.paths,std-archive/}
└── share/
    ├── skill/SKILL.md            agent guide (216 lines)
    ├── skill/std.sig             6,714 public std definitions
    ├── skill/pkg.sig             19,249 first-party definitions
    ├── skill/references/{language,packages,errors,traps}.md
    ├── skill/examples/*.blood    16 runnable programs (+1 CLI example)
    ├── guide/*.md                14 topic guides (+ topics.tsv)
    └── migrations/               UPGRADE.md, api-diff.txt
```

Live queries: `blood guide list`, `blood guide <topic>`, `blood pkg search`,
`blood map --sig 'std.json.*'`, `blood show --docs <sym>`.
