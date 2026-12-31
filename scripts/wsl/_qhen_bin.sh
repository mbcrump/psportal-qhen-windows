#!/usr/bin/env bash
# Resolve a Q-HEN build artifact across upstream layouts.
#  - current upstream (commit ee3b3bf "use build dir"): build/host/<name>, build/android/<name>
#  - older revisions:                                   host/<name>/<name>, android/<name>/<name>
# Usage: p="$(qhen_bin qhen_serve)"
qhen_bin() {
    local n="$1" root="${QHEN_ROOT:-$HOME/Q-HEN}" p
    for p in "$root/build/host/$n" \
             "$root/build/android/$n" \
             "$root/host/$n/$n" \
             "$root/android/$n/$n" \
             "$root/android/$n/build/bengal/$n"; do
        if [ -f "$p" ]; then
            printf '%s\n' "$p"
            return 0
        fi
    done
    echo "error: $n not found in $root/build/{host,android} or the old in-tree paths - run 04-build.sh" >&2
    return 1
}
