# What You Can Build With Blood

Every snippet below either ships with the toolchain (`share/skill/examples/`) or was compiled and run
locally on `blood 0.0.26`. Where I ran it, I say so.

## 1. CLI tools — the sweet spot right now

`@derive(cli.Command)` gives you parsing, defaults, usage and exit codes from a struct. Binary
inspection (`binfmt`), `regex`, `csv`, `toml`, `yaml`, `md`, `diff`, `walk` (directory walking that
follows `.gitignore`) and `watch` (directory change notification) are all present. The repo's own
`apps/bgrep`, `apps/bfd` and `apps/bjq` are exactly this shape.

```blood
namespace app

/// `greet [-n N] NAME...`: greet each name `n` times (default once).
@derive(cli.Command)
pub struct Greet {
    @cli.Command(short: "n", help: "How many times to greet", default: "1")
    count: u64,
    @cli.Command(positional: true, help: "Who to greet")
    names: Vec<str>,
}

pub fn greet(g: Greet) needs { std.sys.Stdio } fails { std.sys.IoError } {
    for name in g.names {
        for _ in 0..g.count {
            std.sys.Stdio.write_out("hello, $name\n")?
        }
    }
}

pub fn main() -> u8 needs { std.sys.Env, std.sys.Stdio } {
    try {
        let g = cli.parse<Greet>(std.os.args())?
        greet(g)?
        0
    } catch {
        std.sys.IoError { .. } => 1,
        u => cli.report(u),
    }
}
```

Why Blood is good here: startup is a native binary with no runtime, `blood test` proves the CLI parses
without spawning a process, and `Stdio.Capture` asserts exact output:

```blood
test "greets each name" {
    provide { std.sys.Stdio.Capture } {
        greet(Greet { count: 2, names: ["ana"] })?
        assert std.sys.Stdio.Capture.stdout_text()? == "hello, ana\nhello, ana\n"
    }
}
```

## 2. HTTP APIs — server, client and tests from one declaration

`@derive(http.Api)` generates the router **and** the client from a `service` block. **Verified locally:
this test passes.**

```blood
@derive(std.Json, Eq, Show)
pub struct User { id: i64, name: str }

@derive(http.Api)
pub service Users {
    @http.get(path: "/users/{id}")
    fn get(id: i64) -> User
}

layer Users.Live: Users {
    fn get(id: i64) -> User { User { id, name: "Ada" } }
}

test "get a user" {
    provide { Users.Live, Users.Http.App, http.Call.Loopback } {
        assert Users.Http.Client { base: "http://local" }.get(42)?.name == "Ada"
    }
}
```

The test never opens a socket — `http.Call.Loopback` routes the generated client into the generated
router. Add `http.tls` for HTTPS, `grpc` for gRPC, `jsonrpc` for JSON-RPC 2.0, `otel`/`metrics` for
observability, and `ratelimit`/`cache`/`schedule`/`pool` for the boring parts that are already written.

## 3. Databases — SQL with generated row mapping

**Verified locally: this test passes** (`blood test -k "orders over 100"`).

```blood
@derive(sql.Row)
pub struct Order { customer: str, total: i64 }

test "find orders over 100" {
    provide { std.sys.Clock.Live, sql.sqlite.Memory } {
        sql.exec_script("CREATE TABLE orders(customer TEXT, total INTEGER)")?
        let _ = sql.exec(
            "INSERT INTO orders(customer, total) VALUES(?, ?), (?, ?)",
            [sql.text("Acme"), sql.int(45), sql.text("Beacon"), sql.int(180)],
        )?
        let query = "SELECT customer, total FROM orders WHERE total > ?"
        let rows = sql.query_as<Order>(query, [sql.int(100)])?
        assert rows.len() == 1 && rows[0].customer == "Beacon"
    }
}
```

Three things make this pleasant: `bsqlite` is a SQLite 3 implementation **written in Blood** (444
defs), so there is no C dependency for the SQLite path; `sql.sqlite.Memory` gives you an in-memory
database in tests and `sql.sqlite` a file on disk in production; and swapping to PostgreSQL is
`sql.pg` behind the same `sql` interface.

Also here: `kv` (embedded key-value store, 204 defs), `redis`, `parquet` and `arrow` for columnar
data, `pg` for Postgres.

## 4. Native desktop UI — a 59-line checklist app

`pkg/ui` draws real windows on the GPU with layout, text, animation and a widget kit. From the README,
the shipped checklist app is 59 lines:

```blood
v.col("card", ui.Box { style: card }) { mut v =>
    for i in 0..4u64 {
        if i > 0 { ui.kit.divider_h(mut v, "d${i}", .Dark) }
        ui.kit.switch(mut v, ITEMS[i], ITEMS[i], s.done[i], .Toggle(i), .Dark)
    }
}
ui.kit.button(mut v, "publish", label, btn, .Dark, .Publish)
```

```blood
fn on(mut s: State, move msg: Msg, move cmds: ui.Cmds<Msg>) -> ui.Cmds<Msg> {
    match msg {
        .Toggle(i) => { s.done[i] = !s.done[i]; s.published = false }
        .Publish => s.published = true
    }
    move cmds
}
```

The architecture is Elm-shaped: a `Msg` enum, `on` reduces state and returns commands, and a `draw`
function describes the tree. Targets are macOS, Linux, Windows, iOS, Android and the web (`ui.web`
is pure, so it compiles to Wasm without FFI).

Caveat: `ui` is the most expensive package to adopt — it needs `--allow-ffi` plus a callback grant,
Xcode CLT 16.3+ on macOS, and on Linux Clang 19+ with a Vulkan driver, wgpu-native v29 and the
Wayland/XCB/xkbcommon/FreeType/HarfBuzz/Fontconfig dev packages.

## 5. Terminal UIs and terminal tooling

- `tui` (418 defs) — full-screen and inline terminal apps, needs `Env` + `ffi`.
- `terminal` (438 defs) — the engine under `tui`.
- `vt` (664 defs) — a **pure** terminal emulator with no window. Drive one in a test, or build a
  terminal multiplexer, recorder or test harness that asserts on screen contents.
- `pty` — start programs in a pseudo-terminal.
- `ansi` — find and strip control sequences.
- `fuzzy` — scored fuzzy matching for pickers; `syntax` — a fast lexer for ten languages.

## 6. Network daemons with no framework

The shipped `kqueue_server.blood` (364 lines, `std` only) is the recipe: one thread, every socket
non-blocking, one `std.sys.Poll` readiness queue (kqueue on Darwin, epoll on Linux). Its comments lay
out the exact loop:

```
listen   std.sys.Net.listen, non-blocking, registered Interest.of(.Readable) under LISTENER
loop     std.sys.Poll.wait for up to std.sys.POLL_BATCH events
  LISTENER ready  accept until EAGAIN; each client registered under its fd
  client readable read once; 0 bytes is the peer closing; answer every whole line; flush
  client writable flush what EAGAIN left over, then watch Readable again
```

That gives you a `SET`/`GET`/`DEL` line-protocol daemon you can swap for your own protocol — no async
runtime, no framework, one dependency-free file.

For anything higher-level, `http` (1,959 defs) covers HTTP/1.1 and HTTP/2 clients and servers,
routing, OpenAPI, SSE and WebSockets; `grpc`, `quic`, `http.h3` (early), `jsonrpc` and `tls.io` round
it out.

## 7. Data and format tooling

This is where the library breadth is almost absurd for a pre-alpha language:

| Task | Package |
|---|---|
| Columnar data | `arrow` (470 defs, record batches, compute kernels, IPC), `parquet` |
| Serialization | `proto` + `proto.gen`, `cbor`, `msgpack`, `toml`, `yaml`, `xml`, `csv`, `semver` |
| Archives | `zip`, `tar`, `brotli`, `lz4`, `xz`, `snappy` + `std.compress` (deflate, gzip, zstd) |
| Documents | `pdf` (read, split, merge, extract text), `md` (Markdown/GFM), `mermaid` (layout to SVG), `svg`, `math.tex` |
| Search | `regex`, `diff` (patches, three-way merges), `fuzzy`, `tree_sitter`, `syntax` |
| Approximate | `sketch` (Bloom, cuckoo, HyperLogLog, Count-Min, KLL), `bitmap` (Roaring), `trie` (radix, IP routing) |
| Graphs | `graph` (traversals, shortest paths), `kmeans` |
| Binary inspection | `binfmt` (ELF, Mach-O, PE, archives, DWARF line tables) |
| Version control | `git` (index, objects, refs, history, diffs, status) + `git.config` |

A `jq`-style JSON processor, a `ripgrep`-style searcher, a Parquet inspector, a PDF text extractor or a
DWARF-backed crash symbolizer are each a weekend project here.

## 8. Media and graphics

`image` (410 defs: decode, resize, encode, also from C and Wasm), `color` (spaces, corrections, `.cube`
LUTs), `audio` (800 defs: synthesis, scores, effects) + `audio.sfx` + `flac`, `ffv1` (lossless video
frames), `timeline` (frame and shutter timing), `motion` (springs, easing), `noise`, `shader` (WGSL
fragment shaders that also run on the CPU), `gpu` (GPU host building blocks **with a simulator for
tests**), `materials` (twenty OpenPBR materials), `blas` for linear algebra.

The `shader` + `gpu` pair is interesting: shaders execute on the CPU in tests, so you can assert on
rendered pixels in `blood test` and ship the same code to the GPU.

## 9. Scripting and embedding

`lua` is a sandboxed Lua 5.1 interpreter (44 defs) — embed user-written scripts in your application.
`grammar` constrains model output to a JSON Schema, regex or EBNF grammar; `gguf` reads model headers,
metadata and tensor tables; `mcp` + `mcp.stdio` give you an MCP server. Combined with `http`,
`std.json` and `std.simd`, "local LLM tooling in native code" is a realistic target.

## 10. WebAssembly modules

I built the hello package to Wasm: **2,815 bytes**. The project's own benchmark claims 25–27% smaller
than the Rust equivalent after gzip. `ui.web` is the pure browser host, `image.cabi` and `bsqlite.cabi`
expose C-ABI entry points, and `http`/`std.json`/`std.compress` all work there. WebAssembly gets the
same `provide`-based test harness, minus the services that need real OS resources.

## 11. Libraries for other languages

`--emit cdylib` / `--emit staticlib` plus `@export`/`@c_fn` produce C-callable artifacts. `abi`
generates C, Metal, WGSL and HLSL headers from your Blood structs — so a Rust/Python/Swift host can
link Blood code with correct declarations. `image.cabi` and `bsqlite.cabi` are working precedents in
the repo. `objc` and `jni` (workspace-only) cover macOS and Android interop.

## 12. Compilers, interpreters and dev tools

`tree_sitter` runs grammars with incremental edits, `syntax` lexes ten languages, `binfmt` reads
debug info, `git` reads repository objects, `diff` does three-way merges, `lsp` exists as a CLI verb
and `blood lsp` is the language's own server. `blood-dev` is a working example of a compiler-adjacent
tool written in the language it compiles.

## 13. Verified-but-honest: what makes this a good bet

The three properties I actually exercised:

**Testability without mocks.** Services are in the signature, so `provide` swaps them:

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

**Property tests that shrink.** A deliberately wrong `page_count` returned 535 in the VM, then the
shrinker reduced it to `1` — the smallest failing input — with a replay token:

```
probe.all rows fit on the pages (depth 0, Direct) vm
  fail cases=1 seed=0: assertion_failed: 525 < 535
  shrink: 14/192 probes
  reduced: bt1_31_probe.all rows fit on the pages_0_1
  rerun: blood test --replay 'bt1_31_probe.all rows fit on the pages_0_1' --engine vm
```

**Deterministic concurrency.** `provide { std.tasks.Tasks.Deterministic }` runs tasks on seeded fibers
with a virtual clock, so `race { … }` and `with_timeout` are testable without sleeping:

```blood
test "the faster replica responds first" {
    provide { std.tasks.Tasks.Deterministic } {
        let source = race {
            { std.tasks.sleep(std.time.millis(40))?; "primary" },
            { std.tasks.sleep(std.time.millis(10))?; "replica" },
        }
        assert source == "replica"
    }
}
```

## What to build *next* year, not now

- **Anything that depends on the language's API surface staying still.** Pre-alpha, no back-compat
  promise: expect to run `blood guide upgrading`, `blood rewrite` and `blood pkg update` often.
- **Production cryptography or TLS.** Explicitly unaudited.
- **Untrusted-input services that hash attacker-controlled keys with `Map`/`Set`.** They are unseeded;
  use `std.SecureMap`.
- **Cross-compiling to Linux from macOS** without a sysroot: the link failed here with
  `unable to find library -lgcc_s` and `cannot open crtendS.o`. Build on Linux or install a sysroot
  and point `BLOOD_CC` at a wrapper.
- **Windows builds** — experimental in 0.x, needs Clang 16+, `lld-link`, MSVC Build Tools and the SDK.
