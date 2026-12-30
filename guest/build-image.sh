#!/bin/sh
# Runs as the only program of a throwaway libkrun VM (Alpine minirootfs over virtio-fs).
# Makes the root disk of all sandboxes on /dev/vda, and leaves the kernel in /out.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin

echo "bloovm: tools"
apk add --quiet --no-progress e2fsprogs
mkfs.ext4 -q -F -L bloovm /dev/vda
mkdir -p /mnt
mount -t ext4 /dev/vda /mnt

echo "bloovm: packages"
mkdir -p /mnt/etc/apk /mnt/proc /mnt/dev /mnt/sys
cp /etc/apk/repositories /mnt/etc/apk/repositories
cp -r /etc/apk/keys /mnt/etc/apk/
mount -t proc proc /mnt/proc
mount --bind /dev /mnt/dev
# Only what the sandbox needs to boot from virtio-mmio. Read by linux-virt's install trigger.
mkdir -p /mnt/etc/mkinitfs/features.d
echo 'features="base ext4 virtio"' > /mnt/etc/mkinitfs/mkinitfs.conf
apk add --root /mnt --initdb --no-progress --quiet \
    alpine-base openrc linux-virt mkinitfs e2fsprogs-extra socat chrony ca-certificates curl \
    iptables ip6tables nftables conntrack-tools \
    docker docker-cli-compose docker-cli-buildx containerd cni-plugins \
    cni-plugin-flannel coreutils findutils dbus ipset

echo "bloovm: command line tools"
# shellcheck disable=SC2046
apk add --root /mnt --no-progress --quiet $(sed 's/#.*//' /apk.list)

# fetch FILE SHA256 URL
fetch() { curl -fsSL --retry 3 -o "$1" "$3" && echo "$2  $1" | sha256sum -c - >/dev/null || { echo "Cannot download $3, or its checksum is wrong." >&2; exit 1; }; }
apk add --quiet --no-progress curl git
# curl and git ask the name servers in a way that gets no answer here. The C library does, so it looks
# the names up for them. Only IPv4 has a route.
for h in github.com release-assets.githubusercontent.com mirror.openshift.com downloads.claude.ai \
         proxy.golang.org sum.golang.org storage.googleapis.com; do
    ip=$(getent ahosts "$h" | awk '$1 !~ /:/ {print $1; exit}')
    [ -n "$ip" ] || { echo "Cannot find the address of $h." >&2; exit 1; }
    echo "$ip $h" >> /etc/hosts
done
# k3s from its makers, as the package of Alpine is a version behind. Its service is in the overlay.
k3s=v1.37.4+k3s1
fetch /mnt/usr/bin/k3s 01b36617b995c4f796072a711c52eb82631cb7340e0de07884b80ff6125118f0 \
    "https://github.com/k3s-io/k3s/releases/download/$(echo $k3s | sed 's/+/%2B/')/k3s-arm64"
chmod 755 /mnt/usr/bin/k3s
ln -s k3s /mnt/usr/bin/kubectl
ln -s k3s /mnt/usr/bin/crictl
# arkade installs command line tools and Kubernetes apps: arkade get --help
fetch /mnt/usr/local/bin/arkade 4e4c9f38155265a88a67b29e740ec12bad97cfe1d9ce122f379f5d7c2622162f \
    https://github.com/alexellis/arkade/releases/download/0.12.3/arkade-arm64
# oc, the command line of OpenShift. It is built for glibc and runs with gcompat.
fetch /tmp/oc.tar.gz 4f74c3fcc087c4d02d0cd1d4418c4372456d3d6d292912f9b282b2f0a6999d25 \
    https://mirror.openshift.com/pub/openshift-v4/aarch64/clients/ocp/5.0.6/openshift-client-linux-arm64-rhel9-5.0.6.tar.gz
tar -xzf /tmp/oc.tar.gz -C /mnt/usr/local/bin oc
rm /tmp/oc.tar.gz
chown 0:0 /mnt/usr/local/bin/*
chmod 755 /mnt/usr/local/bin/*
chroot /mnt /usr/local/bin/arkade completion zsh > /mnt/usr/share/zsh/site-functions/_arkade
chroot /mnt /usr/local/bin/oc completion zsh > /mnt/usr/share/zsh/site-functions/_oc

echo "bloovm: coding agents"
# Claude Code, from Anthropic's signed repository: https://code.claude.com/docs/en/setup
fetch /mnt/etc/apk/keys/claude-code.rsa.pub 395759c1f7449ef4cdef305a42e820f3c766d6090d142634ebdb049f113168b6 \
    https://downloads.claude.ai/keys/claude-code.rsa.pub
echo https://downloads.claude.ai/claude-code/apk/stable >> /mnt/etc/apk/repositories
apk add --root /mnt --no-progress --quiet claude-code
# pi, from its source, as a static program.
sh /build-pi.sh /mnt/usr/local/bin/pi

echo "bloovm: configuration"
cp -r /overlay/. /mnt/
chmod 755 /mnt/etc/init.d/bloovm-* /mnt/etc/init.d/k3s /mnt/usr/local/sbin/*
# Docker and k3s are off until the person turns them on: bloovm-docker, bloovm-k3s.
for d in networking.boot modules.boot sysctl.boot hostname.boot bootmisc.boot syslog.boot \
         devfs.sysinit dmesg.sysinit mdev.sysinit cgroups.sysinit \
         bloovm-setup.boot bloovm-agent.default containerd.default chronyd.default \
         mount-ro.shutdown killprocs.shutdown savecache.shutdown; do
    mkdir -p "/mnt/etc/runlevels/${d#*.}"
    ln -sf "/etc/init.d/${d%.*}" "/mnt/etc/runlevels/${d#*.}/${d%.*}"
done
printf 'overlay\nbr_netfilter\nnf_conntrack\nvxlan\ntun\nvmw_vsock_virtio_transport\n' > /mnt/etc/modules-load.d/bloovm.conf
printf '/dev/vda / ext4 rw,relatime 0 1\n' > /mnt/etc/fstab
sed -i '/^root:/s#/bin/sh$#/bin/zsh#' /mnt/etc/passwd
# The console is a log, not a login.
sed -i '/getty/d' /mnt/etc/inittab

echo "bloovm: kernel"
kver=$(ls /mnt/lib/modules)
chroot /mnt mkinitfs -o /boot/initramfs-virt "$kver"
mkdir -p /out
cp /mnt/boot/vmlinuz-virt /out/vmlinuz
cp /mnt/boot/initramfs-virt /out/initramfs
apk --root /mnt list --installed 2>/dev/null | grep -E '^(linux-virt|docker-engine|containerd)-[0-9]' | cut -d' ' -f1 > /out/versions
echo "k3s-$k3s" >> /out/versions

umount /mnt/dev /mnt/proc
umount /mnt
sync
echo ok > /out/done
