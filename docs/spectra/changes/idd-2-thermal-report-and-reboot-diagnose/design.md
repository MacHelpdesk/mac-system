## Context

The requirement, the measurements and the decisions are in MacHelpdesk/mac-helpdesk#19 (Diagnosis comment and the comment titled "spectra-discuss 結論"); this repository tracks the work as #2. The repository holds only a skeleton (0.0.1): no skill, script or agent.

What was observed, once, on one Mac (macOS 27.3, Apple silicon MacBook Pro). Nothing here has been checked on another model, version or language setting:

- Thermal emergency signals appear in the output of `pmset -g log` as lines in the `ThermalEvent` domain. Every one seen was logged during a brief wake from sleep with the display off.
- A thermal emergency sleep appears as a `Sleep` line that starts `Entering Sleep state due to 'Thermal Emergency Sleep'`. Two other forms of `Sleep` line carry the same wording: `Entering DarkWake state due to 'Thermal Emergency Sleep'`, and an entry into sleep with the reason `'Dark Wake Thermal Emergency'`. What these two mean has not been established.
- After a reboot `pmset -g therm` has no record of either; `pmset -g log` still has both.
- A panic report is written to the diagnostic reports folder and moved to its `Retired` subfolder a few minutes later. The folder is readable by the admin group only (inferred from its permissions, not tried with a standard account).
- Reading `pmset -g log` once took about 6 seconds and returned about 23 MB (measured once). A process listing with names and CPU percentages took about 0.1 seconds (measured once).
- `kern.waketime` matched the last full wake in the power log (one comparison).

Constraints from the MacHelpdesk series: the repository is public and holds no one's environment; only tested behaviour is documented as tested; actions are written as closed lists; scripts run under the built-in `/bin/bash` 3.2 and do not parse text that changes with the system language.

## Goals / Non-Goals

**Goals:**

- After the Mac slept or rebooted, tell the user that the system logged a thermal emergency sleep, or that the Mac rebooted itself, once the user is back.
- Let the user ask what happened and get a reading of the power log, the panic report and the process snapshots taken before the event.
- Keep the background cost small on a Mac that is already busy.

**Non-Goals:**

- Measuring temperature or fan speed. The tool reads what the system logged.
- Warning before the lid is closed. Tracked in #1; it needs data that does not exist yet.
- Ending or pausing processes, changing power settings, deleting reports, uploading anything. Ending a process is handed to the `cpu-fix` skill of `mac-resource-diagnose`.
- Handling the case where the user is at the Mac while it cycles through thermal emergency sleeps. The first version describes the symptom and gives no advice that was not tested.
- Battery and sleep prevention (MacHelpdesk/mac-resource-diagnose#5).
- Any other system problem. Each gets its own issue in the umbrella repository first.
- Explaining why the system logged the signal. The cause was not measured.

## Decisions

### Report after the user is back

The signal is logged while the display is off, so a message at that moment reaches nobody. The agent reports at its next run after a full wake or a boot. Alternative considered: notify at the moment of the signal and ask before acting. Rejected because every observed signal fell in a brief wake with the display off, and it is not known whether a launchd agent gets to run during such a wake.

### Read the power log only after a sleep or a reboot

Each run compares the boot time and the wake time (`sysctl -n kern.boottime` and `kern.waketime`, reading only the `sec = N` field) with the values stored by the previous run. The power log is read only when one of them changed or when there is no stored value. Otherwise the run records a process snapshot and exits. Alternative considered: read the log on every run. Rejected because one read cost about 6 seconds and 23 MB on the measured Mac. Alternative considered: `log show`. Rejected because it is slower to query and it is not known whether a standard account can read it. `pmset -g therm` is not used because it is empty after a reboot.

This decision depends on two unmeasured points. One is whether `kern.waketime` also changes during a brief wake. If it does, the agent reads the log more often than needed but never more than once per run, which is acceptable. The other is whether the `sec` field of `kern.boottime` stays the same across sleep, wake and a clock correction; it was compared once. If it shifts without a reboot, the agent records a reboot that did not happen as the user's own and reads the log once more, and it still cannot report a self-reboot without a new panic report. Task 1.2 measures both.

Every run stores its own time as `last_run`. The value stored by the previous run is the reference time given to the reboot probe, so a panic report counts only when it is newer than the previous run.

### Schedule by calendar interval, fall back to a fixed interval

The agent is scheduled with `StartCalendarInterval` at minutes 0, 10, 20, 30, 40 and 50, plus `RunAtLoad`. The system manual says calendar intervals missed during sleep fire once after wake and fixed intervals (`StartInterval`) are skipped. This has not been observed with this tool. Task 1.2 observes it. If the calendar form does not fire after wake, the schedule changes to `StartInterval` 600 with `RunAtLoad`, as `mac-printer-setup` does, and the first run after wake comes up to ten minutes late. The requirement "Run every ten minutes and at login" is then updated through `/spectra-ingest` before task 4.3 starts. The ten-minute period is a chosen value, not a measurement.

### Pending report first, notification on top

No tool in the series sends a macOS notification, and it is not known whether a notification sent from a launchd agent is delivered, or under which sender name. So the agent first writes a pending report to a file under the user's configuration directory, then attempts the notification. Every skill of this tool announces a pending report when it is invoked and then clears it. If task 1.1 shows that the notification cannot be delivered from an agent, the pending report is the only channel, the notification requirement is removed through `/spectra-ingest`, and the README says so. Candidate mechanism to try first in task 1.1: `osascript` with `display notification`. Alternative considered: a compiled helper. Rejected for the first version because it adds a signed binary to a tool that is otherwise shell scripts.

### Closed list of consequences

The agent notifies for exactly two consequences and never extends the list by similarity:

1. the power log contains a thermal emergency sleep (a line that starts `Entering Sleep state due to 'Thermal Emergency Sleep'`) newer than the last one reported;
2. the Mac rebooted itself: the boot time changed and a panic report newer than the previous run exists.

Everything else is recorded and not notified: thermal emergency signals that the system ignored, the two other forms of `Sleep` line that carry the thermal emergency wording (the probe calls them related lines; their meaning is not established, so they are counted and shown, never treated as a consequence), a reboot with no panic report (treated as the user's own), a reboot when the reports folder cannot be read (recorded as undetermined), and the first run (no stored boot time to compare; thermal emergency sleeps already in the log are stored as reported, so that installing the agent does not announce events from the days before; `thermal-diagnose` still shows them).

The undetermined row and the first-run row were not covered by the discussion. Recording without notifying is the conservative choice: a message saying "the Mac may have rebooted itself" on every restart of a standard account would train the user to ignore the tool.

### Probes take their input as arguments

`thermal-probe.sh` reads the power log from a file or from standard input, and `reboot-probe.sh` takes the boot times, the reference time and the reports folder as arguments. Without arguments they read the live system. The agent's run script takes the same inputs from environment variables. This is what lets every requirement be checked with fixtures under `/bin/bash` on a CI machine that has no thermal event and no panic report.

### Recognise the log by its shape, not its language

The probe matches three things only: a line that starts with a numeric timestamp (`YYYY-MM-DD HH:MM:SS ±ZZZZ`), the domain token that follows it (`Sleep`, `Wake`, `DarkWake`, `ThermalEvent`), and three fixed strings: `thermal emergency signal` for a signal, `Entering Sleep state due to 'Thermal Emergency Sleep'` at the start of the message for a thermal emergency sleep, and `Thermal Emergency` anywhere in another `Sleep` message for a related line. Timestamps are converted with `date -j -f` and a numeric format, which does not depend on the language. If the input has content but no timestamped line in the `Sleep`, `Wake` or `DarkWake` domain, the probe reports the format as unrecognised and exits with its own code, and the skills say that this version or language was not verified. They do not say that nothing happened. The fixed strings were seen under one language setting only; whether they are localised is not known and is listed as unverified in the README.

### Names and percentages only in process snapshots

A snapshot is the five processes with the highest CPU share, each as a command name and a percentage, taken with `ps -Aceo pcpu=,comm= -r`. The `-c` form gives the name without the path or the arguments, because some programs carry credentials in their arguments. The last 36 snapshots are kept, which is six hours of runs at the ten-minute period. Five and 36 are chosen values.

### Reset records are reported, not interpreted

The discussion defined a self-reboot as "the boot time changed and a panic report exists, or the reset record shows an abnormal shutdown". What distinguishes a normal restart from a self-reboot inside a reset record has not been examined. Until task 1.3 finds a marker that holds across several restarts of each kind, the probe reports only whether a reset record newer than the previous run exists, and the verdict does not use it. This is narrower than the discussion. If task 1.3 finds a stable marker, the verdict is extended through `/spectra-ingest`.

### This tool never ends a process

The three skills read and report. When a snapshot or a live measurement points at a process, the skill names it and tells the user that the `cpu-fix` skill of `mac-resource-diagnose` handles ending processes. Alternative considered: ask first, then end the process here. Rejected in the discussion because `cpu-fix` already has the confirmation steps and the protected-process list, and a second copy would drift.

## Implementation Contract

**Behaviour the user observes**

- With the agent installed, after the Mac wakes or boots and the user is logged in, a pending report exists within one run of the agent when the system logged a thermal emergency sleep or the Mac rebooted itself. A notification is attempted for the same event. Neither appears for ignored signals alone.
- `thermal-diagnose` says how many thermal emergency signals and thermal emergency sleeps the power log holds and when, shows the process snapshots recorded before the latest event, and says what it could not verify.
- `reboot-diagnose` says whether the last boot followed a self-reboot, reads the panic report when it can, and says so when it cannot.
- `system-watch` installs, removes or shows the agent, and asks before installing or removing.

**Interfaces**

- `plugin/scripts/thermal-probe.sh [--log FILE|-] [--since EPOCH]`. Standard output, tab-separated, one record per line:
  - `format` then `recognised` or `unrecognised`
  - `signal` then epoch seconds then `ignored` (message starts with `Ignored`) or `seen`
  - `emergency_sleep` then epoch seconds
  - `related` then epoch seconds
  - `summary` then the number of signals, the number of thermal emergency sleeps and the number of related lines
  - Exit codes: 0 read (also with zero events), 2 usage error, 3 unrecognised format, 4 the log cannot be read.
- `plugin/scripts/reboot-probe.sh [--boot EPOCH] [--previous-boot EPOCH|none] [--since EPOCH] [--reports-dir DIR]`. Standard output, tab-separated:
  - `rebooted` then `yes`, `no` or `first-run`
  - `panic_report` then `found` and the path, or `none`, or `unreadable`
  - `reset_record` then `present`, `absent` or `unreadable`
  - `verdict` then `no-reboot`, `self-reboot`, `user-reboot`, `undetermined` or `first-run`
  - Exit codes: 0 verdict printed, 2 usage error.
- `plugin/scripts/system-watch.sh` runs once and exits. Inputs for tests come from environment variables: `MAC_SYSTEM_CONFIG_DIR` (default the `mac-system` folder under the user's `.config`), `MAC_SYSTEM_BOOT`, `MAC_SYSTEM_WAKE`, `MAC_SYSTEM_POWER_LOG` (a file to read in place of `pmset -g log`), `MAC_SYSTEM_REPORTS_DIR`, `MAC_SYSTEM_PS_FILE` (a file to read in place of the process listing), `MAC_SYSTEM_NOTIFY_CMD` (called with a title and the text), `MAC_SYSTEM_NOW` (the time of the run in epoch seconds).
- Files under the configuration directory: `state` (key, tab, value per line: boot, wake, `last_run`, `last_log_read`, `log_status`, `notify_status`, the number of signals seen, the last reported thermal emergency sleep, the last reported boot, the last reboot verdict), `snapshots.tsv` (epoch, name, percentage), `pending-report` (plain text), `records/YYYY-MM-DDTHHMM±HHMM_system-watch.md` (one per reported event), `lock/` (a directory, present while a run is in progress).
- `plugin/scripts/install-system-watch.sh plist|install|status|uninstall`. `plist` prints the agent definition and changes nothing. `launchctl` is called through `MAC_SYSTEM_LAUNCHCTL` when that variable is set. The agent label is `io.github.machelpdesk.system-watch`. `install` copies the three scripts out of the plugin folder into the user's Application Support folder for this tool, because the plugin path changes with every version. `uninstall` leaves the configuration directory in place.

**Failure modes**

- Power log unreadable or unrecognised: the run records a snapshot, stores the failure in `state`, sends nothing, exits 0. The skills report it.
- Reports folder unreadable: verdict `undetermined`, recorded, not notified.
- Notification command fails: the pending report stays; the failure is stored in `state`; the run exits 0.
- A run finds `lock/` present and younger than 30 minutes: it exits 0 without reading anything. An older lock is removed and the run proceeds. Thirty minutes is a chosen value.
- A skill never treats an empty result from an unreadable or unrecognised source as "nothing happened".

**Acceptance criteria**

- `for t in tests/test_*.sh; do /bin/bash "$t"; done` passes, and every `##### Example:` in the four specs has a test that carries the marker `spec-example: <capability> / <Example title>`.
- `/bin/bash -n` passes for every script; `/bin/bash scripts/check-privacy.sh` passes.
- The three tasks in group 1 have a written result in the README table of tested and untested behaviour, with the macOS version.
- Task 6.1 (install on a real Mac, one sleep and wake, read the result) is recorded the same way.

**Scope boundaries**

- In scope: the two probes, the run script, the installer, three skills, tests and fixtures, README, CLAUDE.md, CHANGELOG, the plugin manifest.
- Out of scope: the marketplace index entry and the pointer from `mac-resource-diagnose` (other repositories, after the first usable release); a compiled notification helper; reading `log show`; anything in the Non-Goals.

## Risks / Trade-offs

- [The notification is not delivered from a launchd agent] → The pending report is written first and announced by every skill; task 1.1 decides whether the notification requirement stays.
- [Calendar intervals do not fire after wake as documented] → Fall back to a fixed interval; the report comes up to ten minutes later.
- [The fixed log strings differ under another language or macOS version] → The probe reports an unrecognised format when the log's shape is missing; when the shape is present and the strings are absent it reports zero events, which cannot be told apart from a quiet week. The README lists the tested version and language, and the skills repeat it.
- [A standard account cannot read panic reports] → Verdict `undetermined`, said plainly; the tool does not try to gain access.
- [A reboot the user did not start, with no panic report, is classified as the user's own] → Accepted for the first version; task 1.3 looks for a second source.
- [The panic report is written after the agent's first run following the boot] → Not handled yet: the self-reboot would be recorded as the user's own and never reported. See Open Questions; it has to be settled before task 6.1.
- [The agent adds load to a busy Mac] → One log read per run at most, none when the Mac did not sleep or reboot; a lock prevents overlapping runs. The cost on a second Mac is not measured.
- [Process names in snapshots are part of the user's environment] → They stay under the configuration directory and are never written to the repository or to an issue.
- [Fixtures leak identifiers] → Fixtures are written by hand in the shape of the real lines, with no host name and no UUID; panic and reset files are created empty by the tests in a temporary folder, so no tracked file needs the extensions that `.gitignore` blocks.

## Open Questions

- Does a notification sent from a launchd agent arrive, and under which sender name? (task 1.1)
- Does `StartCalendarInterval` fire once after wake? Does `kern.waketime` change during a brief wake? (task 1.2)
- Does the `sec` field of `kern.boottime` stay the same across sleep, wake and a clock correction? (task 1.2)
- Is there a marker in the reset record that separates a self-reboot from a normal restart? (task 1.3)
- Is the panic report already written when the agent first runs after a boot? On the one Mac observed, the report's modification time was 85 seconds after the boot time, and how long after boot the agent's `RunAtLoad` run comes has not been measured. If that run comes first, it finds no report, records the reboot as the user's own and stores the new boot time; no later run asks the reboot probe again, so a self-reboot is never reported. This was found during implementation, after `system-watch.sh` was written to the current requirement. Proposed change, to be made through `/spectra-ingest` before task 6.1: for a bounded time after the boot time changes, keep asking the reboot probe with the same reference time (the `last_run` stored before the boot) until a panic report is found or the time runs out. A normal restart with the schedule logger of task 1.2 installed gives the measurement: the time of its first line after the boot minus the boot time.
- What do the two related forms of `Sleep` line mean (`Entering DarkWake state due to 'Thermal Emergency Sleep'`, and the reason `'Dark Wake Thermal Emergency'`)? Until that is known they are counted and never reported as a consequence.
- Is the text of the two log strings the same under other language settings?
- The notification and pending-report text is written in Traditional Chinese, like the README. Confirm this with the maintainer before release.
