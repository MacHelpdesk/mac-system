#!/bin/bash
# system-watch — one run of the mac-system agent.
#
# launchd starts it every ten minutes and at login. A run:
#   1. takes a lock, so two runs never overlap;
#   2. records the five busiest processes (name and CPU share only);
#   3. reads the power log, but only when the Mac slept or rebooted since the last run;
#   4. asks the reboot probe for a verdict, but only when the boot time changed;
#   5. reports in exactly two cases, and never extends this list:
#        - the power log holds a thermal emergency sleep newer than the last one reported;
#        - the reboot probe says self-reboot for a boot time that was not reported before.
#      Reporting means: write a summary under records/, append a line to pending-report,
#      then try a notification. The pending report comes first because the notification
#      may not arrive; the skills announce it the next time the user talks to them.
#
# Recorded and never reported: ignored thermal emergency signals, the related forms of
# Sleep line, a reboot with no panic report, a reboot whose reports cannot be read, and
# whatever is already in the power log the first time the log is read.
#
# Files, all under the configuration directory (default ~/.config/mac-system):
#   state            key<TAB>value per line
#   snapshots.tsv    <time><TAB><cpu %><TAB><process name>, the last 36 runs
#   pending-report   plain text, one line per report
#   records/         one summary per report, YYYY-MM-DDTHHMM±HHMM_system-watch.md
#   lock/            present while a run is in progress
#
# Inputs can be replaced for tests:
#   MAC_SYSTEM_CONFIG_DIR  MAC_SYSTEM_NOW  MAC_SYSTEM_BOOT  MAC_SYSTEM_WAKE
#   MAC_SYSTEM_POWER_LOG   a file to read in place of `pmset -g log`
#   MAC_SYSTEM_REPORTS_DIR a folder to read in place of the diagnostic reports folder
#   MAC_SYSTEM_PS_FILE     a file to read in place of the process listing
#   MAC_SYSTEM_NOTIFY_CMD  an executable called with a title and the text
#
# The run never ends a process, never changes a setting, never copies or names a report,
# and never writes a process's arguments. It exits 0 unless it cannot use its own folder.

set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
CONF="${MAC_SYSTEM_CONFIG_DIR:-$HOME/.config/mac-system}"
STATE="$CONF/state"
SNAP="$CONF/snapshots.tsv"
PENDING="$CONF/pending-report"
LOCK="$CONF/lock"
TAB="$(printf '\t')"

SNAP_TOP=5          # processes per snapshot
SNAP_KEEP=36        # runs kept: six hours at one run every ten minutes
SUMMARY_RUNS=6      # runs shown in a summary
LOCK_STALE=1800     # seconds after which a lock is taken to be left over

is_number() { case "$1" in ''|*[!0-9]*) return 1 ;; esac; return 0; }
# sysctl_sec NAME: the "sec" field of a kernel time value. The date text after it changes
# with the system language and is not read.
sysctl_sec() { /usr/sbin/sysctl -n "$1" 2>/dev/null | sed -n 's/^{ sec = \([0-9][0-9]*\),.*/\1/p'; }

NOW="${MAC_SYSTEM_NOW:-$(/bin/date +%s)}"
is_number "$NOW" || exit 1
mkdir -p "$CONF" 2>/dev/null || exit 1

# --- lock -----------------------------------------------------------------------------
if ! mkdir "$LOCK" 2>/dev/null; then
  locked_at="$(stat -f '%m' "$LOCK" 2>/dev/null)"
  is_number "$locked_at" || exit 0
  [ $((NOW - locked_at)) -lt "$LOCK_STALE" ] && exit 0
  rmdir "$LOCK" 2>/dev/null
  mkdir "$LOCK" 2>/dev/null || exit 0
fi
trap 'rmdir "$LOCK" 2>/dev/null' EXIT

# --- state ----------------------------------------------------------------------------
# sget KEY: the stored value, empty when there is none
sget() { [ -f "$STATE" ] && awk -F '\t' -v k="$1" '$1 == k { print $2; exit }' "$STATE"; }

prev_boot="$(sget boot)"
prev_wake="$(sget wake)"
prev_run="$(sget last_run)"
last_log_read="$(sget last_log_read)"
log_status="$(sget log_status)"
signals="$(sget signals)"
emergency_sleeps="$(sget emergency_sleeps)"
related="$(sget related)"
last_reported_sleep="$(sget last_reported_sleep)"
last_reported_boot="$(sget last_reported_boot)"
reboot_verdict="$(sget reboot_verdict)"
panic_report="$(sget panic_report)"
notify_status="$(sget notify_status)"

BOOT="${MAC_SYSTEM_BOOT:-$(sysctl_sec kern.boottime)}"
WAKE="${MAC_SYSTEM_WAKE:-$(sysctl_sec kern.waketime)}"
is_number "$BOOT" || BOOT=0
is_number "$WAKE" || WAKE=0

read_log=0; ask_reboot=0
if ! is_number "$prev_boot"; then
  read_log=1; ask_reboot=1
else
  [ "$BOOT" != "$prev_boot" ] && { read_log=1; ask_reboot=1; }
  [ "$WAKE" != "$prev_wake" ] && read_log=1
fi

# --- process snapshot -----------------------------------------------------------------
# `ps -c` prints the command name without its path or arguments: some programs carry
# credentials in their arguments.
{
  if [ -n "${MAC_SYSTEM_PS_FILE:-}" ]; then
    cat "$MAC_SYSTEM_PS_FILE" 2>/dev/null
  else
    /bin/ps -Aceo pcpu=,comm= -r 2>/dev/null
  fi
} | awk -v now="$NOW" -v top="$SNAP_TOP" '
  NF >= 2 && n < top { pct = $1; $1 = ""; sub(/^ +/, ""); print now "\t" pct "\t" $0; n++ }
' >> "$SNAP"
if [ -f "$SNAP" ]; then
  awk -F '\t' -v keep="$SNAP_KEEP" '
    NR == FNR { if (!($1 in seen)) { seen[$1] = 1; order[++n] = $1 } next }
    FNR == 1  { for (i = n - keep + 1; i <= n; i++) if (i >= 1) wanted[order[i]] = 1 }
    ($1 in wanted)
  ' "$SNAP" "$SNAP" > "$SNAP.tmp.$$" && mv "$SNAP.tmp.$$" "$SNAP"
  rm -f "$SNAP.tmp.$$"
fi

# --- power log ------------------------------------------------------------------------
new_sleeps=0; newest_sleep=""
if [ "$read_log" -eq 1 ]; then
  if [ -n "${MAC_SYSTEM_POWER_LOG:-}" ]; then
    probe_out="$(/bin/bash "$HERE/thermal-probe.sh" --log "$MAC_SYSTEM_POWER_LOG" 2>/dev/null)"; probe_rc=$?
  else
    probe_out="$(/bin/bash "$HERE/thermal-probe.sh" 2>/dev/null)"; probe_rc=$?
  fi
  last_log_read="$NOW"
  case "$probe_rc" in
    0) log_status="ok" ;;
    3) log_status="unrecognised" ;;
    *) log_status="unreadable" ;;
  esac
  if [ "$log_status" = "ok" ]; then
    signals="$(printf '%s\n' "$probe_out" | awk -F '\t' '$1 == "summary" { print $2 }')"
    emergency_sleeps="$(printf '%s\n' "$probe_out" | awk -F '\t' '$1 == "summary" { print $3 }')"
    related="$(printf '%s\n' "$probe_out" | awk -F '\t' '$1 == "summary" { print $4 }')"
    newest_sleep="$(printf '%s\n' "$probe_out" | awk -F '\t' '$1 == "emergency_sleep" && $2 + 0 > m + 0 { m = $2 } END { if (m != "") print m }')"
    if ! is_number "$last_reported_sleep"; then
      # The first time the log is read there is nothing to compare with. What is already
      # in the log is stored as reported, so installing the agent does not announce the
      # events of the days before.
      if is_number "$newest_sleep"; then last_reported_sleep="$newest_sleep"; else last_reported_sleep=0; fi
    else
      new_sleeps="$(printf '%s\n' "$probe_out" | awk -F '\t' -v after="$last_reported_sleep" '$1 == "emergency_sleep" && $2 + 0 > after + 0 { n++ } END { print n + 0 }')"
    fi
  fi
fi

# --- reboot ---------------------------------------------------------------------------
report_reboot=0
if [ "$ask_reboot" -eq 1 ]; then
  previous="none"; is_number "$prev_boot" && previous="$prev_boot"
  since=0; is_number "$prev_run" && since="$prev_run"
  if [ -n "${MAC_SYSTEM_REPORTS_DIR:-}" ]; then
    reboot_out="$(/bin/bash "$HERE/reboot-probe.sh" --boot "$BOOT" --previous-boot "$previous" --since "$since" --reports-dir "$MAC_SYSTEM_REPORTS_DIR" 2>/dev/null)"
  else
    reboot_out="$(/bin/bash "$HERE/reboot-probe.sh" --boot "$BOOT" --previous-boot "$previous" --since "$since" 2>/dev/null)"
  fi
  reboot_verdict="$(printf '%s\n' "$reboot_out" | awk -F '\t' '$1 == "verdict" { print $2 }')"
  # only whether a report was found is kept: its path and name stay out of every file
  panic_report="$(printf '%s\n' "$reboot_out" | awk -F '\t' '$1 == "panic_report" { print $2 }')"
  [ -n "$reboot_verdict" ] || reboot_verdict="undetermined"
  [ -n "$panic_report" ] || panic_report="not-checked"
  if [ "$reboot_verdict" = "self-reboot" ] && [ "$BOOT" != "$last_reported_boot" ]; then report_reboot=1; fi
fi

# --- report ---------------------------------------------------------------------------
report=""
if [ "$new_sleeps" -gt 0 ]; then
  report="系統在睡眠期間記了 ${new_sleeps} 次過熱緊急睡眠。在 Claude Code 輸入 /mac-system:thermal-diagnose 看詳情。"
fi
if [ "$report_reboot" -eq 1 ]; then
  line="Mac 在上次開機前自己重開過（找到 panic 報告）。在 Claude Code 輸入 /mac-system:reboot-diagnose 看詳情。"
  if [ -n "$report" ]; then report="$report
$line"; else report="$line"; fi
fi

# default_notify TITLE TEXT: the title and text are passed as arguments, never pasted
# into the script text.
default_notify() {
  /usr/bin/osascript -e 'on run argv' \
    -e 'display notification (item 2 of argv) with title (item 1 of argv)' \
    -e 'end run' "$1" "$2" >/dev/null 2>&1
}

if [ -n "$report" ]; then
  # 1. the summary: counts, the verdict and the latest snapshots; no path, no file name
  mkdir -p "$CONF/records" 2>/dev/null
  summary="$CONF/records/$(/bin/date -j -f '%s' "$NOW" '+%Y-%m-%dT%H%M%z' 2>/dev/null)_system-watch.md"
  {
    echo "# mac-system: what the system logged"
    echo
    echo "date: $(/bin/date -j -f '%s' "$NOW" '+%Y-%m-%d %H:%M %z' 2>/dev/null)"
    echo "power log: ${log_status:-not-read}"
    echo "thermal emergency signals: ${signals:-0}"
    echo "thermal emergency sleeps: ${emergency_sleeps:-0} (new: $new_sleeps)"
    echo "related lines: ${related:-0}"
    echo "reboot verdict: ${reboot_verdict:-not-checked}"
    echo "panic report: ${panic_report:-not-checked}"
    echo
    echo "process snapshots, latest $SUMMARY_RUNS runs (time, CPU %, name):"
    if [ -f "$SNAP" ]; then
      awk -F '\t' -v keep="$SUMMARY_RUNS" '
        NR == FNR { if (!($1 in seen)) { seen[$1] = 1; order[++n] = $1 } next }
        FNR == 1  { for (i = n - keep + 1; i <= n; i++) if (i >= 1) wanted[order[i]] = 1 }
        ($1 in wanted)
      ' "$SNAP" "$SNAP"
    fi
  } >> "$summary" 2>/dev/null

  # 2. the pending report, 3. only then mark the events as reported, 4. the notification
  if printf '%s\n' "$report" >> "$PENDING" 2>/dev/null; then
    if [ "$new_sleeps" -gt 0 ] && is_number "$newest_sleep"; then last_reported_sleep="$newest_sleep"; fi
    [ "$report_reboot" -eq 1 ] && last_reported_boot="$BOOT"
    if [ -n "${MAC_SYSTEM_NOTIFY_CMD:-}" ]; then
      "$MAC_SYSTEM_NOTIFY_CMD" "mac-system" "$report" >/dev/null 2>&1 && notify_status="sent" || notify_status="failed"
    else
      default_notify "mac-system" "$report" && notify_status="sent" || notify_status="failed"
    fi
  else
    # nothing is marked as reported, so the next run tries again
    notify_status="failed"
  fi
fi

# --- store ----------------------------------------------------------------------------
# Written to a temporary file and moved into place: a half-written state file would make
# the next run look like the first one, and the first run reports nothing.
{
  printf 'boot\t%s\n' "$BOOT"
  printf 'wake\t%s\n' "$WAKE"
  printf 'last_run\t%s\n' "$NOW"
  for key in last_log_read log_status signals emergency_sleeps related last_reported_sleep last_reported_boot reboot_verdict panic_report notify_status; do
    eval "value=\${$key}"
    if [ -n "$value" ]; then printf '%s\t%s\n' "$key" "$value"; fi
  done
} > "$STATE.tmp.$$" 2>/dev/null
# the temporary file always starts with the boot line; move it only when it was written
if [ -s "$STATE.tmp.$$" ]; then mv "$STATE.tmp.$$" "$STATE"; fi
rm -f "$STATE.tmp.$$"
[ -f "$STATE" ] || exit 1
exit 0
