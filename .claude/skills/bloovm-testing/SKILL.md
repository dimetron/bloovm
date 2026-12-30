---
name: bloovm-testing
description: Test bloovm. Use to prove a change to app/ or guest/ works, to add a test, to raise or read coverage, to diagnose a failing test/live.sh, or to look at and click in the window without a screen.
---

# Testing bloovm

## Pick the smallest loop that can go red

| Changed | Loop | Takes |
|---|---|---|
| Logic in `model.blood`, parsing, state files | `cd app && blood test` | seconds |
| Commands, messages, a view of the window | `task build && test/cli.sh` | seconds, no VM |
| Supervisor, VM, guest, ports, `app` commands | `task live` | minutes, real VMs, internet |
| Before you call `app/` or `guest/` done | `task coverage` | minutes: all of the above, counted |

Make the test red first: a check that passes against the old program proves nothing.

## Add a test

- **Unit** (`app/*_tests.blood`, same namespace as the code): `provide { std.sys.MemFs, std.sys.Env.Test }` gives a
  disk in memory; set `BLOOVM_HOME` through `std.sys.Env.TestControl.set`. `app/host_tests.blood` is the model.
- **`test/cli.sh`**: `says STATUS TEXT ARGS...`. It fakes an image from tiny files, which is enough for all that
  doesn't boot. Write `state.json` by hand to reach a state that is hard to cause.
- **`test/live.sh`**: `check NAME COMMAND...`; `within SECONDS` for what takes time. Give a wait a limit, so that a
  hang is a failure.

## See and drive the window

```bash
BLOOVM_HOME=/tmp/x build/bloovm _shot out.png NAME click:X,Y type:TEXT key:13 size:W,H pick:stop,NAME right:X,Y paste:FILE wait:MS
```

`key:13` is Return, `key:100,1` Cmd-D (add 1 Cmd, 2 Shift, 4 Option, 8 Control). `pick` does what an entry of the menu bar does, `paste` puts the text of a file in the terminal as Cmd-V would. The files beside a terminal start hidden here: `click:796,25` shows them. It draws off screen, takes events the way of real ones, and saves a picture. Look at the picture. `X,Y` are points of
the 980 x 720 window; the picture has two pixels per point, so halve what you measure in it. A click that does
nothing usually missed: buttons move when a card above them changes its height.

`SHOTS=folder test/cli.sh` keeps a picture of every state.

## Read the coverage

`task coverage` builds the program with LLVM counters, runs `cli.sh` and `live.sh` with it, and writes
`build/coverage/report.txt`. `BLOOVM_PASTEBOARD=ruler` keeps tests off the person's clipboard. `_shot` shows no web view; `bloovm _web FOLDER FILE` draws a fetched page. `test/coverage.sh cli` leaves the VMs out. Unit tests are not in these numbers: Blood
0.0.26 can't count them.

- **functions** is the number to work on, and the run fails below the minimum in `Taskfile.yml`. Go through
  "never ran" and give each entry a test or a reason.
- **blocks** stays low by nature: most blocks are failure paths that the compiler makes for every call.

These have no automatic test because they would disturb the person at the Mac. Say so when you change them:
`host.copy` and `host.pasted` (clipboard), a click on a link in a terminal (opens the browser), and the menu of `tray.m`
itself.

## When `live.sh` fails

The folder is kept. In `$BLOOVM_TEST_HOME/vms/NAME/`: `console.log` is Linux, `vm.log` libkrun, `network.log`
gvproxy, `supervisor.log` bloovm, `state.json` and `facts` what the window sees. Check for processes that an aborted
run left (`pgrep -fl bloovm`) before you believe a second failure.
