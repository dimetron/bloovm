#!/bin/bash
# The command line and every state of the window, without a VM and without the internet: some seconds.
set -uo pipefail
cd "$(dirname "$0")/.."
. test/progress.sh
bin=${BLOOVM_BIN:-$PWD/build/bloovm}
BLOOVM_HOME=$(mktemp -d /tmp/bloovm-cli.XXXXXX) || exit 1
export BLOOVM_HOME
trap 'rm -rf "${BLOOVM_HOME:?}"' EXIT
failed=0
says() { # STATUS TEXT, then arguments of bloovm: both must match
    local status=$1 text=$2 out code; shift 2
    out=$("$bin" "$@" 2>&1 </dev/null); code=$?
    if [ $code = "$status" ] && grep -qF -- "$text" <<<"$out"; then echo "ok    bloovm $*"
    else echo "FAIL  bloovm $*"; echo "      want $status: $text"; echo "      got $code: $out"; failed=1; fi
}
ok() { local name=$1; shift; if "$@"; then echo "ok    $name"; else echo "FAIL  $name"; failed=1; fi; }
shot() { # NAME, then arguments of _shot: a picture must come out, and it is kept if SHOTS names a folder
    local name=$1 file=${SHOTS:-$BLOOVM_HOME}/$1.png; shift
    "$bin" _shot "$file" "$@"
    ok "window: $name" test -s "$file"
}

says 0 "bloovm create NAME" help
says 1 "is not a command" nonsense
says 0 "" list
says 1 "Which sandbox?" start
says 1 "is not a name of a sandbox" start ../x
for verb in start stop remove status shell env default; do says 1 "There is no sandbox" $verb gone; done
says 1 "There is no sandbox" exec gone -- true
says 1 "There is no sandbox" share gone /Users
says 1 "There is no sandbox" unshare gone /Users
says 1 "There is no sandbox" identity gone on
says 1 "There is no sandbox" forward gone web
says 0 "bloovm share NAME FOLDER" help
says 1 "image" create a
says 1 "needs a number" create a --cpus x
says 0 "image: missing" app status
says 1 "is not a command of app" app nonsense
says 1 "Use: bloovm app" app
says 1 "The window is not open" app quit
says 1 "The window is not open" app hide
shot no-image

# What goes wrong before there is an image.
export https_proxy=http://127.0.0.1:1 # nobody listens there
says 1 "bloovm: " image
shot image-failed "" click:602,116 wait:1500
unset https_proxy
ok "a failed image leaves nothing" test ! -e "$BLOOVM_HOME/image"
home=$BLOOVM_HOME; BLOOVM_HOME=/dev/null/x
says 1 "/dev/null/x" image
BLOOVM_HOME=$home

# An image that only looks like one is enough for everything that doesn't boot.
mkdir -p "$BLOOVM_HOME/image" && (cd "$BLOOVM_HOME/image" && echo disk >base.img && echo k >vmlinuz && echo i >initramfs && echo v >versions && touch done)
shot no-sandbox
says 0 "Created a" create a --cpus 2 --memory 1024 --disk 9
says 1 "exists" create a
says 1 "8 to 1024 GiB of disk" create b --disk 5
says 0 "Stopped" list
says 0 "2 processors, 1.0 GB memory, 9 GB disk" status a
says 0 "/vms/a/docker.sock" env a
says 1 "is not running" stop a
says 1 "is not running" exec a -- true
says 1 "is not running" k3s a on
says 1 "is not running" docker a on
says 1 "is not running" shell a
shot stopped a
shot create a click:112,686 click:490,296 type:Bad
shot remove a click:852,46

# A state that nobody keeps up is that of a crash.
echo '{"phase":"Ready","detail":"","api_port":16443,"boot_ms":1}' >"$BLOOVM_HOME/vms/a/state.json"
says 0 "Failed" list
shot failed a
echo 'not json' >"$BLOOVM_HOME/vms/a/config.json"
says 1 "can't be read" status a
rm -rf "${BLOOVM_HOME:?}/vms/a"
says 0 "Created a" create a
says 0 "Removed a" remove a
ok "nothing of it is left" test ! -e "$BLOOVM_HOME/vms/a"
rm "$BLOOVM_HOME/image/base.img"
says 1 "" create half
ok "a failed create leaves nothing" test ! -e "$BLOOVM_HOME/vms/half"

# Beside its .app instead of inside, as in build/.
if [ -n "${BLOOVM_BESIDE:-}" ]; then bin=$BLOOVM_BESIDE; says 0 "this app: ${bin%/*}/bloovm.app" app status; fi
exit $failed
