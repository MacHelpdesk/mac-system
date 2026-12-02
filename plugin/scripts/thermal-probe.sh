#!/bin/bash
# thermal-probe — print the thermal emergency events in a macOS power log.
#
#   thermal-probe.sh [--log FILE|-] [--since EPOCH]
#
# Without --log it reads the output of `pmset -g log`. Standard output is tab-separated,
# one record per line:
#
#   format           recognised | unrecognised
#   signal           <epoch>  ignored | seen     a ThermalEvent line with "thermal emergency signal"
#   emergency_sleep  <epoch>                     a Sleep line that starts
#                                                "Entering Sleep state due to 'Thermal Emergency Sleep'"
#   related          <epoch>                     any other Sleep line that contains "Thermal Emergency"
#   summary          <signals>  <emergency sleeps>  <related>
#
# Exit codes: 0 the log was read (also with no event), 2 usage error, 3 the input is not a
# recognised power log (only the format record is printed, never a summary), 4 the log
# cannot be read.
#
# The log is recognised by its shape, not its language: a numeric timestamp followed by
# one of the domain tokens Sleep, Wake, DarkWake. The three message strings above were
# seen under one language setting on macOS 27; whether macOS localises them is not known.
# Nothing else from a log line is printed.

set -u

LOG_SOURCE="live"
LOG_FILE=""
SINCE=""

usage() {
  echo "usage: thermal-probe.sh [--log FILE|-] [--since EPOCH]" >&2
  exit 2
}

while [ $# -gt 0 ]; do
  case "$1" in
    --log)
      [ $# -ge 2 ] || usage
      if [ "$2" = "-" ]; then LOG_SOURCE="stdin"; else LOG_SOURCE="file"; LOG_FILE="$2"; fi
      shift 2 ;;
    --since)
      [ $# -ge 2 ] || usage
      case "$2" in ''|*[!0-9]*) usage ;; esac
      SINCE="$2"
      shift 2 ;;
    *) usage ;;
  esac
done

WORK="$(mktemp -d "${TMPDIR:-/tmp}/thermal-probe.XXXXXX")" || { echo "thermal-probe: cannot create a temporary folder" >&2; exit 4; }
trap 'rm -rf "$WORK"' EXIT

# extract: read a power log on standard input; print one line per event as
# "E <kind> <flag> <timestamp>" and a last line "R <recognised lines> <non-empty lines>".
extract() {
  awk -F '\t' '
    /[^ \t\r]/ { nonempty++ }
    /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9] [0-9][0-9]:[0-9][0-9]:[0-9][0-9] [+-][0-9][0-9][0-9][0-9] / {
      stamp = substr($1, 1, 25)
      domain = substr($1, 27)
      sub(/ +$/, "", domain)
      msg = $2
      if (domain == "Sleep" || domain == "Wake" || domain == "DarkWake") recognised++
      if (domain == "ThermalEvent" && index(msg, "thermal emergency signal") > 0) {
        print "E\tsignal\t" (index(msg, "Ignored") == 1 ? "ignored" : "seen") "\t" stamp
      } else if (domain == "Sleep" && index(msg, "Entering Sleep state due to \047Thermal Emergency Sleep\047") == 1) {
        print "E\temergency_sleep\t-\t" stamp
      } else if (domain == "Sleep" && index(msg, "Thermal Emergency") > 0) {
        print "E\trelated\t-\t" stamp
      }
    }
    END { print "R\t" recognised + 0 "\t" nonempty + 0 }
  '
}

case "$LOG_SOURCE" in
  file)
    if [ ! -f "$LOG_FILE" ] || [ ! -r "$LOG_FILE" ]; then
      echo "thermal-probe: cannot read the log file" >&2
      exit 4
    fi
    extract < "$LOG_FILE" > "$WORK/events" || { echo "thermal-probe: cannot read the log file" >&2; exit 4; }
    ;;
  stdin)
    extract > "$WORK/events" || { echo "thermal-probe: cannot read standard input" >&2; exit 4; }
    ;;
  live)
    if ! /usr/bin/pmset -g log > "$WORK/log" 2>/dev/null; then
      echo "thermal-probe: pmset -g log failed" >&2
      exit 4
    fi
    extract < "$WORK/log" > "$WORK/events" || { echo "thermal-probe: cannot read the power log" >&2; exit 4; }
    rm -f "$WORK/log"
    ;;
esac

recognised="$(awk -F '\t' '$1 == "R" { print $2 }' "$WORK/events")"
if [ -z "$recognised" ] || [ "$recognised" -eq 0 ]; then
  printf 'format\tunrecognised\n'
  exit 3
fi

signals=0; sleeps=0; related=0
: > "$WORK/out"
while IFS="$(printf '\t')" read -r tag kind flag stamp; do
  [ "$tag" = "E" ] || continue
  # a numeric format, so the conversion does not depend on the system language
  epoch="$(/bin/date -j -f '%Y-%m-%d %H:%M:%S %z' "$stamp" '+%s' 2>/dev/null)"
  case "$epoch" in
    ''|*[!0-9]*) echo "thermal-probe: cannot convert a timestamp in the log" >&2; exit 4 ;;
  esac
  if [ -n "$SINCE" ] && [ "$epoch" -le "$SINCE" ]; then continue; fi
  case "$kind" in
    signal)          signals=$((signals + 1)); printf 'signal\t%s\t%s\n' "$epoch" "$flag" >> "$WORK/out" ;;
    emergency_sleep) sleeps=$((sleeps + 1));   printf 'emergency_sleep\t%s\n' "$epoch" >> "$WORK/out" ;;
    related)         related=$((related + 1)); printf 'related\t%s\n' "$epoch" >> "$WORK/out" ;;
  esac
done < "$WORK/events"

printf 'format\trecognised\n'
cat "$WORK/out"
printf 'summary\t%s\t%s\t%s\n' "$signals" "$sleeps" "$related"
exit 0
