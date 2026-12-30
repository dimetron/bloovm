#!/bin/bash
# Boots real sandboxes and uses them as a person would. Needs a Mac with Apple silicon and a network.
# Everything lies in a folder of its own, so your sandboxes are not touched.
set -uo pipefail
cd "$(dirname "$0")/.."
. test/progress.sh
bin=${BLOOVM_BIN:-$PWD/build/bloovm.app/Contents/MacOS/bloovm} # what people get
export BLOOVM_HOME=${BLOOVM_TEST_HOME:-/tmp/bloovm-test}
# docker and kubectl must never fall back to what this Mac uses otherwise, also if a step fails.
unset DOCKER_CONTEXT
export DOCKER_HOST="unix://$BLOOVM_HOME/vms/live/docker.sock" KUBECONFIG="$BLOOVM_HOME/vms/live/kubeconfig.yaml"
# `bloovm default` changes the settings of docker and kubectl, so those of the person are out of reach.
person=$HOME
export HOME="$BLOOVM_HOME/mac"
mkdir -p "$HOME/.docker"
[ -e "$HOME/.docker/cli-plugins" ] || ln -s "$person/.docker/cli-plugins" "$HOME/.docker/cli-plugins"
failed=0
check() { # NAME, then a command that must succeed
    local name=$1; shift
    local began=$SECONDS out
    if out=$("$@" 2>&1); then echo "ok    $name ($((SECONDS - began)) s)"
    else echo "FAIL  $name"; echo "$out" | tail -15 | sed 's/^/      /'; failed=1; fi
}
must() { # like check, but the rest makes no sense without it
    check "$@"
    [ $failed = 0 ] || { tail -20 "$BLOOVM_HOME"/vms/*/*.log 2>/dev/null; exit 1; }
}
within() { # SECONDS, then a command: repeats it until it succeeds
    local end=$((SECONDS + $1)); shift
    until "$@"; do [ $SECONDS -lt $end ] || return 1; sleep 0.5; done
}
same() { [ "$1" = "$2" ] || { echo "got: $1"; echo "want: $2"; return 1; }; }
fails() { ! "$@"; }
same_url() { same "$(curl -fsS --max-time 2 "$1")" "$2"; }
plain() { env -u DOCKER_HOST -u KUBECONFIG "$@"; } # as in any new terminal
contexts() { echo "$(plain docker context show) $(plain kubectl config current-context 2>/dev/null)"; }
cleanup() {
    for n in live second clicked; do "$bin" stop $n; "$bin" remove $n; done >/dev/null 2>&1
}
trap cleanup EXIT
cleanup

if [ ! -e "$BLOOVM_HOME/image/done" ]; then
    mkdir -p "$BLOOVM_HOME"
    "$bin" _shot "$BLOOVM_HOME/window.png" "" click:602,116 # Make the image
    must "make the image, from the window" within 1800 test -e "$BLOOVM_HOME/image/done"
fi
must "create" "$bin" create live --cpus 4 --memory 3072 --disk 20
check "a second one with this name is refused" fails "$bin" create live
must "start" "$bin" start live
check "Docker is off at first" within 10 sh -c "'$bin' status live | grep -q '^docker: off'"
check "and docker on the Mac says how to turn it on" grep -q 'bloovm docker live on' <<<"$(docker ps 2>&1)"
check "Docker on" "$bin" docker live on
check "it answers at once" docker version
echo "      $("$bin" status live | head -2 | tr '\n' ' ') boot: $(cat "$BLOOVM_HOME/vms/live/state.json")"
check "a second start is refused" fails "$bin" start live
check "removing a running one is refused" fails "$bin" remove live
check "the kernel is Linux, the disk has its size" "$bin" exec live -- sh -c 'uname -s | grep Linux && df -m / | awk "NR==2 && \$2>19000{ok=1}END{exit !ok}"'
check "exit status" same "$("$bin" exec live -- sh -c 'exit 7'; echo $?)" 7
check "words stay as they are" same "$("$bin" exec live -- echo "it's  \$HOME; 1")" "it's  \$HOME; 1"
check "1 MB of output arrives whole" same "$("$bin" exec live -- sh -c 'head -c 1000000 /dev/zero | tr "\0" x' | wc -c | tr -d ' ')" 1000000

check "env names this sandbox" same "$(unset DOCKER_HOST KUBECONFIG; eval "$("$bin" env live)"; echo "$DOCKER_HOST $KUBECONFIG")" "$DOCKER_HOST $KUBECONFIG"
typed=$(expect -c "set timeout 20; spawn $bin shell live; expect {❯}; send {echo a\$((6*7))b}; send \r; expect {a42b}; send {exit}; send \r; expect eof" 2>&1)
check "a shell with a terminal" grep -q a42b <<<"$typed"
check "and nothing before its prompt" fails grep -q xterm <<<"$typed"
tools="zsh starship fzf git jq k9s helm kubectl docker arkade oc claude pi nmap tshark tcpdump mtr drill iperf3 tailscale bash openssl"
check "the command line tools are there" "$bin" exec live -- sh -c "for t in $tools; do command -v \$t >/dev/null || { echo no \$t; exit 1; }; done"
check "those from outside Alpine run" "$bin" exec live -- sh -c "arkade version && oc version --client && claude --version && pi --version"
check "pi is the version of its build script" sh -c "'$bin' exec live -- pi --version | grep -F \"\$(sed -n 's/^version=//p' guest/build-pi.sh)\""
check "docker runs from the Mac" within 20 docker version
check "docker run, with input and exit status" same "$(echo hi | docker run --rm -i alpine:3.22 sh -c 'cat; exit 3' 2>/dev/null; echo $?)" "hi
3"
check "a published port" docker run -d --name web -p 18080:80 nginx:alpine
check "answers on the Mac" within 15 curl -fsS -o /dev/null http://127.0.0.1:18080
docker rm -f web >/dev/null 2>&1
check "and is closed with its container" within 15 fails curl -fsS -o /dev/null --max-time 2 http://127.0.0.1:18080
check "a container can't reach the Docker of its sandbox" fails docker run --rm alpine:3.22 wget -T 3 -qO- http://192.168.127.2:2375/version
check "nor can the sandbox open ports of the Mac" same "$("$bin" exec live -- curl -s -o /dev/null -w '%{http_code}' http://192.168.127.1/services/forwarder/all)" 401
check "host.docker.internal is the Mac" docker run --rm alpine:3.22 nslookup host.docker.internal
check "and so is host-gateway" sh -c 'docker run --rm --add-host mac:host-gateway alpine:3.22 cat /etc/hosts | grep -q "^192.168.127.254.*mac"'

# Folders of the Mac, under their own path. A blank in the name, as people have them.
shared="$PWD/build/share test" && mkdir -p "$shared" && echo from-mac >"$shared/a" && rm -f "$shared/b"
check "a container gets the folder of the Mac that it mounts" same "$(docker run --rm -v "$shared:/w" alpine:3.22 sh -c 'cat /w/a; echo from-guest >/w/b' 2>&1)" from-mac
check "and writes to it" same "$(cat "$shared/b")" from-guest
check "status names it" grep -qF "folder: $shared" <<<"$("$bin" status live)"
check "folders above all homes stay on the Mac" grep -q "bloovm: Only folders" <<<"$(docker run --rm -v /Users:/w alpine:3.22 true 2>&1)"
docker run -d --name local --restart always -p 127.0.0.1:18081:80 -v "$shared:/usr/share/nginx/html" nginx:alpine >/dev/null 2>&1
check "a port published on 127.0.0.1 answers on the Mac" within 15 same_url http://127.0.0.1:18081/a from-mac
check "stop with a shared folder" "$bin" stop live
check "start again" within 30 "$bin" start live
check "a container that Docker starts by itself has its folder" within 30 same_url http://127.0.0.1:18081/a from-mac
docker rm -f local >/dev/null 2>&1
check "unshare" "$bin" unshare live "$shared"
check "the sandbox sees it no more" fails "$bin" exec live -- test -e "$shared/a"
check "share by hand" "$bin" share live "$shared"
check "the sandbox sees it again" "$bin" exec live -- test -e "$shared/a"
"$bin" unshare live "$shared" >/dev/null; rm -r "$shared"

# The SSH agent and git settings, of a person made for this test: HOME is a folder of the test here.
mkdir -p "$HOME/.ssh" && chmod 700 "$HOME/.ssh"
ssh-keygen -q -t ed25519 -N '' -C test -f "$HOME/.ssh/id_test"
printf 'Host mac\n  HostName host.docker.internal\n  UseKeychain yes\n  IdentityFile ~/.ssh/id_test\n' >"$HOME/.ssh/config"
printf '[user]\n\tname = Test Person\n\temail = t@example.com\n\tsigningkey = %s/.ssh/id_test.pub\n[gpg]\n\tformat = ssh\n[commit]\n\tgpgsign = true\n' "$HOME" >"$HOME/.gitconfig"
eval "$(ssh-agent -a "$BLOOVM_HOME/agent")" >/dev/null && ssh-add -q "$HOME/.ssh/id_test"
inside() { "$bin" exec live -- sh -c "export SSH_AUTH_SOCK=/run/bloovm-agent.sock; $1"; }
check "the sandbox can't use the SSH agent" fails inside "timeout 10 ssh-add -l"
check "identity on" grep -q "stay on this Mac" <<<"$("$bin" identity live on)"
check "then it can" within 10 inside "timeout 10 ssh-add -l | grep -q ED25519"
check "ssh has the settings" inside "ssh -G mac | grep -qi '^hostname host.docker.internal'"
check "git signs with the key" inside "git init -q /tmp/g && cd /tmp/g && git commit -q --allow-empty -m x && git cat-file -p HEAD | grep -q 'SSH SIGNATURE'"
check "no private key is inside" fails inside "grep -rlE 'PRIVATE KEY' /run/bloovm"
check "identity off" "$bin" identity live off
check "and it can't any more" within 10 fails inside "timeout 10 ssh-add -l"
ssh-agent -k >/dev/null; unset SSH_AUTH_SOCK

# Copy and paste by programs, on a pasteboard that is not the person's.
export BLOOVM_PASTEBOARD=ruler
printf old | pbcopy -pboard ruler
"$bin" _shot "$BLOOVM_HOME/copy.png" live click:852,46 wait:2500 "type:printf '\\e]52;c;Y29waWVk\\a'" key:13 wait:1500
check "a program copies after a key" same "$(pbpaste -pboard ruler)" copied
"$bin" _shot "$BLOOVM_HOME/copy.png" live click:852,46 wait:2500 "type:sleep 7; printf '\\e]52;c;aGk=\\a'" key:13 wait:9000
check "but not by itself later" same "$(pbpaste -pboard ruler)" copied
ask() { "$bin" exec live -- rm -f /root/got; "$bin" _shot "$BLOOVM_HOME/copy.png" live click:852,46 wait:2500 "type:printf '\\e]52;c;?\\a'; IFS= read -rs -t 4 -k 17 a; print -r -- \$a >/root/got" key:13 wait:1500 "$@" wait:5000; "$bin" exec live -- cat /root/got; }
check "a program can't read the clipboard" fails grep -q Y29waWVk <<<"$(ask)"
check "unless the person allows it" grep -q Y29waWVk <<<"$(ask click:912,83)"

# A page from the tree of files, with a picture. What it says must not reach the network.
"$bin" exec live -- sh -c 'mkdir -p /root/page && cd /root/page && printf "# Title\n\n![p](a.svg)\n<img src=\"http://127.0.0.1:18444/x.png\">\n" >README.md && echo "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"9\" height=\"9\"/>" >a.svg'
page="$BLOOVM_HOME/vms/live/preview/1"
"$bin" _shot "$BLOOVM_HOME/page.png" live click:852,46 wait:2500 "type:cd /root/page" key:13 click:796,25 wait:3500 click:820,120 wait:2500
check "a click on a Markdown file makes a page" grep -q "Title</h1>" "$page/index.html"
check "with its picture" grep -q svg "$page/f0.svg"
python3 -c "
import http.server
class H(http.server.BaseHTTPRequestHandler):
    def do_GET(s): open('$BLOOVM_HOME/asked','a').write(s.path); s.send_error(404)
http.server.HTTPServer(('127.0.0.1',18444),H).serve_forever()" 2>/dev/null & web=$!
check "WebKit draws it" "$bin" _web "$page" "$BLOOVM_HOME/web.png"
check "and asks nobody else" fails test -e "$BLOOVM_HOME/asked"
kill $web
check "a missing file says so" grep -q missing <<<"$("$bin" _preview live 2 /root/none.md; cat "$BLOOVM_HOME/vms/live/preview/2/problem")"

check "k3s on" "$bin" k3s live on
check "kubectl works at once" kubectl get nodes
check "its node is ready" within 90 sh -c "'$bin' status live | grep -q 'k3s: ready'"
check "kubectl from the Mac" within 15 kubectl get nodes
check "make it the default of this Mac" plain "$bin" default live
check "docker and kubectl use it in any terminal" same "$(contexts)" "bloovm-live bloovm-live"
check "and reach it" sh -c 'unset DOCKER_HOST KUBECONFIG; docker version && kubectl get nodes'
printf 'FROM alpine:3.22\nRUN echo built >/x\nCMD ["sh","-c","cat /x; sleep 999"]\n' | docker build -q -t app:1 - >/dev/null 2>&1
check "Kubernetes 1.37 with trust bundles, as v1 and v1beta1" sh -c "kubectl get clustertrustbundles.v1.certificates.k8s.io && kubectl get clustertrustbundles.v1beta1.certificates.k8s.io"
"$bin" exec live -- sh -c 'kubectl create ns shop && kubectl -n shop create deploy web --image=nginx:alpine && kubectl -n shop expose deploy web --port 80' >/dev/null
check "status lists services" within 15 sh -c "'$bin' status live | grep -q 'service shop/web:80'"
check "forward one" "$bin" forward live shop/web 18085
check "it answers on the Mac" within 60 curl -fsS -o /dev/null --max-time 2 http://127.0.0.1:18085
check "the window draws the services" "$bin" _shot "$BLOOVM_HOME/services.png" live wait:300
check "a port that is none is refused" fails "$bin" forward live shop/web 18085x
"$bin" exec live -- sh -c 'kubectl -n shop delete svc web && kubectl -n shop expose deploy web --port 80' >/dev/null
check "also after the service was made again" within 20 curl -fsS -o /dev/null --max-time 2 http://127.0.0.1:18085
python3 -m http.server 18086 --bind 127.0.0.1 >/dev/null 2>&1 & holder=$!
check "a port in use here" within 5 curl -fsS -o /dev/null http://127.0.0.1:18086
docker run -d --name blocked -p 18086:80 nginx:alpine >/dev/null 2>&1
check "status names the program that has a port" within 15 sh -c "'$bin' status live | grep -qi 'python.* has port 18086'"
kill $holder; docker rm -f blocked >/dev/null 2>&1
check "forward it no more" "$bin" forward live shop/web off
check "then it is closed" within 15 fails curl -fsS -o /dev/null --max-time 2 http://127.0.0.1:18085
"$bin" exec live -- kubectl delete ns shop --wait=false >/dev/null
check "a pod from an image that docker built" kubectl run app --image=app:1 --image-pull-policy=Never
check "runs" kubectl wait --for=condition=Ready pod/app --timeout=60s
check "and has the file" same "$(kubectl logs app)" built
check "Docker off" "$bin" docker live off
check "k3s goes on without it" sh -c "kubectl get nodes && kubectl exec app -- true"
check "status says so" within 10 sh -c "'$bin' status live | grep -q '^docker: off'"
check "and on again" "$bin" docker live on
check "status sums up k3s" within 15 sh -c "'$bin' status live | grep -Eq 'requested: 0\.[1-9]+ processors, [1-9][0-9]* MB memory, [0-9]+ MB disk'"
check "DNS of the cluster" within 60 kubectl exec app -- nslookup kubernetes.default.svc.cluster.local
pid=$(cat "$BLOOVM_HOME/vms/live/vm.pid")
echo "      memory of the VM process with k3s: $(($(ps -o rss= -p "$pid") / 1024)) MB"

check "a second sandbox beside it" "$bin" create second --memory 1024
check "start it" "$bin" start second
check "stop it during its work" "$bin" stop second

check "stop" "$bin" stop live
check "no process is left" fails kill -0 "$pid"
check "start again" "$bin" start live
check "Docker comes back too, at once" docker version
check "k3s comes back with its pod" within 90 sh -c "'$bin' status live | grep -q 'default/app.*Running'"
check "the default follows it to its new port" within 20 plain kubectl get nodes

kill -9 "$(cat "$BLOOVM_HOME/vms/live/vm.pid")"
check "a killed VM is noticed" within 5 sh -c "'$bin' list | grep -q 'live.*Failed'"
check "and starts again" "$bin" start live
sup=$(pgrep -f "bloovm _run live")
old=$(cat "$BLOOVM_HOME/vms/live/vm.pid")
kill -9 $sup
check "a killed supervisor is noticed" within 5 sh -c "'$bin' list | grep -q 'live.*Failed'"
check "the next start ends its orphan first" "$bin" start live
check "so that one VM is left" fails kill -0 "$old"
"$bin" start second 2>"$BLOOVM_HOME/start.txt" & starting=$!; sleep 0.5
check "stop during the start" "$bin" stop second
check "the start ends with it" within 5 fails kill -0 $starting
check "and says why" grep -q 'was stopped during its start' "$BLOOVM_HOME/start.txt"
check "ends in Stopped" sh -c "'$bin' list | grep -q 'second.*Stopped'"
check "stop" "$bin" stop live
check "remove" "$bin" remove live
check "the default is what it was before" same "$(contexts)" "default "
check "leaves nothing" test ! -e "$BLOOVM_HOME/vms/live"

# The window, without showing it. Its clicks and keys take the way of real ones.
ui() { "$bin" _shot "$BLOOVM_HOME/window.png" "$@"; }
is() { grep -q "$1.*$2" <<<"$("$bin" list)"; }
"$bin" remove second
ui "" click:112,686 click:490,296 type:clicked click:338,442 click:618,486 wait:1000
check "the window creates and starts a sandbox" within 20 is clicked Running
check "with the chosen memory" sh -c "'$bin' status clicked | grep -q '2.0 GB memory'"
ui clicked click:936,159
check "turns k3s on" within 40 sh -c "'$bin' status clicked | grep -q '^k3s: ready'"
ui clicked click:936,85
check "and Docker" within 20 sh -c "'$bin' status clicked | grep -q '^docker: ready'"
# Terminal, a new size, a second one from its head, back to the first in the tree, close it there.
ui clicked click:852,46 wait:2000 size:800,600 wait:1500 "type:stty size > /root/size" key:13 wait:500
check "a terminal in the window follows its size" same "$("$bin" exec clicked -- cat /root/size)" "28 66"
ui clicked click:852,46 wait:2000 click:864,25 wait:2000 "type:echo two > /root/two" key:13 \
    click:80,108 wait:300 "type:echo one > /root/one" key:13 wait:500 click:197,108 wait:300 "type:exit 3" key:13 wait:800
check "two terminals, chosen in the tree" same "$("$bin" exec clicked -- cat /root/one /root/two)" "one
two"
# Cmd-D (1 is Cmd, 2 is Shift), a command on the right, Cmd-Shift-D, one below it, then the left one ends.
ui clicked click:852,46 wait:2000 key:100,1 wait:2000 "type:stty size > /root/right" key:13 \
    key:100,3 wait:2000 "type:stty size > /root/below" key:13 wait:300 \
    click:350,300 wait:300 "type:stty size > /root/left; exit" key:13 wait:1500 "type:stty size > /root/kept" key:13 wait:500
check "Cmd-D splits right, Cmd-Shift-D down, a closed pane gives its room" same \
    "$("$bin" exec clicked -- sh -c 'cd /root; cat left right below kept')" "$(printf '34 42\n34 42\n16 42\n16 87')"
# A paste of many lines asks first. Its question takes the button, Return and Esc.
seq 1 20000 >"$BLOOVM_HOME/many"
printf 'a\nb\n' >"$BLOOVM_HOME/few"
ui clicked click:852,46 wait:2000 "type:cat > /root/few" key:13 wait:300 "paste:$BLOOVM_HOME/few" click:694,435 wait:500 key:100,8 wait:500
check "a paste goes on with its button" same "$("$bin" exec clicked -- cat /root/few)" "a
b"
ui clicked click:852,46 wait:2000 "type:cat > /root/many" key:13 wait:300 "paste:$BLOOVM_HOME/many" key:13 wait:8000 key:100,8 wait:500
# The last line break is left out, so that a paste runs nothing by itself.
check "and with Return, whole" same "$("$bin" exec clicked -- md5sum /root/many | cut -d' ' -f1)" "$(printf %s "$(cat "$BLOOVM_HOME/many")" | md5 -q)"
ui clicked click:852,46 wait:2000 "type:cat > /root/none" key:13 wait:300 "paste:$BLOOVM_HOME/few" key:27 wait:300 \
    "paste:$BLOOVM_HOME/few" click:510,435 wait:300 "type:typed" key:13 wait:300 key:100,8 wait:500
check "Esc and Cancel drop it" same "$("$bin" exec clicked -- cat /root/none)" typed

# The files at the right of a terminal. In the menu, an entry is 36 points high and Delete is the last.
"$bin" exec clicked -- sh -c 'mkdir -p shop/src "shop/my docs" && cd shop && git init -q && echo a > src/a.go && echo b > b.txt &&
    git add . && git -c user.name=x -c user.email=x@example.com commit -qm x && echo c >> src/a.go' >/dev/null
files() { ui clicked click:852,46 wait:2000 "type:cd shop" key:13 wait:800 click:796,25 wait:1500 "$@"; }
listed() { "$bin" exec clicked -- ls "/root/shop/$1" | tr '\n' ' '; }
# Rows: my docs 96, src 120, b.txt 144.
files click:800,120 wait:1500
check "the files are those of the repository, with git's marks" same "$(tail -n +2 "$BLOOVM_HOME/vms/clicked/files.txt")" \
    "$(printf 'r\t/root/shop\nd\t\ne\t.git/\ne\tb.txt\ne\tmy docs/\ne\tsrc/\nd\tsrc\ne\ta.go\ns\t M src/a.go')"
files click:800,144 wait:3000 "type:ihello " key:27 wait:300 "type::wq" key:13 wait:1000
check "a click edits a file" same "$("$bin" exec clicked -- cat shop/b.txt)" "hello b"
files right:800,96 wait:400 click:800,450 wait:500 "type:new.txt" key:13 wait:2500
check "New File, in the folder of the menu" same "$(listed "my docs")" "new.txt "
files click:932,65 wait:400 click:800,594 wait:500 "type:lib" key:13 wait:1500
check "New Folder, from the head" same "$(listed .)" "b.txt lib my docs src "
# Rows: lib 96, my docs 120, src 144, b.txt 168.
files right:800,168 wait:400 click:800,630 wait:500 "type:c.txt" key:13 wait:1500
check "Rename" same "$(listed .)" "c.txt lib my docs src "
files right:800,96 wait:400 click:800,666 wait:500 key:27 wait:300
check "Delete asks first" same "$(listed .)" "c.txt lib my docs src "
files right:800,96 wait:400 click:800,666 wait:500 click:647,390 wait:1500
check "and deletes" same "$(listed .)" "c.txt my docs src "
files "type:echo " right:800,144 wait:400 click:800,522 wait:300 "type:> /root/typed" key:13 wait:800
check "Paste Path in Terminal" same "$("$bin" exec clicked -- cat /root/typed)" "/root/shop/c.txt"
ui clicked click:852,46 wait:2000 key:100,1 wait:2000 click:197,108 wait:800
check "no shell is left behind" fails pgrep -f "bloovm shell clicked"
ui clicked click:925,46
check "stops it" within 20 is clicked Stopped
ui clicked click:922,46 wait:300
check "starts it" within 20 is clicked Running
ui clicked click:925,46
within 20 is clicked Stopped
ui clicked click:852,46 wait:500 click:565,391 wait:500
check "asks before it removes" is clicked Stopped
ui clicked click:852,46 wait:500 click:643,391 wait:1000
check "and removes" fails is clicked Stopped

# What the menu bar does.
"$bin" create clicked >/dev/null
ui "" pick:start,clicked
check "the menu bar starts a sandbox" within 20 is clicked Running
ui "" pick:terminal,clicked wait:2000 "type:echo tray > /root/tray" key:13 wait:500
check "opens a terminal in it" same "$("$bin" exec clicked -- cat /root/tray)" tray
ui "" pick:stop,clicked wait:500
check "and stops it" within 20 is clicked Stopped
"$bin" remove clicked >/dev/null

# The app itself. Its window shows for a moment.
apps=$BLOOVM_HOME/Applications
# No pipe into grep -q: it hangs up early, and pipefail then counts that as a failure of bloovm.
app_says() { grep -q "$1" <<<"$("$bin" app status --to "$apps")"; }
check "app: no window yet" app_says '^window: closed'
check "app: quit without a window is refused" fails "$bin" app quit
rm -rf "${BLOOVM_HOME:?}/Applications"; mkdir -p "$apps/bloovm.app"
check "app: install spares a stranger with its name" fails "$bin" app install --to "$apps"
check "app: so does uninstall" fails "$bin" app uninstall --to "$apps"
check "app: the stranger is there" rmdir "$apps/bloovm.app"
check "app: install" "$bin" app install --to "$apps"
check "app: once more, over it" "$bin" app install --to "$apps"
check "app: status knows it" app_says "^installed: $apps/bloovm.app, version [0-9]"
check "app: no rest of the copy" same "$(ls -A "$apps")" bloovm.app
packed=$bin; bin=$apps/bloovm.app/Contents/MacOS/bloovm
check "app: installed, it makes a VM" "$bin" create live --memory 1024
check "app: starts it" "$bin" start live
check "app: open" "$bin" app open
check "app: status says so" app_says '^window: open'
check "app: a second window is refused" fails "$bin" app open
check "app: uninstall is refused while it is open" fails "$bin" app uninstall --to "$apps"
check "app: hide" "$bin" app hide
check "app: status says so too" app_says '^window: in the menu bar'
check "app: it stays there" sh -c "sleep 3; '$bin' app status | grep 'in the menu bar'"
check "app: open brings it back" "$bin" app open
check "app: and status knows" app_says '^window: open'
check "app: quit" "$bin" app quit
check "app: the VM goes on" same "$("$bin" exec live -- echo here)" here
check "app: uninstall is refused while a VM runs" fails "$bin" app uninstall --to "$apps"
check "app: stop the VM" "$bin" stop live
check "app: uninstall" "$bin" app uninstall --to "$apps"
bin=$packed
check "app: it is gone" app_says '^installed: no'
check "app: the VM is still there" is live Stopped
exit $failed
