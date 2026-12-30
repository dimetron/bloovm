#!/bin/sh
# Builds pi (https://github.com/dimetron/pi-go) from its source, into $1.
#
# Without cgo it is one static file, which needs neither glibc nor musl.
set -eu
version=0.6.0
commit=4954fc0dec79ee1991dd905e362627e87fd5191e # the tag could move

work=$(mktemp -d)
apk add --no-cache -q --virtual .build-pi go git
export GOPATH="$work/go" GOCACHE="$work/cache" GOTMPDIR="$work" GOTOOLCHAIN=local GOFLAGS=-modcacherw CGO_ENABLED=0
git clone -q --depth 1 -b "v$version" -c advice.detachedHead=false https://github.com/dimetron/pi-go "$work/src"
cd "$work/src"
[ "$(git rev-parse HEAD)" = "$commit" ] || { echo "pi: v$version is not $commit" >&2; exit 1; }

cli=github.com/dimetron/pi-go/internal/cli
# Four at a time, so that it fits in the memory of the builder.
go build -p 4 -trimpath -ldflags "-s -w -X $cli.Version=$version -X $cli.BuildTag=$(echo $commit | cut -c1-7)" -o "$1" ./cmd/pi
cd /
rm -rf "$work"
apk del -q .build-pi
# A static program names no interpreter.
! ldd "$1" >/dev/null 2>&1 || { echo "pi is not static" >&2; exit 1; }
"$1" --version
