#!/bin/sh
# Builds the example and verifies, in order: normal load + graceful
# shutdown, the JS bridge round-trip, bridge push events, dual
# request contexts, staged downloads, permission denial, keyboard
# events, and the nimtest:// scheme handler.
# Requires a display (X11/Wayland) or Xvfb. Each run uses
# --quit-after-ms for deterministic graceful shutdown.
set -u
cd "$(dirname "$0")/.."

nim c examples/cefsimple_minimal.nim || exit 1

fail=0
run_case() {
  name=$1; shift
  expect=$1; shift
  out=$(timeout 30 ./examples/cefsimple_minimal "$@" --quit-after-ms=8000 2>&1)
  rc=$?
  echo "--- $name (exit=$rc) ---"
  echo "$out" | grep -E "cefsimple|permission|key event" || true
  if [ "$rc" -ne 0 ]; then
    echo "FAIL: $name exit=$rc"
    fail=1
    return
  fi
  if ! echo "$out" | grep -q "$expect"; then
    echo "FAIL: $name expected to find: $expect"
    fail=1
  else
    echo "ok: $name"
  fi
  if echo "$out" | grep -q "stack smashing"; then
    echo "FAIL: $name reported stack smashing"
    fail=1
  fi
}

run_case "normal load" "load end:" --url=https://example.com
run_case "bridge query" "bridge:pong:ping" --bridge-test --url=https://example.com
run_case "bridge event" "bridge-event:ev1" --bridge-event-test --url=https://example.com
run_case "two contexts" "load end: https://example.org" --two-contexts
run_case "download" "download complete: build/downloads/smoke.txt" --download-test --url=https://example.com
if [ -f build/downloads/smoke.txt ] && grep -q "hello, download" build/downloads/smoke.txt; then
  echo "ok: download content"
else
  echo "FAIL: download content"
  fail=1
fi
run_case "permission" "perm-denied" --permission-test --url=https://example.com
run_case "keyboard" "key event" --keyboard-test
run_case "scheme" "scheme-ok" --scheme-test

exit $fail
