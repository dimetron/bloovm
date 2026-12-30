# Guide to bloovm

A macOS app that runs Docker and Kubernetes (k3s) in microVMs, written in Blood. Every sandbox is a Linux VM of
its own, with its own disk, Docker and cluster. It has a window and a command line, which do the same.

![The window](img/bloovm.png)

Needs a Mac with Apple silicon, Blood 0.0.26, Go (to build the network helper), Homebrew and Task.

The app has the libraries of Homebrew inside (`pack/pack-libs.sh`), so it needs only macOS 27 on Apple silicon. It is not
notarized: on another Mac, the first start needs Open Anyway in System Settings, Privacy & Security.

```bash
task build                       # installs libkrun and its kernel library when missing
build/bloovm image               # once: makes the Linux image in a VM, some minutes, as it has many tools
build/bloovm                     # the window
task app                         # packs build/bloovm.app
task dmg                         # packs build/bloovm.dmg, for other Macs too
```

```bash
build/bloovm create shop --cpus 4 --memory 4096
build/bloovm start shop
build/bloovm docker shop on       # Docker and k3s are off in a new sandbox
eval "$(build/bloovm env shop)"  # docker and kubectl of this terminal use the sandbox
docker run -d -p 8080:80 nginx:alpine && curl localhost:8080
build/bloovm k3s shop on && kubectl get nodes
build/bloovm shell shop
build/bloovm default shop         # docker and kubectl of this Mac use it in every terminal
build/bloovm stop shop
```

The app itself, with either `build/bloovm` or the program inside `bloovm.app`:

```bash
build/bloovm app status          # where it is, version, window, image, sandboxes
build/bloovm app open            # and: hide, quit. Sandboxes go on without the window
build/bloovm app install         # into /Applications, or --to FOLDER; replaces an older one
build/bloovm app uninstall       # sandboxes and image stay in ~/.bloovm
```

The disk of a sandbox stays when it stops. `remove` deletes it.

## In the window

- **Terminal** opens a shell of the sandbox inside the window. Each one is a row below its sandbox, with a cross to
  close it; `exit` closes it too. A program can name its
  terminal with the usual control codes (OSC 0 and 2), and so can you: `printf '\e]2;TITLE\a'`. That title stays until
  another one or an empty one comes. Without one, it is the command that runs or the folder. Cmd-C, Cmd-V and Cmd-F copy, paste and find.
- **Cmd-D** splits a terminal to the right, **Cmd-Shift-D** down, as often as there is room. A click chooses a pane;
  `exit` or Close ends it and its neighbor gets the room. The row in the tree shows how many panes it has, and its
  cross closes all of them.
- **Files**, at the right of a terminal, shows the git repository that the terminal is in, or else its folder, and
  follows its `cd`. Colors and letters are git's: M changed, A added, U new to git, D deleted, C in conflict. A click
  opens a folder, or a file in `$EDITOR` (vi) in a terminal of its own. A right click, or the + for the top folder, has
  New File, New Folder, Paste Path in Terminal, Copy Path, Rename and Delete. It reads again every 3 seconds. A folder
  shows its first 500 entries.
- **A paste** of more than one line asks first: Return pastes, Esc doesn't.
- **The status bar** has the CPU load, memory and disk of the sandbox, also below its terminals.
- **Settings** stay at the bottom while the rest scrolls. The layout follows the width: one to four columns.
- **Two switches** turn Docker and Kubernetes on and off. Both are off in a new sandbox, and each stays as you leave it,
  also after a restart. k3s doesn't need Docker. Turning Docker off stops its containers; those with a restart policy
  come back with it. On the command line: `bloovm docker NAME on|off` and `bloovm k3s NAME on|off`.
- **Containers** lists each one with its state and a link to its port on this Mac. **Kubernetes** sums up the pods and
  the CPU, memory and disk they request, and lists the namespaces. A click opens one, with its pods and services, and Find searches
  in all of them. A green dot: something in it is on this Mac. Amber: pods that are not running, first in the list. Disk is storage inside containers plus
  volume claims. `bloovm status` lists all pods.
- **Make default**, under Settings, makes the sandbox what `docker` and `kubectl` use in every terminal, as
  the context `bloovm-NAME`. kubectl takes part if k3s is on. A restart keeps the context right, and removing the
  sandbox brings back the contexts from before. The first time, `~/.kube/config` is copied to
  `~/.kube/config.before-bloovm`. `DOCKER_HOST` and `KUBECONFIG` of a terminal still go first, which is what
  **Copy shell setup** uses.
- **Closing the window** leaves its icon in the menu bar, with the number of running sandboxes beside it. Its menu
  starts and stops them, and opens a terminal or the window. Quit is there and on Cmd-Q.

![A terminal](img/terminal.png)

## Tools in a sandbox

A terminal runs zsh with Oh My Zsh, completions, suggestions and the Starship prompt. Your own `~/.zshrc` comes after
`/etc/zsh/zshrc`. The tools are in `guest/apk.list`, such as git, fzf, jq, k9s, helm, nmap, mtr, tcpdump and tshark.
`guest/build-image.sh` adds arkade, oc and two coding agents, `claude` and `pi`. Tailscale is there but off:
`rc-service tailscale start`, then `tailscale up`.

`arkade get NAME` and `apk add NAME` install more in one sandbox. For all new ones, add a line to `guest/apk.list`, then
`task app`, `build/bloovm image` and a new sandbox. An existing sandbox keeps the tools it was made with.

## How it works

| Part | What it does |
|---|---|
| `bloovm` | The window or one command. It reads what the supervisor wrote, so it never waits for a guest. |
| `bloovm shell NAME` | One terminal, also those inside the window: it runs this in a pseudo-terminal. |
| `bloovm _preview` | Fetches a page and its pictures for the window. |
| `bloovm _files`, `_file` | Lists the open folders of a sandbox for the window, and changes a file in it. |
| `bloovm _run NAME` | Supervisor: one per running sandbox. Starts the three below, watches the guest, opens ports. |
| `bloovm _door NAME` | The Docker socket on the Mac. It shares the folders that a new container mounts, then passes the request on. |
| `bloovm _vm NAME` | The VM: libkrun on Hypervisor.framework, called from Blood. |
| `gvproxy` | The network of the guest, in user mode. No root and no network extension. |

- **Guest:** Alpine Linux 3.25 with its own kernel. The kernel of libkrun lacks what kube-proxy and flannel need.
- **Kubernetes** is k3s 1.37 from its makers, not from Alpine. `guest/build-image.sh` has its version and checksum.
- **One containerd** serves Docker and k3s, so an image that Docker built runs as a pod without a registry.
- **Folders of the Mac** come by themselves: when `docker` or `docker-compose` on the Mac makes a container that mounts
  one, the sandbox gets it under the same path, up to 12 of them. If a Compose project has the folder inside it, the
  whole project folder is shared. By hand: `bloovm share NAME FOLDER` and `bloovm unshare NAME FOLDER`;
  `bloovm status NAME` lists them. A container made before its folder was shared needs
  `docker-compose up -d --force-recreate`.
- **SSH and git** of the Mac: a switch on the page of a sandbox, or `bloovm identity NAME on`. ssh and git inside then
  use your SSH agent, `~/.ssh/config`, `known_hosts` and the plain settings of git, and can sign commits with SSH keys.
  Private keys, passwords and credential helpers stay on the Mac. Keys must be in the agent (`ssh-add -l`).
- **Your Mac** is `host.docker.internal` in the shell, in containers of every network and in pods, also for services
  that listen on `127.0.0.1` only.
- **Pages:** a click on a Markdown or HTML file in the tree shows it with its pictures. Edit, Reload and Close are above
  it, and Esc closes it. Scripts do not run and nothing is loaded from the network.
- **Services of Kubernetes** are listed by namespace. Forward puts one on localhost of this Mac, with its own port
  if that is free, or 8080 for 80; the cross takes it away. On the command line: `bloovm forward NAME shop/web:80 [PORT|off]`.
  They come back after a restart.
- **A port that is not on the Mac** says why: the program that has it, or that macOS reserves it, which it does for all
  below 1024 on `127.0.0.1`. For a service, Forward takes another port.
- **Copy and paste by programs** (OSC 52, as vim and tmux do it) works right after a key or click of yours in that
  terminal. To read your clipboard, a program needs your click on Allow once.
- **Ports** that Docker publishes, on all addresses or on `127.0.0.1` only, and those of LoadBalancer services, open on `127.0.0.1` of the Mac within
  seconds. A port that is taken shows as such.
- **State** is in `~/.bloovm`, or in `BLOOVM_HOME`.

## Limits of the isolation

- The guest reaches the internet and, through the gateway, services that listen on this Mac
  (`host.docker.internal`). It is a sandbox for the kernel and the files, not for the network.
- Only shared folders of the Mac are visible in a guest, but it can read and change everything in those, also an
  `.env` file. The home folder as a whole, its hidden folders, the Library and `~/.bloovm` are refused. Only requests
  from the Mac share a folder: nothing inside the guest can ask for one.
- With the switch for SSH and git on, every program in the sandbox can log in and sign with the keys of your agent,
  until you turn it off. It can't copy them.
- The Docker of a sandbox answers only to the Mac, and the API of `gvproxy` refuses the guest.
- A sandbox of 3 GB with k3s and a few containers took 1.7 to 2.6 GB of the Mac in the tests.

## Tests

| Command | What it tests |
|---|---|
| `task test` | Types, units, and the command line and window without a VM. Seconds. |
| `task live` | The packed app with real sandboxes: Docker, k3s, ports, crashes, the window, `app` commands. Minutes, needs the internet. |
| `task coverage` | Both scripts with a program that counts what it executes; the report is `build/coverage/report.txt`. |

`task watch` in a second terminal follows a run (`build/progress.log`).

The tests use folders of their own, not your sandboxes. `task live` shows the window for a moment.
