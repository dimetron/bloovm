# The Blood Language

`blood 0.0.26` — verified against the installed toolchain skill and by compiling code locally.

## 1. Shape of the language

| Property | Blood |
|---|---|
| Compilation | LLVM backend (native), plus WebAssembly |
| Memory | Compile-time ownership, **no GC**, **no lifetime parameters** |
| Buffers | Zero-RC: `buf<T>` is 24 bytes `{ ptr, len, cap }`; `str` is 24 bytes with ≤ 23 bytes stored inline |
| Concurrency | Structured: `scope`, `fork`, `all`, `race`, `with_timeout`; linear `Task`/`Channel`/`Mutex` |
| Effects | `needs { services }` and `fails { errors }` are in the signature |
| Generics | `<T>`, `<T: ?Discard>` for linear, `T: Show + Eq` style bounds |
| Modules | `namespace a.b.c` per file — **there are no imports**; a qualified path names a definition |
| Codegen | `@derive(...)` for JSON, CLI, HTTP APIs and clients, SQL rows, C/Metal/WGSL/HLSL/Swift headers, `abi.C` |
| Testing | `test "…" { … }` blocks, property tests with shrinking, model checking via `pkg/verify` |

### Files, namespaces, visibility

```blood
namespace shop.cart

/// A line item.
pub struct Line {
    sku: str
    qty: u64 = 1
}

@derive(Copy, Eq)
pub enum Status {
    Open
    Paid { at: u64 }
}

const MAX_LINES: u64 = 100

pub fn add(a: u64, b: u64) -> u64 { a + b }

/// A companion function whose first parameter is the type is a method: `l.total()`.
pub fn Line.total(l: Line) -> u64 { l.qty * 3 }
```

- `//` comments only — `/* */` is refused by the parser.
- `///` above a definition is its doc comment.
- Write `pub` on anything another file uses, `priv` on hidden items (bare items currently still
  parse as public, but the planned rule makes them package-private, so don't leave new helpers bare).
- Struct fields declare defaults and may be omitted; `..old` copies the rest.
- Constructors are `T.new`, `T.with_capacity(n)`, `T.from_*`; resources open with `T.open`.

## 2. Ownership without lifetime syntax

Words: an **owner** frees (`.clone()` duplicates, `.to_owned()` adopts a view, a slice uses
`.to_vec()`); a **view** is a read-only borrow; a **holder** stores a view.

Call-site conventions — the parameter, not the caller's variable, states the access:

| Param | Meaning |
|---|---|
| `x: T` | read borrow |
| `mut x: T` | exclusive borrow; call site must write `f(mut x)` |
| `move x: T` | takes ownership; call site writes `f(move x)` |

Dot calls supply the receiver's `mut` automatically, so `v.push(x)` needs nothing extra.

Ownership discipline:

- `@derive(Copy)` types copy bitwise; `linear struct`/`linear enum` **must be consumed exactly once**;
  everything else is affine (move or `.clone()`).
- `let x: u64 = 0` is already mutable — `let mut` is rejected as old syntax.
- A local's last use moves it for free. Copy only when you actually need two owners.
- A live view blocks writes to the place it borrows, but sibling fields stay writable.
- `move s` is unusable until reassigned (`use_after_move`).
- Arena slices cannot escape their `provide { std.mem.Arena } { … }` block (`region_escape_return`).
- A recursive enum cell is uniquely owned; `.clone()` is stackless.
- Sharing goes through atomic RC types: `Shared<T>`, `Channel<T>`, `Sink<T>`, `std.sys.Waker`.
  `Shared<T>` is linear — release it with `release*`.
- Linear collections: `Vec.new_linear<T>()`, `push_linear`/`pop_linear`, `drain_with`.

## 3. Control flow

`if` is an expression. `for` can carry an `else` for the no-match path. `loop` carries typed state
through `continue(…)`:

```blood
fn sum_to(n: u64) -> u64 {
    loop (i: u64 = 0, acc: u64 = 0) {
        if i > n { break acc }
        continue(i + 1, acc + i)
    }
}
```

An infinite loop with no `break` or `return` is refused (`infinite_loop_without_type`).
Bare `return` and `break` yield `()`.

Pattern matching carries the two shape rules that catch newcomers:

- **Rule P** — tuple variants: `Shape.Pt(3, 4)` / `.Pt(3, 4)`; match as `.Pt(x, y)`.
- **Rule P′** — a single *named* field takes position 0: write `.Some(x)`, `.Ok(x)`, `.Err(e)`,
  `.Tick(n)`. The named form `Option.Some { value: x }` still compiles.
- Multi-field named variants keep braces: `.Note { tag: "ok", score: 1 }`.
- Bare `Some(x)`/`None` are refused in expressions (`unbound_name`) — prefix `.` or the enum name.
- `if x is .Some(v)`, `let .Some(v) = x else { return }`, and guards (`pat if cond => …`) all work.
- Guards must be pure and read-only, else `invalid_pattern_guard`.

## 4. Closures

Canonical form (`v0.0.17`+): brace closures and arrow types.

```blood
xs.filter { x => x.ok }
fn apply(f: u64 -> u64) -> u64 { f(1) }
ensures { r => r > 0 }
```

A zero-argument trailing closure is `retry() { … }` or `{ => … }`. In `if`, `while`, `for` and `match`
headers the callback must be parenthesized: `if f({ x => … }) { … }`.

Storage distinction: a parameter written `T -> R` can only be called or passed on; to store or return
it, declare `fn(T) -> R` — and then callers may pass only functions and closures with **no captures,
no `needs`, no `fails`**. Capturing closures go straight into calls.

## 5. Effects: `needs` and `fails`

```blood
fn f(x: T) -> U needs { S } fails { E }
```

Return type first; `needs` and `fails` after. Tests infer their `fails` row.

- `needs { … }` names services/bundles the body uses — never a layer, value or function.
- `fails { … }` names error types (must satisfy `Discard`, else `invalid_error_type`);
  raising an unlisted failure is `unhandled_failure`.
- `?` propagates a failure, `??` supplies a default, `try { … } catch { … }` handles locally.
- A `catch` must cover every failure the body can raise, or end with `_ => ?` / `_ => v`.
- `main` may declare `fails { … }`; an uncaught failure prints `blood failure: <Type>` and exits 1.
- An explicit `pub fn main() -> u8` gives you the exit status.
- Prefer naming expected errors and re-propagating the rest with `_ => ?` — catch-alls that swallow
  failures trip the `SilentCatch`/`EmptyCatchSwallow` lints.

### Services, layers, `provide`

```blood
test "fixed clock starts at zero" {
    provide { std.sys.Clock.Fixed } {
        assert std.sys.Clock.now() == 0
    }
}
```

- `provide { L } { … }` wires a layer for a service. Single-service layers are written bare;
  reserve `Service = Layer` for disambiguating multi-service cases.
- `provide { std.sys.Host }` is a bundle (roots only, lazy) covering Fs, Clock, Process, Net, Unix,
  Dns, Poll, Signals, Env, Stdio, Tty, Random and TlsRoots — but not `std.os.Libc` or `std.tasks.*`.
- Layers compose: `provide { S.Live, S.Auth, S.Log }` stacks middleware with no nested blocks;
  the compiler sorts dependencies and drops stateful layers in reverse construction order.
- Forwarding layers delegate omitted ops: `layer S.Wrap: S needs { S } { fn op(…) { … } .. }`.
- A service may name a default layer, so `main` with `needs { Greeter }` needs no `provide`.
- Host-layer auto-wiring applies only to a parameterless top-level `main` in a root package.

## 6. Concurrency

Task code `needs { std.tasks.Tasks }`. Provide `std.tasks.PoolTasks` (OS threads; inline when
`width() == 1` on wasm32). `main` omits `Tasks` from `needs`.

- `scope { … }` joins every task before it returns; `scope(max_concurrency = N)` takes an integer literal.
- `fork { expr }` yields a linear `Task<T,E>`; `Task.join(move t) -> Result<T,E>`, `join_ok`, `cancel`, `is_finished`.
- `all { a(), b() }` — a failure cancels and joins siblings, then propagates.
- `race { a(), b() }` — first result wins, siblings cancelled and joined; `race_ok` waits for first success.
- `with_timeout(d) { … }` cancels and joins, failing `std.tasks.Timeout`.
- `CancelToken` / `CancelSource` wake `sleep`, `Channel.recv`/`send` and socket waits.
- Parallel CPU work: `par_map` (order-preserving), `par_for`, `par_map_dynamic` (work-stealing),
  `par_for_chunks_mut` (disjoint `mut` slices).
- Sync primitives: `std.sync.Atomic<T>`, `Mutex<T>` (linear, zero-heap), `Shared<T>` (linear atomic RC),
  `Channel<T>` (linear MPMC FIFO), `Sink<T>`, `WaitFlag`.
- On wasm, tasks run in turn: a blocking `Channel.recv` that needs a later task never returns —
  use `recv_timeout`.
- `--engine vm` runs tasks on fibers with virtual time (`std.tasks.sleep` waits in virtual time,
  `SimClock` moves `std.sys.Clock` with it).

## 7. Testing

```blood
test "greets" { assert greet("blood") == "hello, blood" }

test "all rows fit on the pages" (seed: u64, mut random: std.Tape) {
    let rows = random.pick(1000)
    assert page_count(rows) * 25 >= rows
}
```

Measured output from that property test in a scratch package:

```
probe.all rows fit on the pages (depth 0, Direct) vm
  fail cases=1 seed=0: assertion_failed: 525 < 535
  shrink: 14/192 probes
  reduced: bt1_31_probe.all rows fit on the pages_0_1
  rerun: blood test --replay 'bt1_31_probe.all rows fit on the pages_0_1' --engine vm
```

The generator found 535, then **shrank it to 1** — the smallest failing input.

Testing vocabulary:

- Attributes: `@tag("slow")`, `@skip("why")`, `@timeout(ms: 500)`, `@target(os: "macos")`.
- `(seed: u64)` runs seeds 0–7; `(seed: u64, mut t: std.Tape)` draws from `t`.
- Flags: `-k TEXT`, `--list`, `--tag`, `--seeds START:COUNT`, `--seed S`, `--fuzz N|Ns`,
  `--replay TOKEN`, `--engine vm|native`, `--timeout SEC`, `--trace`, `--show-output`,
  `--slowest N`, `--guard[=underflow]`, `--release`.
- Test layers: `std.r#test.TempDir` (linear), `provide { std.sys.MemFs }`,
  `std.sys.Clock.Test` / `.Fixed`, `Env.Test`, `Stdio.Capture`, `Random.Fixed`, `Fs.Empty`.
- `blood test` exits `2` on zero matches.
- Model checking, property tests and simulation live in `pkg/verify` (190 public definitions).
- `dbg(expr)` returns the value and prints to stderr; stripped in release builds and on Wasm, and
  banned in external dependencies (`dbg_in_external`).

## 8. Contracts and refinement

- `type Percent = u64 where self <= 100` — traps at the constructor; the checker proves literals
  and path-guarded values, and `Percent.check(n)` answers an `Option`.
- `requires cond` / `ensures { r => cond }` are runtime contracts on free functions — not a general
  proof system. They also feed the bounds prover so redundant checks vanish from the body.
- `@overflow(wrap)` opts a scope into wrapping arithmetic; checked arithmetic is the default in both
  dev and release.
- `@budget(max_heap_allocs: 0)` enforces an allocation budget at runtime.

## 9. Syntax laws worth memorizing

| Write | Not |
|---|---|
| `pub` / `priv` | bare new items |
| `@derive(Copy)` / `linear struct` | `copy struct` |
| `let i: u64 = 0`; `i += 1` | `let mut` |
| `loop (i: u64 = 0) { … continue(i + 1) }` | `recur(…)` |
| `provide { std.mem.Arena } { … }` | `region { … }` |
| `s.len()`, `v.len()`, `m.len()` | `s.len` |
| `get_view` / `get_cloned` | `v.get(i)?` |
| `dbg(expr)` | ad-hoc prints |
| `std.sys.Stdio.write_out(s)?` | `std.os.print` |
| `pub fn main() -> u8` for an exit status | `std.os.exit(1)` |
| `std.os.args()[0]` is the first argument | `[1]` |
| `.Some(x)`, `.None`, `.Ok(x)`, `.Err(e)` | `Option.Some { value: x }` |
| `f(mut x)`, `f(move x)` | `f(x)` for `mut`/`move` |
| `fn f(x: T) -> U needs { S } fails { E }` | `needs`/`fails` before `-> U` |
| `if x is .Some(v)` | a 2-arm `match` returning `bool` |
| `std.u64.MAX`, `fail .BadInput` | `u64::MAX`, `fail MyError.BadInput` |
| `'\n'`, `x + 1`, `[]`, `Map.new()` | `10u8`, `Vec.new<T>()` |
| `x.to_u64()`, `"hi $name (${a + 1})"` | `as`, `"$u.age"` |
| `for i in 0..n`, `1..=n` | typed binder / range pattern |
| `xs.filter { x => x.ok }`, `A -> B` | `\|x\|`, `\|A\| -> B` |

## 10. Known gaps and sharp edges

- The ownership checker has **known gaps** (see the project's `SECURITY.md`).
- Crypto and TLS are **unaudited**.
- `Map`/`Set`/`OrderedMap` are unseeded — not HashDoS-safe. Use `std.SecureMap` for untrusted keys.
- No guaranteed tail-call elimination: recursion in tail position can overflow the stack. Use a
  stateful `loop` when bounded stack is required.
- `std.sys.Net.send` on a non-blocking socket can send part of the buffer and then fail
  `WouldBlock`; use `send_from(fd, tx, from) -> u64` to learn how much went out.
- `match` copies enum payloads — use a flat non-`Copy` struct or `std.crypto.Secret` when you need
  `volatile_zero`.
- Stored closures cannot capture; `layer` cannot capture a `mut` borrow.
- `defer` runs on structured exits, not traps.
- `callee_facts` errors cascade — fix the first fault, not its echoes.
- `blood test` exits `2` on zero matches.
- The compiler refuses `blood test <file>` style targets that aren't tests: `refused svc: unknown test target`.

## 11. Workflow

- **Inner loop:** edit, then `blood test` — it selects the affected tests and what they reach.
  `blood check` and `blood lint` are the finish gates, plus `blood build` for binaries.
- `blood check`, `blood test` (without `--update`) and `blood build` preserve files byte-for-byte.
- `blood map --sig 'std.json.*'` lists signatures in a namespace; `blood show --docs SYM` prints one
  definition; `blood lint --fix` applies fixes.
- Diagnostics carry codes: `type_mismatch`, `unhandled_failure`, `service_wiring`, `unbound_name`,
  `old_syntax`, `duplicate_definition`, `syntax_error`, `moved_read_param`, `region_escape_return`.
- `blood --json` makes check/test/build/lint output machine-readable.
