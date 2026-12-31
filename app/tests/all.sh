#!/bin/sh
# All checks in a live window at once, each with a folder, a user and a port of its own.
# Run from an empty folder: sh <this file> <path of blobnot.exe>
here=$(dirname "$0")
# On Windows all goes on where no window is seen.
if [ -n "$WINDIR" ] && [ -z "$IS_HIDDEN" ]; then
  IS_HIDDEN=1 exec powershell -NoProfile -ExecutionPolicy Bypass -File "$here/hidden.ps1" sh "$0" "$@"
fi
python "$here/make_vault.py"
for t in notes safety first views layout boards phone; do
  (timeout 100 node "$here/$t.mjs" "$1" > "$t.log" 2>&1; echo $? > "$t.code") &
done
wait
bad=0
for t in notes safety first views layout boards phone; do
  code=$(cat "$t.code"); echo "$t: $(grep -c '^ok' "$t.log") ok, exit $code"
  [ "$code" = 0 ] || { bad=1; grep -E -A3 'FAIL|Error|Warning' "$t.log"; }
done
exit $bad
