#!/bin/bash
# test_thermal_probe — thermal-probe.sh reads a power log from a file or standard input and
# prints the thermal emergency events in it.
#
# The fixtures are written by hand in the shape of `pmset -g log` lines: a numeric
# timestamp, a domain padded to 20 characters, a tab, the message. They hold no host name
# and no identifier.

set -u
cd "$(dirname "$0")/.." || exit 2
P=plugin/scripts/thermal-probe.sh
FX=tests/fixtures
TAB="$(printf '\t')"

pass=0; fail=0
ok()  { pass=$((pass+1)); }
bad() { fail=$((fail+1)); echo "FAIL: $1"; }
eq()  { if [ "$2" = "$3" ]; then ok; else bad "$1: expected [$2] got [$3]"; fi; }

# run ARGS...: standard output in OUT, exit code in RC
run() { OUT="$(/bin/bash "$P" "$@" 2>/dev/null)"; RC=$?; }
# lines WORD...: the words joined by newlines, each "a|b" turned into "a<TAB>b"
lines() { local l out=""; for l in "$@"; do out="$out$(printf '%s' "$l" | tr '|' "$TAB")
"; done; printf '%s' "${out%?}"; }

# spec-example: thermal-event-probe / one signal and one emergency sleep
run --log "$FX/power-log-signal-and-sleep.txt"
eq "one signal and one sleep: output" "$(lines 'format|recognised' 'signal|978307265|ignored' 'emergency_sleep|978307280' 'summary|1|1|0')" "$OUT"
eq "one signal and one sleep: exit" "0" "$RC"

# spec-example: thermal-event-probe / recognised log with zero events
run --log "$FX/power-log-quiet.txt"
eq "zero events: output" "$(lines 'format|recognised' 'summary|0|0|0')" "$OUT"
eq "zero events: exit" "0" "$RC"

# spec-example: thermal-event-probe / related lines are not counted as sleeps
run --log "$FX/power-log-related.txt"
eq "related: output" "$(lines 'format|recognised' 'related|978307320' 'related|978307380' 'summary|0|0|2')" "$OUT"
eq "related: exit" "0" "$RC"

# spec-example: thermal-event-probe / file and standard input agree
run --log "$FX/power-log-signal-and-sleep.txt"; FILE_OUT="$OUT"; FILE_RC=$RC
OUT="$(/bin/bash "$P" --log - < "$FX/power-log-signal-and-sleep.txt" 2>/dev/null)"; RC=$?
eq "standard input: same output as the file" "$FILE_OUT" "$OUT"
eq "standard input: same exit as the file" "$FILE_RC" "$RC"
eq "standard input: four lines" "4" "$(printf '%s\n' "$OUT" | grep -c .)"
run --log "$FX/no-such-file.txt"
eq "missing file: output" "" "$OUT"
eq "missing file: exit" "4" "$RC"
run --no-such-option
eq "unknown option: output" "" "$OUT"
eq "unknown option: exit" "2" "$RC"

# spec-example: thermal-event-probe / unrecognised and empty inputs
for f in power-log-prose.txt power-log-thermal-only.txt power-log-empty.txt; do
  run --log "$FX/$f"
  eq "$f: output" "$(lines 'format|unrecognised')" "$OUT"
  eq "$f: exit" "3" "$RC"
done

# spec-example: thermal-event-probe / since between the signal and the sleep
run --log "$FX/power-log-signal-and-sleep.txt" --since 978307270
eq "since: output" "$(lines 'format|recognised' 'emergency_sleep|978307280' 'summary|0|1|0')" "$OUT"
eq "since: exit" "0" "$RC"

# spec-example: thermal-event-probe / offsets are applied before comparing
run --log "$FX/power-log-offsets.txt" --since 978308000
eq "offsets: output" "$(lines 'format|recognised' 'signal|978309000|ignored' 'summary|1|0|0')" "$OUT"
eq "offsets: exit" "0" "$RC"

# Not a spec example: the lines around the events in a real log (header, blank lines,
# other domains, padding and a tab after the message) do not change the result.
run --log "$FX/power-log-realistic.txt"
eq "realistic: output" "$(lines 'format|recognised' 'signal|978307265|ignored' 'emergency_sleep|978307280' 'summary|1|1|0')" "$OUT"
run --log "$FX/power-log-signal-and-sleep.txt" --since notanumber
eq "since must be a number: exit" "2" "$RC"

echo "test_thermal_probe: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
