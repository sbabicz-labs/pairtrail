#!/bin/bash
# Explicit online release smoke test. The default test suite stays offline.
set -eu -o pipefail
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
for command in dist/pairtrail dist/Pairtrail.app/Contents/MacOS/Pairtrail; do
    if ! "$command" update --check --json >"$work/status.json" 2>"$work/errors" || test -s "$work/errors"; then
        cat "$work/errors" >&2
        exit 1
    fi
    test "$(plutil -extract type raw "$work/status.json")" = update
    test "$(plutil -extract current raw "$work/status.json")" = "$("$command" --version)"
done
echo 'Both CLI entry points returned clean update status.'
