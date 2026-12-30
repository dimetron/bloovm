# bloovm

Docker and Kubernetes on a Mac, in sandboxes that are real Linux VMs. Each one has its own kernel, disk, Docker and
k3s cluster, and starts in about 3 seconds. There is a window and a command line, which do the same.

![The window: containers, pods and services by namespace, and their ports on this Mac](docs/img/bloovm.png)

- **Only what you use.** Docker and Kubernetes have a switch each, and are off in a new sandbox.
- **Ports by themselves.** What a container publishes answers on `localhost`. Services of Kubernetes get there with a click.
- **Your folders, only when needed.** `docker compose up` on the Mac shares the project folder under the same path.
- **Terminals inside**, with tabs, splits, a file tree, and previews of Markdown and HTML.
- **Your SSH agent and git settings**, if you turn them on. Private keys stay on the Mac.
- **`docker` and `kubectl` of the Mac** use a sandbox in one terminal, or in all of them.

![Terminals beside each other in one sandbox](docs/img/terminal.png)

> **Early software.** It is written in [Blood](docs/blood/README.md), a language before its first stable version. Read
> [the limits of the isolation](docs/bloovm.md#limits-of-the-isolation) before you run what you don't trust.

## Install

It needs macOS 27 on Apple silicon. To build it: Blood 0.0.26, Go, [Homebrew](https://brew.sh) and
[Task](https://taskfile.dev). `task` installs libkrun with Homebrew if it is missing.

```bash
git clone https://github.com/dimetron/bloovm.git && cd bloovm
task app                                  # build/bloovm.app; `task dmg` packs it for other Macs
build/bloovm.app/Contents/MacOS/bloovm app install
open -a bloovm
```

The window asks once to make the Linux image. This takes about ten minutes and downloads its packages.

## Use

```bash
build/bloovm create shop --cpus 4 --memory 4096
build/bloovm start shop
build/bloovm docker shop on
eval "$(build/bloovm env shop)"           # docker and kubectl of this terminal use the sandbox
docker run -d -p 8080:80 nginx:alpine && curl localhost:8080
build/bloovm k3s shop on && kubectl get nodes   # returns when the cluster is ready
build/bloovm forward shop my-service      # a service of Kubernetes on localhost
build/bloovm shell shop
build/bloovm help
```

[docs/bloovm.md](docs/bloovm.md) has the rest: every feature, how it works, and what the isolation does not cover.

## Develop

| Folder | What is in it |
|---|---|
| `app/` | The program: window, command line, supervisor and VM. Unit tests are beside the code, in `*_tests.blood`. |
| `guest/` | The Linux side: packages, services and the build of the image. |
| `pack/`, `art/` | What turns the program into an app, and its icon. |
| `test/` | Tests of the command line, and of real sandboxes. |
| `docs/` | The guide, and [notes on the Blood language](docs/blood/README.md). |

```bash
task build      # build/bloovm
task test       # types, units, command line and window: seconds, starts no VM
task live       # real sandboxes: minutes, needs the internet
task coverage   # both, and which functions they ran
```

The tests keep to folders of their own and leave your sandboxes alone. [AGENTS.md](AGENTS.md) has the rules of the code,
for people and for coding agents.

## Built on

[libkrun](https://github.com/containers/libkrun), [gvisor-tap-vsock](https://github.com/containers/gvisor-tap-vsock),
[Alpine Linux](https://alpinelinux.org), [Docker Engine](https://github.com/moby/moby) and [k3s](https://k3s.io). The app has
the licenses of the libraries inside it in `Contents/Resources/licenses`.

## License

[Apache License 2.0](LICENSE). The parts that the app is built on have their own.
