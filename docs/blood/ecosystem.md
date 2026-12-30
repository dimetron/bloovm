# The Blood Ecosystem

Verified against `blood 0.0.26` installed at `~/.blood` on macOS 15 arm64.

## Toolchain

| Piece | Where / value |
|---|---|
| Version | `blood 0.0.26 (#26b18274, store vintage #33f2e756)` |
| Binaries | `~/.blood/bin/blood`, `~/.blood/bin/blood-dev` |
| Toolchains | `~/.blood/toolchains/v0.0.26/`, `default` symlink → `toolchains/v0.0.26` |
| Std lib store | `~/.blood/toolchains/v0.0.26/std-store/k2-std/<hash>/` (`sysroot.k2`, `std.catalog`, `std.names`, `std.paths`) |
| Compiler cache | `~/.cache/blood` (`k2-std`, `objs`, `v1`, `toolchain`, `plan.key`) |
| Skill | `~/.blood/toolchains/v0.0.26/share/skill/` (`SKILL.md`, `std.sig`, `pkg.sig`, `references/`, `examples/`) |
| Guides | `~/.blood/toolchains/v0.0.26/share/guide/*.md` + `blood guide <topic>` |
| Install | `~/.blood` via `install.sh` (SHA-256 verified); installs `blood` and the precompiled `std-store` **together** |

`blood update` upgrades in place; `blood toolchain list|install|default|use` manages versions; a project
can pin its own `toolchain` in `package.blood` / `workspace.blood` and the compiler downloads it.

Host requirements: **Clang 16+** (`$BLOOD_CC`), macOS 15+ arm64, Linux x86-64-v3, or Linux arm64
(built binaries need Armv8.2 dotprod; `BLOOD_CPU=generic` drops it). Verified here: Apple clang 21.0.0.

## The CLI surface

`blood --help` lists 13 verbs; `blood --help-all` adds `rewrite`, `load`, `cache`, `update`, `lsp`, `guide`.

| Verb | What it does |
|---|---|
| `new [PATH] [--name PKG] [--lib \| --workspace]` | Scaffold a package, library or workspace |
| `check [PATH\|SYM…]` | Typecheck + ownership; reuses prior results |
| `test [TARGET…]` | Run tests; `-k`, `--list`, `--seed`, `--seeds`, `--fuzz`, `--replay`, `--engine vm\|native`, `--timeout`, `--slowest`, `--trace`, `--show-output`, `--guard`, `--asan/--tsan/--ubsan`, `--all-reaching` |
| `build [ENTRY]` | Binary, dylib/cdylib/staticlib, IR, wasm; `-o`, `--dev`, `--release`, `--opt`, `--lto`, `--pgo`, `--target`, `--symbols`, `--export-rt`, `--emit-header` |
| `run [ENTRY \| FILE.blood] [-- ARGS…]` | Build and run |
| `lint [--fix] [--dead] [--entry NAME]` | Soundness, style and dead-code lints |
| `map [PATH\|GLOB…]` | Workspace tree, module deps, outlines; `--sig`, `--docs`, `--deps`, `--kind`, `--all` |
| `show [--sig\|--docs\|--callers\|--expanded] SYM…` | Inspect one symbol |
| `profile ENTRY` | `--lines`, `--callers`, `--alloc`, `--heap-live`, `--static`, `--asm`, `--prove`, `--compare`, `--against` |
| `bench [-k SUBSTR]` | Statistical benchmark harness + regression gate (`--save`, `--compare`, `--samples`, `--hw`) |
| `pkg add\|remove\|update\|lock\|fetch\|why\|info\|search` | Dependency management against the built-in first-party catalog |
| `toolchain install\|list\|default\|use` | Compiler version management |
| `guide [topic]` | Offline documentation: `std`, `language`, `ownership`, `effects`, `bytes`, `packages`, `concurrency`, `testing`, `ui`, `perf`, `ffi`, `style`, `naming`, `traps`, `upgrading` |

Global flags: `--db DIR`, `--store-branch NAME`, `--json`, `--color WHEN`, `--no-color`,
`--format=tty|compact|json`, `--frozen`, `--read-only-store`, `--self-profile[-json]`,
`--self-profile-trace FILE`, `--all-errors`.

### Measured timings (this machine, scratch package)

| Action | Wall clock |
|---|---|
| `blood test` (1 test, cold) | 2.05 s |
| `blood test` (re-run, cached) | sub-second (one test cached) |
| `blood build` → native binary | 0.90 s |
| `blood build --target wasm32-unknown-unknown` | passed; output `probe.wasm` = 2,815 bytes |
| `blood pkg lock` (8 deps) | passed: `pkg: 8 verified dependencies` |
| `blood check` / `blood lint` | passed; lint reported 2 `unwired_export` warnings |

Piped output is compact; `--json` gives machine-readable results.

## The store model

Blood is **store-backed**: sources and verdicts live in a store directory (default in the user cache,
`--db DIR` or `$BLOOD_DB` overrides). Verdicts auto-sync disk edits on the default branch unless
`--read-only-store`. Consequences:

- `blood check` / `blood test` / `blood build` preserve your files **byte for byte** — no generated
  files appear in the package.
- Incremental reuse is content-addressed, so a one-line edit re-checks only what it reaches.
- The store is what makes the "0.2 s to check one changed compiler function in 3.6M lines" claim
  possible — it is a verdict cache, not a compiler artefact cache.

## Package management and capabilities

```sh
blood pkg add csv                       # one of Blood's own packages
blood pkg add github:owner/repo@v1.0.0  # a Git tag or 40/64-hex SHA
blood pkg add ../local-lib              # a workspace member
blood pkg remove NAME [--test] [--dry-run]
blood pkg update [NAME] [--dry-run] [--offline]
blood pkg lock | fetch | why | info
blood pkg search [QUERY…]               # offline, built-in catalog, no workspace needed
```

Manifest (`package.blood`):

```blood
Package {
    name: "app"
    entry: "app.main"
    deps: [
        Dep { name: "regex", source: .Blood }
        Dep { name: "http", source: .Blood, caps: [.Clock, .Fs, .Net, .Process, .Random, .Scheduler] }
    ]
    test_deps: [Dep { name: "verify", source: .Blood }]
    grants: [
        Grant { via: ["http", "schedule"], caps: [.Clock] }
        Grant { via: ["http", "tls"], caps: [.Fs] }
        Grant { via: ["http", "tls.io"], caps: [.Fs, .Net] }
    ]
}
```

**Capabilities** are the spine of the ecosystem's security model:

- `caps` limits host access to `.Fs .Net .Process .Env .Stdio .Tty .Clock .Random .Db .Scheduler`,
  or `[]` for none. Omitted means all.
- A **direct** dep gets at most `Dep { caps }`, narrowed by its own `caps`.
- A **transitive** dep needing access requires a `Grant` whose `via` starts at your direct dep.
- **Downloaded packages are checked too** — `blood check` refuses functions needing ungranted access.
- `blood pkg add` prints the exact lines when approval is missing and modifies nothing.
- C code additionally needs `ffi`, `allow_ffi`, or `allow_callbacks`.
- Tests also carry `test_caps`; `std.perf.now_ns()` and `dbg` need no capability at all.
- `caps` bounds what a package may `provide`, what its `main`s may `need`, and what it grants to
  deps — but it does **not** limit caller-passed access: a function with `needs { std.sys.Env }` can
  read the environment even under `caps: []`.

This is the most distinctive piece of the ecosystem: a dependency graph where every edge states what
it may touch, enforced at compile time.

## Targets and build outputs

| Target | Verified status |
|---|---|
| Native macOS arm64 | ✅ built and ran |
| `aarch64-apple-darwin` | ✅ `ok: built probe.main -> probe-arm` |
| `wasm32-unknown-unknown` | ✅ built, 2,815 bytes for the hello package |
| `x86_64-unknown-linux-gnu` (cross from macOS) | ❌ needs a Linux sysroot — the linker reports `unable to find library -lgcc_s`, `cannot open crtendS.o`. The compiler prints the fix: set `BLOOD_CC` to a wrapper passing `--target=… --sysroot=<dir>` |
| `--emit exe\|dylib\|cdylib\|staticlib\|ir` | supported per `blood build -h` |
| `--export-rt` | host executable exporting the runtime for `--emit dylib` hot-reload images |

Windows is described as experimental in 0.x and needs Clang 16+, `lld-link`, MSVC C++ Build Tools and
the Windows SDK (the Windows guide is the reference).

Build knobs: `--opt 0|1|2|3|s|z`, `--lto off|thin|full`, `--pgo off|generate[=DIR]|use=PATH`,
`--asan/--tsan/--ubsan`, `--symbols`, `BLOOD_JOBS=N`.

## Tooling around the language

- **Language server**: `blood lsp`.
- **Editors**: VS Code, Zed, Neovim, Sublime Text (`editors/README.md` in the Blood repo).
- **`blood-dev`**: the internal/development binary used for compiler work (`gen-std-sig` etc.).
- **Debug build flag**: `--dev`; sanitizers `--asan`, `--tsan`, `--ubsan`; `--guard[=underflow]`.
- **Performance instruments in-code**: `std.perf.now_ns()`, `heap_allocs()`, `heap_bytes()`,
  `buffer_copies()`, and `@budget(max_heap_allocs: N)` / `@budget(max_steps: N)` /
  `@budget(max_buffer_copies: N)` enforced at runtime.
- **Benchmark protocol**: `pub fn bench_*(mut b: std.perf.Bencher) -> u64` — public, no `needs`,
  no `fails`, no `requires`, no type params.

## First-party apps in the repo

The repository ships working applications built with the same libraries: `apps/bgrep`, `apps/bfd`,
`apps/bjq` (a `jq`-style tool), plus `examples/` and `bench/wasm/`. The WebAssembly benchmark claims
25–27% smaller output than the Rust equivalent after gzip.

## Repository layout (upstream)

```
examples/     small programs
apps/         bgrep, bfd, bjq
std/          standard library
pkg/          first-party packages (119)
editors/      VS Code, Zed, Neovim, Sublime Text
compiler/     self-hosting compiler
bench/wasm/   WebAssembly benchmarks
skills/blood/ agent instructions (shipped in share/skill)
```

## Ecosystem state, honestly

| Signal | Reading |
|---|---|
| Age / stability | **Pre-alpha**, no back-compat before 1.0 — expect API churn every release (`blood guide upgrading`, `api-diff.txt`, `blood rewrite`, `blood pkg update`) |
| Contribution | Bug reports wanted; **outside pull requests not accepted** |
| License | MIT |
| Third-party deps | Vendored and noted (`THIRD-PARTY-NOTICES.md`, `UNICODE-LICENSE.txt`) |
| Telemetry | None: "Blood sends no usage data and never checks for updates by itself" |
| Third-party package registry | `blood pkg add github:owner/repo@tag` — Git-hosted, no central registry |
| Crypto/TLS | Unaudited, explicitly not for production |
| Ownership checker | Known gaps, documented in `SECURITY.md` |
