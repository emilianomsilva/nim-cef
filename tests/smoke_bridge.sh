#!/bin/sh
# Builds the example and verifies the JS bridge round-trip, the push
# event path, and a clean (smash-free) graceful shutdown.
# Requires a display (X11/Wayland) or Xvfb.
set -u
cd "$(dirname "$0")/.."

nim c examples/cefsimple_minimal.nim || exit 1

fail=0
check() {
  if echo "$2" | grep -q "$1"; then
    echo "ok: $1"
  else
    echo "FAIL: expected to find: $1"
    fail=1
  fi
}

out=$(timeout 25 ./examples/cefsimple_minimal --bridge-test --quit-after-ms=8000 2>&1)
rc=$?
echo "$out"
[ "$rc" -eq 0 ] || { echo "FAIL: bridge run exit=$rc"; fail=1; }
check "bridge:pong:ping" "$out"
check "load end:" "$out"
if echo "$out" | grep -q "stack smashing"; then
  echo "FAIL: stack smashing reported"
  fail=1
fi

out=$(timeout 25 ./examples/cefsimple_minimal --bridge-event-test --quit-after-ms=8000 2>&1)
rc=$?
echo "$out"
[ "$rc" -eq 0 ] || { echo "FAIL: bridge-event run exit=$rc"; fail=1; }
check "bridge-event:ev1" "$out"
if echo "$out" | grep -q "stack smashing"; then
  echo "FAIL: stack smashing reported"
  fail=1
fi

exit $fail
