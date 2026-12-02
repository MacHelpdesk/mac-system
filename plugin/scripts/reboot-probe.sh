#!/bin/bash
# reboot-probe — decide whether the current boot followed a reboot the Mac made on its own.
#
#   reboot-probe.sh [--boot EPOCH] [--previous-boot EPOCH|none] [--since EPOCH] [--reports-dir DIR]
#
#   --boot           the current boot time; default the "sec" field of kern.boottime
#   --previous-boot  the boot time stored by the previous run; default none
#   --since          only reports modified after this time count; default the previous boot time
#   --reports-dir    default /Library/Logs/DiagnosticReports; its Retired subfolder is read too
#
# Standard output is tab-separated, one record per line:
#
#   rebooted      no | yes | first-run
#   panic_report  found <path> | none | unreadable      (only when rebooted is yes)
#   reset_record  present | absent | unreadable         (only when rebooted is yes)
#   verdict       no-reboot | first-run | self-reboot | user-reboot | undetermined
#
# The verdict comes from the panic reports alone:
#   a file ending in .panic, newer than --since, in the folder or in Retired  -> self-reboot
#   the folders can be listed and hold no such file                           -> user-reboot
#   the folder is missing or cannot be listed                                 -> undetermined
# The reset record is reported and never used for the verdict: which of its fields
# separates a normal restart from a self-reboot has not been established.
#
# Exit codes: 0 a verdict was printed, 2 usage error.
#
# The probe only lists folders and reads modification times in a numeric form. It never
# changes permissions, never runs anything with elevated rights, and never reads or copies
# a report. The path it prints stays on this Mac: callers must not write it into a record.

set -u

BOOT=""
PREVIOUS="none"
SINCE=""
DIR="/Library/Logs/DiagnosticReports"

usage() {
  echo "usage: reboot-probe.sh [--boot EPOCH] [--previous-boot EPOCH|none] [--since EPOCH] [--reports-dir DIR]" >&2
  exit 2
}
is_number() { case "$1" in ''|*[!0-9]*) return 1 ;; esac; return 0; }

while [ $# -gt 0 ]; do
  case "$1" in
    --boot)          [ $# -ge 2 ] && is_number "$2" || usage; BOOT="$2"; shift 2 ;;
    --previous-boot) [ $# -ge 2 ] || usage
                     if [ "$2" != "none" ]; then is_number "$2" || usage; fi
                     PREVIOUS="$2"; shift 2 ;;
    --since)         [ $# -ge 2 ] && is_number "$2" || usage; SINCE="$2"; shift 2 ;;
    --reports-dir)   [ $# -ge 2 ] && [ -n "$2" ] || usage; DIR="$2"; shift 2 ;;
    *) usage ;;
  esac
done

if [ -z "$BOOT" ]; then
  # "{ sec = 1700000000, usec = 0 } <date text>": only the sec field is read, because the
  # date text that follows it changes with the system language.
  BOOT="$(/usr/sbin/sysctl -n kern.boottime 2>/dev/null | sed -n 's/^{ sec = \([0-9][0-9]*\),.*/\1/p')"
  if ! is_number "$BOOT"; then
    echo "reboot-probe: cannot read the boot time" >&2
    exit 2
  fi
fi

if [ "$PREVIOUS" = "none" ]; then
  printf 'rebooted\tfirst-run\n'
  printf 'verdict\tfirst-run\n'
  exit 0
fi
if [ "$BOOT" = "$PREVIOUS" ]; then
  printf 'rebooted\tno\n'
  printf 'verdict\tno-reboot\n'
  exit 0
fi
printf 'rebooted\tyes\n'
[ -n "$SINCE" ] || SINCE="$PREVIOUS"

# can_list DIR: the folder exists and its entries can be listed
can_list() { [ -d "$1" ] && ls "$1" >/dev/null 2>&1; }

# newest DIR PATTERN [named]: print "<mtime><TAB><path>" of the newest regular file directly
# in DIR whose name matches PATTERN and whose modification time is after SINCE; nothing
# when there is none. With "named", files whose name starts with a dot are left out.
# find matches hidden files too, and stat prints the time as a number.
newest() {
  find "$1" -maxdepth 1 -type f -name "$2" -exec stat -f '%m%t%N' {} + 2>/dev/null |
    awk -F '\t' -v since="$SINCE" -v named="${3:-}" '
      { name = $2; sub(/.*\//, "", name) }
      named == "named" && substr(name, 1, 1) == "." { next }
      $1 + 0 > since + 0 && $1 + 0 > best + 0 { best = $1; line = $0 }
      END { if (line != "") print line }'
}

if ! can_list "$DIR"; then
  printf 'panic_report\tunreadable\n'
  printf 'reset_record\tunreadable\n'
  printf 'verdict\tundetermined\n'
  exit 0
fi

retired_blocked=0
folders="$DIR"
if [ -e "$DIR/Retired" ]; then
  if can_list "$DIR/Retired"; then folders="$DIR
$DIR/Retired"; else retired_blocked=1; fi
fi

best_time=0; best_path=""; hidden_path=""; reset_found=0
old_ifs="$IFS"; IFS='
'
for folder in $folders; do
  IFS="$old_ifs"
  # macOS leaves a hidden .contents.panic in the folder: a short list of the files of a
  # panic, not the report. It counts as evidence, and a named report is preferred as the path.
  hit="$(newest "$folder" '*.panic' named)"
  if [ -n "$hit" ]; then
    t="${hit%%	*}"; p="${hit#*	}"
    if [ "$t" -gt "$best_time" ]; then best_time="$t"; best_path="$p"; fi
  elif [ -z "$hidden_path" ]; then
    hit="$(newest "$folder" '*.panic')"
    [ -n "$hit" ] && hidden_path="${hit#*	}"
  fi
  [ -n "$(newest "$folder" 'ResetCounter-*.diag')" ] && reset_found=1
done
IFS="$old_ifs"
[ -n "$best_path" ] || best_path="$hidden_path"

if [ -n "$best_path" ]; then
  printf 'panic_report\tfound\t%s\n' "$best_path"
elif [ "$retired_blocked" -eq 1 ]; then
  printf 'panic_report\tunreadable\n'
else
  printf 'panic_report\tnone\n'
fi

if [ "$reset_found" -eq 1 ]; then
  printf 'reset_record\tpresent\n'
elif [ "$retired_blocked" -eq 1 ]; then
  printf 'reset_record\tunreadable\n'
else
  printf 'reset_record\tabsent\n'
fi

if [ -n "$best_path" ]; then
  printf 'verdict\tself-reboot\n'
elif [ "$retired_blocked" -eq 1 ]; then
  printf 'verdict\tundetermined\n'
else
  printf 'verdict\tuser-reboot\n'
fi
exit 0
