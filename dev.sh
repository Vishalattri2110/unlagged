#!/bin/bash
# Rebuilds and tests Unlagged whenever its source changes, and saves the result
# to build.log. Runs until you press Control-C.
# Note: this compiles and runs the test code in this folder, whoever wrote it.
cd "$(dirname "$0")" || exit 1

fingerprint() {
    find Package.swift build.sh Sources Tests Support -type f ! -name .DS_Store \
        -exec shasum {} + | sort | shasum | cut -c1-12
}

run_once() {
    echo "source: $1"
    echo "started: $(date)"
    swift --version 2>&1 | head -1
    if bash build.sh; then echo "BUILD: OK"; else echo "BUILD: FAILED"; return; fi
    if swift test; then echo "TESTS: OK"; else echo "TESTS: FAILED"; fi
}

main() {
    trap 'echo; echo "Stopped."; exit 0' INT
    echo "Watching for changes. Press Control-C to stop."
    local last="" now
    while true; do
        now="$(fingerprint)"
        if [ "$now" != "$last" ]; then
            sleep 2                                  # let a group of files finish saving
            now="$(fingerprint)"
            last="$now"
            echo "$(date +%H:%M:%S)  Building $now"
            run_once "$now" > build.log.tmp 2>&1
            mv -f build.log.tmp build.log
            grep -E '^(BUILD|TESTS):' build.log
        fi
        sleep 2
    done
}
main
