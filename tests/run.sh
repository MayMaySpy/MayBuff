#!/bin/sh
# Runs every test. Usage, from the addon's folder: sh tests/run.sh [lua]
# WoW runs Lua 5.1, so that is what the automatic check uses.
lua=${1:-lua}
fail=0
for t in tests/test_*.lua; do
  echo "$t"
  "$lua" "$t" || { echo "  FAILED: $t"; fail=1; }
done
exit $fail
