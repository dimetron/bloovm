# Notes on the Blood language

[bloovm](../../README.md) is written in Blood. These are the research notes and reference docs for the **Blood** programming language (`blood 0.0.26`), compiled from
the installed toolchain at `~/.blood/toolchains/v0.0.26` and from experiments run locally.

> **Status: pre-alpha.** Blood is early and changes with no backward-compatibility promise before 1.0.
> The ownership checker has known gaps; `std.crypto`, BLAKE3 in `std.hash`, `bls`, `kzg`, `merkle`,
> `secp256k1`, `tls` and packages built on them (such as `jwt`) are **unaudited — do not use in production.**

## Contents

| Doc | What it answers |
|---|---|
| [language.md](language.md) | What the language is: ownership, effects, concurrency, derives, syntax laws |
| [libraries.md](libraries.md) | What ships in `std` and in the 119 first-party packages |
| [ecosystem.md](ecosystem.md) | CLI, package store, capabilities, targets, editors, tooling |
| [what-you-can-build.md](what-you-can-build.md) | Concrete project shapes, with code that compiles today |
| [research-report.md](research-report.md) | The findings: evidence, measurements, gaps, verdict |

## The 60-second version

Blood is a general-purpose, native-compiling language (LLVM backend, plus WebAssembly) built around five
ideas that differ from mainstream languages:

1. **Zero-RC ownership.** No garbage collector, no lifetime parameters. One owner per heap buffer; `24`-byte
   `buf<T>` and `str` (≤ 23 bytes stored inline). Borrows are the default, `mut` is exclusive, `move` transfers.
2. **Effects in the signature.** `fn f(x: T) -> U needs { S } fails { E }` — the services a function touches and
   the errors it can raise are part of its type. Tests swap services out with `provide { std.sys.MemFs } { … }`.
3. **Structured concurrency.** `scope`, `fork`, `all`, `race`, `with_timeout` — a scope joins every task before it
   returns. Task, channel and mutex types are `linear`, so the compiler rejects leaks.
4. **Compile-time code generation.** `@derive(std.Json)`, `@derive(sql.Row)`, `@derive(http.Api)`, `@derive(abi.C)`
   generate serializers, routers, clients, row mappers and C headers from one struct or service declaration.
5. **Incremental everything.** `blood check` and `blood test` reuse prior results from a disk store keyed by
   content; the compiler claims ~0.2 s to check a one-line change in its own 3.6M-line codebase.

The library story is unusually broad for a pre-alpha language: `std` plus 119 first-party packages cover HTTP,
gRPC, SQL (with a SQLite implementation written in Blood), Arrow/Parquet, images, audio, a GPU-backed native
UI kit, a terminal UI, a Lua interpreter, Git object reading, model checking, and more.

## Quickstart (verified on macOS 15 arm64, Apple clang 21)

```sh
export PATH="$HOME/.blood/bin:$PATH"
blood new hello && cd hello
blood test          # ok … passed=1
blood run           # hello from hello
```

## Where the skill lives

The Blood skill is shipped *inside the toolchain*, not in `~/.claude/skills`:

```
~/.blood/toolchains/v0.0.26/share/skill/
├── SKILL.md                 main agent guide
├── std.sig                  6,714 public std definitions, one line each
├── pkg.sig                  19,249 public first-party definitions
├── references/{language,packages,errors,traps}.md
└── examples/*.blood
```

plus topic guides under `share/guide/` and the offline command `blood guide <topic>`.
