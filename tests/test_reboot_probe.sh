#!/bin/bash
# test_reboot_probe — reboot-probe.sh decides from the boot time and the panic reports
# whether the current boot followed a reboot the Mac made on its own.
#
# The reports folder is built in a temporary directory: empty .panic and ResetCounter
# files with chosen modification times. No tracked file carries those extensions, which
# .gitignore blocks.

set -u
cd "$(dirname "$0")/.." || exit 2
P=plugin/scripts/reboot-probe.sh
TAB="$(printf '\t')"

pass=0; fail=0
ok()  { pass=$((pass+1)); }
bad() { fail=$((fail+1)); echo "FAIL: $1"; }
eq()  { if [ "$2" = "$3" ]; then ok; else bad "$1: expected [$2] got [$3]"; fi; }

ROOT="$(mktemp -d "${TMPDIR:-/tmp}/reboot-probe-test.XXXXXX")" || exit 2
cleanup() { chmod 700 "$ROOT"/locked 2>/dev/null; rm -rf "$ROOT"; }
trap cleanup EXIT

# newdir NAME: an empty reports folder with a Retired subfolder; prints its path
newdir() { mkdir -p "$ROOT/$1/Retired"; printf '%s' "$ROOT/$1"; }
# mkfile PATH EPOCH: an empty file whose modification time is EPOCH
mkfile() {
  : > "$1"
  TZ=UTC touch -t "$(TZ=UTC /bin/date -j -f '%s' "$2" '+%Y%m%d%H%M.%S')" "$1"
  [ "$(stat -f '%m' "$1")" = "$2" ] || bad "could not set the modification time of $1"
}
# run ARGS...: standard output in OUT, exit code in RC
run() { OUT="$(/bin/bash "$P" "$@" 2>/dev/null)"; RC=$?; }
# rec KEY: the record that starts with KEY
rec() { printf '%s\n' "$OUT" | awk -F '\t' -v k="$1" '$1 == k'; }
REBOOTED="--boot 2000 --previous-boot 1000 --since 4000"

# spec-example: reboot-probe / boot time comparisons
D="$(newdir compare)"
run --boot 1000 --previous-boot 1000 --reports-dir "$D"
eq "same boot time: rebooted" "rebooted${TAB}no" "$(rec rebooted)"
eq "same boot time: verdict" "verdict${TAB}no-reboot" "$(rec verdict)"
run --boot 2000 --previous-boot none --reports-dir "$D"
eq "no previous boot time: rebooted" "rebooted${TAB}first-run" "$(rec rebooted)"
eq "no previous boot time: verdict" "verdict${TAB}first-run" "$(rec verdict)"

# spec-example: reboot-probe / panic report in the folder or in Retired
D="$(newdir p1)"; mkfile "$D/a.panic" 5000
run $REBOOTED --reports-dir "$D"
eq "panic in the folder: rebooted" "rebooted${TAB}yes" "$(rec rebooted)"
eq "panic in the folder: panic_report" "panic_report${TAB}found${TAB}$D/a.panic" "$(rec panic_report)"
eq "panic in the folder: verdict" "verdict${TAB}self-reboot" "$(rec verdict)"
D="$(newdir p2)"; mkfile "$D/Retired/b.panic" 5000
run $REBOOTED --reports-dir "$D"
eq "panic in Retired: panic_report" "panic_report${TAB}found${TAB}$D/Retired/b.panic" "$(rec panic_report)"
eq "panic in Retired: verdict" "verdict${TAB}self-reboot" "$(rec verdict)"
D="$(newdir p3)"; mkfile "$D/a.panic" 3000
run $REBOOTED --reports-dir "$D"
eq "old panic: panic_report" "panic_report${TAB}none" "$(rec panic_report)"
eq "old panic: verdict" "verdict${TAB}user-reboot" "$(rec verdict)"
D="$(newdir p4)"
run $REBOOTED --reports-dir "$D"
eq "no panic: panic_report" "panic_report${TAB}none" "$(rec panic_report)"
eq "no panic: verdict" "verdict${TAB}user-reboot" "$(rec verdict)"
D="$(newdir p5)"; mkfile "$D/a.panic" 5000; mkfile "$D/Retired/b.panic" 6000
run $REBOOTED --reports-dir "$D"
eq "two panics: the newest is reported" "panic_report${TAB}found${TAB}$D/Retired/b.panic" "$(rec panic_report)"
eq "two panics: verdict" "verdict${TAB}self-reboot" "$(rec verdict)"

# spec-example: reboot-probe / missing and unlistable folders
run $REBOOTED --reports-dir "$ROOT/does-not-exist"
eq "missing folder: panic_report" "panic_report${TAB}unreadable" "$(rec panic_report)"
eq "missing folder: verdict" "verdict${TAB}undetermined" "$(rec verdict)"
eq "missing folder: exit" "0" "$RC"
mkdir -p "$ROOT/locked"; mkfile "$ROOT/locked/a.panic" 5000; chmod 000 "$ROOT/locked"
run $REBOOTED --reports-dir "$ROOT/locked"
eq "unlistable folder: panic_report" "panic_report${TAB}unreadable" "$(rec panic_report)"
eq "unlistable folder: verdict" "verdict${TAB}undetermined" "$(rec verdict)"
eq "unlistable folder: exit" "0" "$RC"
eq "unlistable folder: its mode is not changed" "0" "$(stat -f '%Lp' "$ROOT/locked")"
chmod 700 "$ROOT/locked"

# spec-example: reboot-probe / reset record does not change the verdict
D="$(newdir r1)"; mkfile "$D/ResetCounter-x.diag" 5000
run $REBOOTED --reports-dir "$D"
eq "new reset record: reset_record" "reset_record${TAB}present" "$(rec reset_record)"
eq "new reset record: verdict" "verdict${TAB}user-reboot" "$(rec verdict)"
D="$(newdir r2)"; mkfile "$D/ResetCounter-x.diag" 3000
run $REBOOTED --reports-dir "$D"
eq "old reset record: reset_record" "reset_record${TAB}absent" "$(rec reset_record)"
eq "old reset record: verdict" "verdict${TAB}user-reboot" "$(rec verdict)"
D="$(newdir r3)"; mkfile "$D/ResetCounter-x.diag" 5000; mkfile "$D/a.panic" 5000
run $REBOOTED --reports-dir "$D"
eq "reset record and panic: reset_record" "reset_record${TAB}present" "$(rec reset_record)"
eq "reset record and panic: verdict" "verdict${TAB}self-reboot" "$(rec verdict)"

# spec-example: reboot-probe / hidden file and named report
D="$(newdir hidden)"; mkfile "$D/.contents.panic" 5000
run $REBOOTED --reports-dir "$D"
eq "hidden panic file alone: panic_report" "panic_report${TAB}found${TAB}$D/.contents.panic" "$(rec panic_report)"
eq "hidden panic file alone: verdict" "verdict${TAB}self-reboot" "$(rec verdict)"
D="$(newdir hidden2)"; mkfile "$D/.contents.panic" 6000; mkfile "$D/Retired/b.panic" 5000
run $REBOOTED --reports-dir "$D"
eq "hidden and named: the named report is the path" "panic_report${TAB}found${TAB}$D/Retired/b.panic" "$(rec panic_report)"
eq "hidden and named: verdict" "verdict${TAB}self-reboot" "$(rec verdict)"
# Not spec examples.
# A file name with spaces is reported whole.
D="$(newdir spaces)"; mkfile "$D/some report.panic" 5000
run $REBOOTED --reports-dir "$D"
eq "name with a space: panic_report" "panic_report${TAB}found${TAB}$D/some report.panic" "$(rec panic_report)"
# Without --boot the probe reads the boot time from the system.
run --previous-boot none --reports-dir "$ROOT/p4"
eq "boot time from the system: verdict" "verdict${TAB}first-run" "$(rec verdict)"
eq "boot time from the system: exit" "0" "$RC"
run --no-such-option
eq "unknown option: exit" "2" "$RC"
run --boot abc --previous-boot 1000
eq "boot time must be a number: exit" "2" "$RC"

echo "test_reboot_probe: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
