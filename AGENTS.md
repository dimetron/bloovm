# bloovm

A macOS app written in Blood that runs Docker and k3s in microVMs. What it does and which process does what:
`docs/bloovm.md`. `app/` is the program, `guest/` the Linux side, `pack/` what turns the program into an app,
`docs/blood/` research notes on the language.

## Where to read first

- Writing or fixing `.blood` code: `~/.blood/default/share/skill/SKILL.md`, then the guide it names. Your
  knowledge of Blood is thin and it changes between versions, so look signatures up in `std.sig` and `pkg.sig`
  beside it, or with `blood show NAME`.
- Proving a change works, a failing test, coverage, seeing the window: skill `bloovm-testing`.
- Changing `guest/`, the kernel, networking, ports, vsock or `krun.blood`: skill `bloovm-guest`.

## Rules of the code

- **The window never waits for a guest.** It reads the files that supervisors write and starts processes for
  everything slow. Keep `window.blood` that way.
- **A lock, held by the process, is the truth about what runs.** PIDs and state files go stale after a crash.
  Check a PID's command line before you signal it.
- **Pure logic goes to `model.blood`**, where a unit test needs no fakes. Effects go to `host.blood`.
- **Every request to the Mac from inside a guest is hostile.** The API of gvproxy has a token for this reason, and
  the Docker port accepts the gateway only.
- **What a guest prints is hostile too.** Only a key or click of the person reaches the clipboard and the browser
  (`by_person` and `is_recent` in `terms.blood`).
- **Pages of a guest run no script and reach no network** (`web.m`). If the rules for that can't be set, show nothing.
- The app icon is drawn by `art/icon.py`; `task icon` makes the `.icns`. The menu bar is `tray.m`.
- Messages to people are whole sentences that name the next command.

## Traps of Blood met here

- `list | grep -q` in a test script fails under `pipefail`, as the reader hangs up: use `<<<"$(...)"`.
- A failed build leaves the old `build/bloovm`. Look for `ok: built` before you believe what the program shows.
- `ui.kit` paints its primary buttons and switches red: use `main_button` of `window.blood`.
- `ui.kit.empty_state` prints its symbol as plain text: pass `""`.
- `ui.app` drops its model, so linear values such as the shells live beside it (`bloovm.terms.Live`).

## Safety on the developer's Mac

- Run tests with a `BLOOVM_HOME` of their own. `~/.bloovm` holds the person's sandboxes.
- Set `DOCKER_HOST` and `KUBECONFIG` before any `docker` or `kubectl`: without them these talk to the person's own
  cluster.
- Stop only processes that you started, by PID.

## Done means

`task test` passes, and `task coverage` too when `app/` or `guest/` changed. `docs/bloovm.md` and the text of
`bloovm help` match what the program does.
