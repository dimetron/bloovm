#!/bin/bash
# Follows the progress of the tests, also over several runs. Ctrl-C ends it.
cd "$(dirname "$0")/.." || exit 1
mkdir -p build && touch build/progress.log
tail -n 300 -F build/progress.log 2>/dev/null | perl -pe '
    BEGIN { $| = 1 }
    s/^ok   /\e[32m✓\e[0m    / or s/^(FAIL.*)/\e[1;31m$1\e[0m/ or s/^(== .*)/\n\e[1;36m$1\e[0m/ or s/^(all .*)/\e[1m$1\e[0m/;
    s/(\(\d+ s\))$/\e[2m$1\e[0m/'
