---
name: bloovm-guest
description: Change the Linux side of bloovm. Use for guest/ (packages, services, kernel, image build), the network and port forwarding, vsock, libkrun settings in krun.blood, or a sandbox that doesn't boot.
---

# The guest and its VM

## Change it

1. Edit `guest/`. `build-image.sh` runs once in the builder VM; `overlay/` is copied over the root of the guest.
2. `task build`, which copies `guest/` beside the program.
3. Make a **new image and a new sandbox** in a `BLOOVM_HOME` of your own: `bloovm image`, then `create`, `start`.
   A sandbox keeps the disk and kernel it was created with, so an old one shows only changes of `/usr/local/sbin`
   and `bloovm-setup`, which each start brings up to date (`bloovm-mounts`).
4. `bloovm exec NAME -- COMMAND` to look inside. Done when `task live` passes.

## Why it is built this way

Each of these was tried the other way and failed.

- **Kernel: `linux-virt` of Alpine**, passed with `krun_set_kernel`. The one of libkrunfw lacks the xtables, numgen
  and vxlan parts that kube-proxy and flannel need. libkrunfw serves only the short-lived builder VM.
- **Docker over TCP through gvproxy**, not vsock: `docker run -i` closes one direction and still reads, but the vsock
  proxy of libkrun then closes both. Commands and shells do use vsock, and mark their end in the stream.
- **One containerd for Docker and k3s**, both in the namespace `k8s.io`, so that built images run as pods.
- **Docker and k3s are off in the image**, and `bloovm-docker` and `bloovm-k3s` put them in the runlevel `default`, which
  is what remembers the choice. containerd always runs. A sandbox from an older image has Docker on.
- **Folders: 12 virtio-fs devices, each a symlink `slots/N/.`**, as libkrun takes no device after the start. It opens
  the path again at each mount, so turn the link and then mount. Without the `/.` it refuses the link and panics.
- **Only `containers/create` from the Mac shares a folder.** What Docker answers about an existing container comes from
  the guest, which must not choose folders.
- **The SSH agent is vsock port 1026, outward**, to the link `agent.sock`. A connection without the link hangs, so
  `bloovm-ssh-agent` looks for `/run/bloovm/you/agent` first.
- **ssh takes settings only from files of root**, so the Mac writes the owner in libkrun's attribute
  `user.containers.override_stat`.
- **Ports on 127.0.0.1 of the guest** go through one DNAT rule for the gateway (`bloovm-ports`).
- **`k3s: ready` waits for the default service account**, as pods can't be made before it exists.
- **Boot is probed with a small question each second**: what is sent before the agent listens is lost.

## Old guests

A sandbox keeps the guest it was made from, so the Mac's side must work with older scripts. Send
what is new as a command from the Mac: `LOOK` and `claim_tty` in `model.blood` do.

- **The builder VM pins names in `/etc/hosts`**: curl, git and Go ask name servers themselves, which gets no answer
  through libkrun's own network. A new download host needs a place in that list. Only IPv4 has a route.

## Fixed numbers

Guest `192.168.127.2`, gateway `.1`, the Mac `.254` (`host.docker.internal`). vsock 1024 runs commands, 1025 is the
shell. Docker listens on 2375 for the gateway only. The path of a Unix socket has 104 bytes at most, so keep
`BLOOVM_HOME` short.

## It doesn't boot

Read `console.log`, then `vm.log` in the folder of the sandbox. An empty `console.log` means libkrun refused before
Linux: check that the program is signed with `pack/entitlements.plist` (`codesign -d --entitlements - build/bloovm`).
