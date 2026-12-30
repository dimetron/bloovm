#!/bin/bash
# Runs test/cli.sh and test/live.sh with a program that counts what it executes, and reports it.
# `coverage.sh cli` leaves out the VMs. It packs a bundle of its
# own, as sandboxes of the person may run from build/bloovm.app.
set -uo pipefail
cd "$(dirname "$0")/.."
. test/progress.sh
which=${1:-all}
blood=$(command -v blood || echo "$HOME/.blood/bin/blood")
out=$PWD/build/coverage
rm -rf "${out:?}" && mkdir -p "$out/raw"
(cd app && "$blood" build bloovm.main --opt 0 --pgo "generate=$out/raw" -o "$out/bloovm") || exit 1
task app APP="$out/bloovm.app" || exit 1
cp "$out/bloovm" "$out/bloovm.app/Contents/MacOS/bloovm"
codesign --force --sign - --entitlements pack/entitlements.plist "$out/bloovm.app" || exit 1
# %c: the counters are a mapped file, so they survive a kill -9. %p: one file per process.
export LLVM_PROFILE_FILE="$out/raw/%c%p.profraw"
export BLOOVM_BIN="$out/bloovm.app/Contents/MacOS/bloovm"
export BLOOVM_BESIDE="$out/bloovm"
failed=0
test/cli.sh || failed=1
if [ "$which" = all ]; then
    BLOOVM_TEST_HOME=$(mktemp -d /tmp/bloovm-cov.XXXXXX) || exit 1
    export BLOOVM_TEST_HOME
    # With little disk left: start from an image that exists. The clone takes no space, but image.blood counts less.
    [ -z "${BLOOVM_TEST_IMAGE:-}" ] || cp -Rc "$BLOOVM_TEST_IMAGE" "$BLOOVM_TEST_HOME/image"
    test/live.sh || failed=1
    [ $failed = 0 ] && rm -rf "${BLOOVM_TEST_HOME:?}" || echo "kept: $BLOOVM_TEST_HOME"
fi
xcrun llvm-profdata merge --failure-mode=all -o "$out/all.profdata" "$out/raw" 2>"$out/merge.log" || { cat "$out/merge.log"; exit 1; }
rm -rf "${out:?}/raw"
xcrun llvm-profdata show --all-functions --counts "$out/all.profdata" >"$out/all.txt"
python3 test/coverage.py "$out/all.txt" "$([ "$which" = all ] && echo "${COVERAGE_MIN:-0}" || echo 0)" | tee "$out/report.txt" || failed=1
exit $failed
