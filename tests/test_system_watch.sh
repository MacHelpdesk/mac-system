#!/bin/bash
# test_system_watch — one run of system-watch.sh: when it reads the power log, what it
# records, when it reports, and what the report holds.
#
# Every input is stubbed through the MAC_SYSTEM_* variables and lives in a temporary
# directory: the configuration directory, the boot and wake times, the time of the run,
# the power log, the reports folder, the process listing and the notification command.
# Nothing on the real Mac is read except the scripts under test.

set -u
cd "$(dirname "$0")/.." || exit 2
P="$PWD/plugin/scripts/system-watch.sh"
FX="$PWD/tests/fixtures"
TAB="$(printf '\t')"

pass=0; fail=0
ok()  { pass=$((pass+1)); }
bad() { fail=$((fail+1)); echo "FAIL: $1"; }
eq()  { if [ "$2" = "$3" ]; then ok; else bad "$1: expected [$2] got [$3]"; fi; }
yes() { if eval "$2"; then ok; else bad "$1"; fi; }

ROOT="$(mktemp -d "${TMPDIR:-/tmp}/system-watch-test.XXXXXX")" || exit 2
trap 'rm -rf "$ROOT"' EXIT
mkdir -p "$ROOT/home" "$ROOT/empty-reports/Retired"

# mtime PATH EPOCH: set the modification time of a file or folder
mtime() { TZ=UTC touch -t "$(TZ=UTC /bin/date -j -f '%s' "$2" '+%Y%m%d%H%M.%S')" "$1"; }

cat > "$ROOT/ps.txt" <<'EOF'
 85.0 alpha
 40.5 Beta Helper
 12.0 gamma
  3.0 delta
  1.0 epsilon
  0.5 zeta
  0.0 eta
EOF

# Notification stubs. Each records its two arguments in <configuration directory>/calls.
cat > "$ROOT/notify-ok" <<'EOF'
#!/bin/bash
printf '%s\n%s\n' "$1" "$2" >> "$MAC_SYSTEM_CONFIG_DIR/calls"
exit 0
EOF
cat > "$ROOT/notify-fail" <<'EOF'
#!/bin/bash
printf '%s\n%s\n' "$1" "$2" >> "$MAC_SYSTEM_CONFIG_DIR/calls"
exit 1
EOF
cat > "$ROOT/notify-needs-pending" <<'EOF'
#!/bin/bash
printf '%s\n%s\n' "$1" "$2" >> "$MAC_SYSTEM_CONFIG_DIR/calls"
[ -s "$MAC_SYSTEM_CONFIG_DIR/pending-report" ]
EOF
chmod 755 "$ROOT/notify-ok" "$ROOT/notify-fail" "$ROOT/notify-needs-pending"

# wrun CONF [KEY=VALUE...]: one run with the defaults below, each overridable; exit code in RC
wrun() {
  local conf="$1"; shift
  env -i PATH="$PATH" HOME="$ROOT/home" TMPDIR="${TMPDIR:-/tmp}" \
    MAC_SYSTEM_CONFIG_DIR="$conf" MAC_SYSTEM_BOOT=2000 MAC_SYSTEM_WAKE=2500 MAC_SYSTEM_NOW=4000 \
    MAC_SYSTEM_POWER_LOG="$FX/power-log-quiet.txt" MAC_SYSTEM_REPORTS_DIR="$ROOT/empty-reports" \
    MAC_SYSTEM_PS_FILE="$ROOT/ps.txt" MAC_SYSTEM_NOTIFY_CMD="$ROOT/notify-ok" "$@" \
    /bin/bash "$P" >/dev/null 2>&1
  RC=$?
}
# sget CONF KEY: the value stored under KEY in the state file
sget() { awk -F '\t' -v k="$2" '$1 == k { print $2 }' "$1/state" 2>/dev/null; }
n=0
# fresh: a new, empty configuration directory; its path in CONF
fresh() { n=$((n+1)); CONF="$ROOT/conf$n"; }
# base: a configuration directory after one earlier run that reported nothing
# (boot 2000, wake 2500, last_run 4000, a quiet power log)
base() { fresh; wrun "$CONF"; rm -f "$CONF/calls"; }
called() { [ -f "$1/calls" ] && echo yes || echo no; }
pending() { [ -f "$1/pending-report" ] && echo written || echo absent; }

# spec-example: system-watch-agent / when the log is read
fresh; wrun "$CONF" MAC_SYSTEM_NOW=9000
eq "no state: last_log_read" "9000" "$(sget "$CONF" last_log_read)"
eq "no state: boot and wake stored" "2000 2500" "$(sget "$CONF" boot) $(sget "$CONF" wake)"
eq "no state: last_run" "9000" "$(sget "$CONF" last_run)"
FIRST="$CONF"
fresh; cp -R "$FIRST/." "$CONF"; wrun "$CONF" MAC_SYSTEM_NOW=9600
eq "nothing changed: last_log_read is kept" "9000" "$(sget "$CONF" last_log_read)"
eq "nothing changed: boot and wake" "2000 2500" "$(sget "$CONF" boot) $(sget "$CONF" wake)"
eq "nothing changed: last_run moves on" "9600" "$(sget "$CONF" last_run)"
fresh; cp -R "$FIRST/." "$CONF"; wrun "$CONF" MAC_SYSTEM_NOW=9600 MAC_SYSTEM_WAKE=3000
eq "wake changed: last_log_read" "9600" "$(sget "$CONF" last_log_read)"
eq "wake changed: boot and wake" "2000 3000" "$(sget "$CONF" boot) $(sget "$CONF" wake)"
fresh; cp -R "$FIRST/." "$CONF"; wrun "$CONF" MAC_SYSTEM_NOW=9600 MAC_SYSTEM_BOOT=4000 MAC_SYSTEM_WAKE=4100
eq "boot changed: last_log_read" "9600" "$(sget "$CONF" last_log_read)"
eq "boot changed: boot and wake" "4000 4100" "$(sget "$CONF" boot) $(sget "$CONF" wake)"

# spec-example: system-watch-agent / log status values
fresh; wrun "$CONF" MAC_SYSTEM_POWER_LOG="$FX/power-log-prose.txt"
eq "prose: log_status" "unrecognised" "$(sget "$CONF" log_status)"
eq "prose: pending report" "absent" "$(pending "$CONF")"
eq "prose: exit" "0" "$RC"
eq "prose: a snapshot was still recorded" "5" "$(grep -c . "$CONF/snapshots.tsv" 2>/dev/null)"
fresh; wrun "$CONF" MAC_SYSTEM_POWER_LOG="$ROOT/no-such-log.txt"
eq "missing log: log_status" "unreadable" "$(sget "$CONF" log_status)"
eq "missing log: pending report" "absent" "$(pending "$CONF")"
eq "missing log: exit" "0" "$RC"
fresh; wrun "$CONF"
eq "quiet log: log_status" "ok" "$(sget "$CONF" log_status)"
eq "quiet log: pending report" "absent" "$(pending "$CONF")"
eq "quiet log: exit" "0" "$RC"

# spec-example: system-watch-agent / five lines from seven processes
fresh; wrun "$CONF" MAC_SYSTEM_NOW=9000
eq "snapshot lines" "9000${TAB}85.0${TAB}alpha
9000${TAB}40.5${TAB}Beta Helper
9000${TAB}12.0${TAB}gamma
9000${TAB}3.0${TAB}delta
9000${TAB}1.0${TAB}epsilon" "$(cat "$CONF/snapshots.tsv" 2>/dev/null)"

# spec-example: system-watch-agent / only the last 36 runs are kept
fresh; mkdir -p "$CONF"
i=1; while [ "$i" -le 36 ]; do printf '%s\t1.0\tearlier\n' "$((i * 100))" >> "$CONF/snapshots.tsv"; i=$((i+1)); done
wrun "$CONF" MAC_SYSTEM_NOW=9000
eq "distinct times kept" "36" "$(cut -f1 "$CONF/snapshots.tsv" 2>/dev/null | sort -u | grep -c .)"
eq "the oldest time is gone" "0" "$(grep -c "^100${TAB}" "$CONF/snapshots.tsv" 2>/dev/null)"
eq "the new time is present" "5" "$(grep -c "^9000${TAB}" "$CONF/snapshots.tsv" 2>/dev/null)"

# spec-example: system-watch-agent / which results are reported
PANIC="$ROOT/panic-reports"; mkdir -p "$PANIC/Retired"; : > "$PANIC/a.panic"; mtime "$PANIC/a.panic" 5000
base; wrun "$CONF" MAC_SYSTEM_NOW=9000 MAC_SYSTEM_WAKE=3000 MAC_SYSTEM_POWER_LOG="$FX/power-log-signal-and-sleep.txt"
eq "one thermal emergency sleep: pending report" "written" "$(pending "$CONF")"
eq "one thermal emergency sleep: notification" "yes" "$(called "$CONF")"
base; wrun "$CONF" MAC_SYSTEM_NOW=9000 MAC_SYSTEM_WAKE=3000 MAC_SYSTEM_POWER_LOG="$FX/power-log-two-signals.txt"
eq "two ignored signals: pending report" "absent" "$(pending "$CONF")"
eq "two ignored signals: notification" "no" "$(called "$CONF")"
eq "two ignored signals: the count is stored" "2" "$(sget "$CONF" signals)"
base; wrun "$CONF" MAC_SYSTEM_NOW=9000 MAC_SYSTEM_WAKE=3000 MAC_SYSTEM_POWER_LOG="$FX/power-log-related.txt"
eq "two related lines: pending report" "absent" "$(pending "$CONF")"
eq "two related lines: notification" "no" "$(called "$CONF")"
eq "two related lines: the count is stored" "2" "$(sget "$CONF" related)"
base; wrun "$CONF" MAC_SYSTEM_NOW=9000 MAC_SYSTEM_BOOT=8000 MAC_SYSTEM_WAKE=8000 MAC_SYSTEM_REPORTS_DIR="$PANIC"
eq "self-reboot: verdict stored" "self-reboot" "$(sget "$CONF" reboot_verdict)"
eq "self-reboot: pending report" "written" "$(pending "$CONF")"
eq "self-reboot: notification" "yes" "$(called "$CONF")"
base; wrun "$CONF" MAC_SYSTEM_NOW=9000 MAC_SYSTEM_BOOT=8000 MAC_SYSTEM_WAKE=8000
eq "user-reboot: verdict stored" "user-reboot" "$(sget "$CONF" reboot_verdict)"
eq "user-reboot: pending report" "absent" "$(pending "$CONF")"
eq "user-reboot: notification" "no" "$(called "$CONF")"
base; wrun "$CONF" MAC_SYSTEM_NOW=9000 MAC_SYSTEM_BOOT=8000 MAC_SYSTEM_WAKE=8000 MAC_SYSTEM_REPORTS_DIR="$ROOT/no-such-reports"
eq "undetermined: verdict stored" "undetermined" "$(sget "$CONF" reboot_verdict)"
eq "undetermined: pending report" "absent" "$(pending "$CONF")"
eq "undetermined: notification" "no" "$(called "$CONF")"
fresh; wrun "$CONF" MAC_SYSTEM_REPORTS_DIR="$PANIC"
eq "first run: verdict stored" "first-run" "$(sget "$CONF" reboot_verdict)"
eq "first run: pending report" "absent" "$(pending "$CONF")"
eq "first run: notification" "no" "$(called "$CONF")"
fresh; wrun "$CONF" MAC_SYSTEM_POWER_LOG="$FX/power-log-signal-and-sleep.txt"
eq "first run with an old thermal emergency sleep: pending report" "absent" "$(pending "$CONF")"
eq "first run with an old thermal emergency sleep: notification" "no" "$(called "$CONF")"
eq "first run with an old thermal emergency sleep: stored as reported" "978307280" "$(sget "$CONF" last_reported_sleep)"

# spec-example: system-watch-agent / report text and order
SLEEP_TEXT='系統在睡眠期間記了 2 次過熱緊急睡眠。在 Claude Code 輸入 /mac-system:thermal-diagnose 看詳情。'
REBOOT_TEXT='Mac 在上次開機前自己重開過（找到 panic 報告）。在 Claude Code 輸入 /mac-system:reboot-diagnose 看詳情。'
base; wrun "$CONF" MAC_SYSTEM_NOW=9000 MAC_SYSTEM_WAKE=3000 MAC_SYSTEM_POWER_LOG="$FX/power-log-two-sleeps.txt" MAC_SYSTEM_NOTIFY_CMD="$ROOT/notify-needs-pending"
eq "two sleeps: pending report" "$SLEEP_TEXT" "$(cat "$CONF/pending-report" 2>/dev/null)"
eq "two sleeps: the pending report existed when the notification was sent" "sent" "$(sget "$CONF" notify_status)"
eq "two sleeps: title and text given to the notification" "mac-system
$SLEEP_TEXT" "$(cat "$CONF/calls" 2>/dev/null)"
base; wrun "$CONF" MAC_SYSTEM_NOW=9000 MAC_SYSTEM_BOOT=8000 MAC_SYSTEM_WAKE=8000 MAC_SYSTEM_REPORTS_DIR="$PANIC" MAC_SYSTEM_NOTIFY_CMD="$ROOT/notify-fail"
eq "failed notification: pending report" "$REBOOT_TEXT" "$(cat "$CONF/pending-report" 2>/dev/null)"
eq "failed notification: notify_status" "failed" "$(sget "$CONF" notify_status)"
eq "failed notification: exit" "0" "$RC"
base; printf '%s\n' 'an earlier line' > "$CONF/pending-report"
wrun "$CONF" MAC_SYSTEM_NOW=9000 MAC_SYSTEM_BOOT=8000 MAC_SYSTEM_WAKE=8000 MAC_SYSTEM_REPORTS_DIR="$PANIC"
eq "existing pending report: the new line is appended" "an earlier line
$REBOOT_TEXT" "$(cat "$CONF/pending-report" 2>/dev/null)"
eq "existing pending report: notify_status" "sent" "$(sget "$CONF" notify_status)"

# spec-example: system-watch-agent / three runs over a growing log
base
wrun "$CONF" MAC_SYSTEM_NOW=5000 MAC_SYSTEM_WAKE=3000 MAC_SYSTEM_POWER_LOG="$FX/power-log-signal-and-sleep.txt"
yes "run 1 reports one thermal emergency sleep" 'grep -q "1 次過熱緊急睡眠" "$CONF/pending-report" 2>/dev/null'
rm -f "$CONF/pending-report" "$CONF/calls"
wrun "$CONF" MAC_SYSTEM_NOW=6000 MAC_SYSTEM_WAKE=3100 MAC_SYSTEM_POWER_LOG="$FX/power-log-signal-and-sleep.txt"
eq "run 2: the log was read again" "6000" "$(sget "$CONF" last_log_read)"
eq "run 2: pending report" "absent" "$(pending "$CONF")"
eq "run 2: notification" "no" "$(called "$CONF")"
wrun "$CONF" MAC_SYSTEM_NOW=7000 MAC_SYSTEM_WAKE=3200 MAC_SYSTEM_POWER_LOG="$FX/power-log-growing.txt"
yes "run 3 reports the one new thermal emergency sleep" 'grep -q "1 次過熱緊急睡眠" "$CONF/pending-report" 2>/dev/null'
eq "run 3: one line" "1" "$(grep -c . "$CONF/pending-report" 2>/dev/null)"

# spec-example: system-watch-agent / summary without the report's name
MARK="$ROOT/marked-reports"; mkdir -p "$MARK/Retired"; : > "$MARK/HOSTMARKER-machine.panic"; mtime "$MARK/HOSTMARKER-machine.panic" 5000
base
eq "the earlier run stored last_run" "4000" "$(sget "$CONF" last_run)"
wrun "$CONF" MAC_SYSTEM_NOW=9000 MAC_SYSTEM_BOOT=8000 MAC_SYSTEM_WAKE=8000 MAC_SYSTEM_REPORTS_DIR="$MARK"
eq "one summary file" "1" "$(ls "$CONF/records" 2>/dev/null | grep -c .)"
SUMMARY="$CONF/records/$(ls "$CONF/records" 2>/dev/null | sed -n 1p)"
yes "the summary's name ends in _system-watch.md" 'case "$SUMMARY" in *_system-watch.md) true ;; *) false ;; esac'
eq "the summary says a panic report was found" "1" "$(grep -c -x 'panic report: found' "$SUMMARY" 2>/dev/null)"
eq "the summary does not name the report" "0" "$(grep -c 'HOSTMARKER' "$SUMMARY" 2>/dev/null)"
eq "the summary does not hold the reports folder's path" "0" "$(grep -c -F "$MARK" "$SUMMARY" 2>/dev/null)"
eq "the pending report does not name the report" "0" "$(grep -c 'HOSTMARKER' "$CONF/pending-report" 2>/dev/null)"
eq "the pending report does not hold the reports folder's path" "0" "$(grep -c -F "$MARK" "$CONF/pending-report" 2>/dev/null)"
eq "the reports folder still holds only the original file" "HOSTMARKER-machine.panic Retired" "$(ls -A "$MARK" | tr '\n' ' ' | sed 's/ $//')"
eq "nothing was copied into the configuration directory" "0" "$(find "$CONF" -name '*.panic' | grep -c .)"
yes "the summary holds the snapshots" 'grep -q "Beta Helper" "$SUMMARY" 2>/dev/null'

# spec-example: system-watch-agent / fresh and stale locks
base; cp "$CONF/state" "$ROOT/state-before"; cp "$CONF/snapshots.tsv" "$ROOT/snap-before"
mkdir "$CONF/lock"; mtime "$CONF/lock" 8940
wrun "$CONF" MAC_SYSTEM_NOW=9000 MAC_SYSTEM_WAKE=3000
eq "fresh lock: exit" "0" "$RC"
yes "fresh lock: the state file is unchanged" 'cmp -s "$CONF/state" "$ROOT/state-before"'
yes "fresh lock: the snapshots are unchanged" 'cmp -s "$CONF/snapshots.tsv" "$ROOT/snap-before"'
yes "fresh lock: the lock is still present" '[ -d "$CONF/lock" ]'
base; mkdir "$CONF/lock"; mtime "$CONF/lock" 7200
wrun "$CONF" MAC_SYSTEM_NOW=9000 MAC_SYSTEM_WAKE=3000
eq "stale lock: the run proceeds" "9000" "$(sget "$CONF" last_run)"
yes "stale lock: the lock is removed" '[ ! -e "$CONF/lock" ]'
base
wrun "$CONF" MAC_SYSTEM_NOW=9000 MAC_SYSTEM_WAKE=3000
eq "no lock: the run proceeds" "9000" "$(sget "$CONF" last_run)"
yes "no lock: the lock is removed" '[ ! -e "$CONF/lock" ]'

# Not spec examples: cases the examples do not list.
# The first read of the log fails; a later read succeeds. What is in the log then is still
# from before the agent could read it, so it is stored as reported, not announced.
fresh; wrun "$CONF" MAC_SYSTEM_POWER_LOG="$FX/power-log-prose.txt"
eq "failed first read: nothing is stored as reported yet" "" "$(sget "$CONF" last_reported_sleep)"
wrun "$CONF" MAC_SYSTEM_NOW=9000 MAC_SYSTEM_WAKE=3000 MAC_SYSTEM_POWER_LOG="$FX/power-log-signal-and-sleep.txt"
eq "first successful read: pending report" "absent" "$(pending "$CONF")"
eq "first successful read: stored as reported" "978307280" "$(sget "$CONF" last_reported_sleep)"
# The pending report cannot be written: the event is not marked as reported, the
# notification is not sent, and the next run reports it.
base; mkdir "$CONF/pending-report"
wrun "$CONF" MAC_SYSTEM_NOW=9000 MAC_SYSTEM_WAKE=3000 MAC_SYSTEM_POWER_LOG="$FX/power-log-signal-and-sleep.txt"
eq "unwritable pending report: the event is not marked as reported" "0" "$(sget "$CONF" last_reported_sleep)"
eq "unwritable pending report: notification" "no" "$(called "$CONF")"
eq "unwritable pending report: notify_status" "failed" "$(sget "$CONF" notify_status)"
eq "unwritable pending report: exit" "0" "$RC"
rmdir "$CONF/pending-report"
wrun "$CONF" MAC_SYSTEM_NOW=9600 MAC_SYSTEM_WAKE=3100 MAC_SYSTEM_POWER_LOG="$FX/power-log-signal-and-sleep.txt"
yes "unwritable pending report: the next run reports the event" 'grep -q "1 次過熱緊急睡眠" "$CONF/pending-report" 2>/dev/null'
# A thermal emergency sleep and a self-reboot in the same run: two lines, one notification.
base; wrun "$CONF" MAC_SYSTEM_NOW=9000 MAC_SYSTEM_BOOT=8000 MAC_SYSTEM_WAKE=8000 MAC_SYSTEM_REPORTS_DIR="$PANIC" MAC_SYSTEM_POWER_LOG="$FX/power-log-signal-and-sleep.txt"
eq "sleep and reboot together: two lines" "2" "$(grep -c . "$CONF/pending-report" 2>/dev/null)"
eq "sleep and reboot together: one notification" "3" "$(grep -c . "$CONF/calls" 2>/dev/null)"
# The same self-reboot is not reported again when the wake time changes later.
rm -f "$CONF/pending-report" "$CONF/calls"
wrun "$CONF" MAC_SYSTEM_NOW=9600 MAC_SYSTEM_BOOT=8000 MAC_SYSTEM_WAKE=8100 MAC_SYSTEM_REPORTS_DIR="$PANIC" MAC_SYSTEM_POWER_LOG="$FX/power-log-signal-and-sleep.txt"
eq "same boot later: pending report" "absent" "$(pending "$CONF")"
# The state file is replaced in one step: no temporary file is left behind.
eq "no temporary state file is left" "0" "$(ls "$CONF" | grep -c 'tmp')"

echo "test_system_watch: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
