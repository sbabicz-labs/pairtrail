#!/bin/bash
set -eu -o pipefail
trap 'echo "CLI smoke check failed on line $LINENO" >&2' ERR
bin="$1"
"$bin" --help | grep 'pairtrail connected' >/dev/null
version=$("$bin" --version)
"$bin" --version --json | grep -F "\"version\":\"$version\"" >/dev/null
"$bin" demo --json | head -1 >/dev/null
demo=$("$bin" demo --json)
test "$(printf '%s\n' "$demo" | grep -c '"type":"event"')" -eq 9
printf '%s\n' "$demo" | grep '"events":9,"flagged":2,"malformed":0,"records":9,"type":"summary"' >/dev/null
packets=$("$bin" demo --packets --json)
printf '%s\n' "$packets" | grep '"headerHex":"40 20 0B 00 07 00 06 00"' | grep '"MITM requested":"No"' >/dev/null
printf '%s\n' "$packets" | grep '"flagged":2,"malformed":0,"packets":9,' >/dev/null
"$bin" demo --packets | grep 'Header 40 20 0B 00 07 00 06 00' >/dev/null
# One synthetic LE Connection Complete, peer address bytes 01 02 03 04 05 06.
sample() {
    printf '\000\000\000\036\000\000\000\000\000\000\000\000\001\076\023\001\000\100\000\000\000\001\002\003\004\005\006\030\000\000\000\310\000\000'
}
sample | "$bin" trace - --json | grep '"title":"Low Energy connected"' >/dev/null
if test "$(uname -s)" = Darwin; then
    sample | "$bin" trace - --device pt-7192385c3c06 --json | grep '"events":1,' >/dev/null
    sample | "$bin" trace - --packets --device pt-7192385c3c06 --json | grep '"packets":1,' >/dev/null
fi
expect_error() {
    expected=$1
    shift
    actual=0
    error=$("$bin" "$@" --json 2>&1 >/dev/null) || actual=$?
    test "$expected" = "$actual"
    printf '%s\n' "$error" | grep '"type":"error"' >/dev/null
}
expect_error 64 update --sha256
expect_error 64 update --sha256 bad
expect_error 64 update --check extra
expect_error 64 update --force
expect_error 64 --version extra
expect_error 64 demo --follow
expect_error 64 trace - --follow
expect_error 64 trace - --packets --packets
expect_error 64 trace example.pklg --follow --follow
expect_error 64 connect
expect_error 64 connect Speaker
expect_error 64 connect pt-7192385c3c06 extra
expect_error 64 paired extra
expect_error 64 watch pt-7192385c3c06 --seconds 0
expect_error 64 watch pt-7192385c3c06 --seconds 3601
expect_error 64 trace - --device Speaker
expect_error 1 trace - </dev/null
{ sample; printf '\000\000\000\000\000\000\000\000\000\000\000\000'; } | expect_error 1 trace -
if test "$(uname -s)" = Darwin; then
    sample | expect_error 3 trace - --device pt-000000000000
fi
echo 'CLI smoke tests passed without radio access.'
