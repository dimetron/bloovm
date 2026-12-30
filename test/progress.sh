# Sourced by the test scripts: what they print also goes to build/progress.log, which `task watch` shows.
# Only the outermost script does it, and each run begins a new log.
if [ -z "${BLOOVM_PROGRESS:-}" ]; then
    export BLOOVM_PROGRESS=1
    mkdir -p build
    echo "== $(date '+%H:%M:%S') $0 $*" >build/progress.log
    exec > >(tee -a build/progress.log) 2>&1
fi
