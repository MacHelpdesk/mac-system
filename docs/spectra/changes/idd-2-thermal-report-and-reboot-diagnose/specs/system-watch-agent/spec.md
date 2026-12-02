## Purpose

The system watch agent is a per-user launchd agent that, after the Mac slept or rebooted, reads the power log once, records what the system logged, keeps a short list of the busiest processes, and reports to the user only when there was a consequence. It exists because the events it reports happen while the display is off and leave nothing on screen.

## ADDED Requirements

### Requirement: Run every ten minutes and at login

The installer SHALL generate a launchd agent with the label `io.github.machelpdesk.system-watch` that runs `/bin/bash` with the installed run script, has `RunAtLoad` set to true, and has a `StartCalendarInterval` array of six entries with `Minute` 0, 10, 20, 30, 40 and 50. The installer SHALL print the generated property list on standard output when called with `plist`, without installing anything. The generated property list SHALL pass `plutil -lint`.

#### Scenario: The generated agent definition

- **WHEN** the installer is called with `plist`
- **THEN** it prints a property list with the label, `RunAtLoad` true and the six calendar entries, and changes nothing on disk

##### Example: generated property list

- **GIVEN** a temporary home folder with no agent installed
- **WHEN** `install-system-watch.sh plist` runs and its output is saved to a file
- **THEN** `plutil -lint` accepts the file, `plutil -extract Label raw` gives `io.github.machelpdesk.system-watch`, `plutil -extract RunAtLoad raw` gives `true`, `plutil -extract StartCalendarInterval json` gives six objects whose `Minute` values are 0, 10, 20, 30, 40 and 50, `plutil -extract ProgramArguments.0 raw` gives `/bin/bash`, and the temporary home folder has no `LaunchAgents` entry

### Requirement: Read the power log only after a sleep or a reboot

A run SHALL read the power log only when the current boot time or wake time differs from the value stored by the previous run, or when no value is stored. A run SHALL read the power log at most once. When it reads the log it SHALL store the time of the run under `last_log_read` in the state file. A run SHALL call the reboot probe only when the boot time differs from the stored value or no value is stored. Every run SHALL store the current boot time and wake time, and SHALL store the time of the run under `last_run`. When a run calls the reboot probe it SHALL pass the `last_run` value stored by the previous run as `--since`.

#### Scenario: Neither the boot time nor the wake time changed

- **WHEN** a run finds the stored boot time and wake time equal to the current ones
- **THEN** it does not read the power log and `last_log_read` keeps its previous value

##### Example: when the log is read

| Stored boot / wake | `MAC_SYSTEM_BOOT` / `MAC_SYSTEM_WAKE` | `MAC_SYSTEM_NOW` | `last_log_read` after the run | Stored boot / wake after the run |
| ------------------ | ------------------------------------- | ---------------- | ----------------------------- | -------------------------------- |
| no state file | 2000 / 2500 | 9000 | 9000 | 2000 / 2500 |
| 2000 / 2500, `last_log_read` 9000 | 2000 / 2500 | 9600 | 9000 | 2000 / 2500 |
| 2000 / 2500, `last_log_read` 9000 | 2000 / 3000 | 9600 | 9600 | 2000 / 3000 |
| 2000 / 2500, `last_log_read` 9000 | 4000 / 4100 | 9600 | 9600 | 4000 / 4100 |

Every row uses a recognised power log with no thermal event.

### Requirement: Record a power log that cannot be read

When the thermal probe reports an unrecognised format or cannot read the log, the run SHALL store `log_status` with the value `unrecognised` or `unreadable` in the state file, SHALL NOT write a pending report for a thermal event, SHALL still record the process snapshot, and SHALL exit 0. When the log is read and recognised the run SHALL store `log_status` with the value `ok`.

#### Scenario: The power log is not in a recognised format

- **WHEN** a run that has to read the log is given text that the thermal probe does not recognise
- **THEN** the state file holds `log_status` `unrecognised`, no pending report exists, a snapshot was recorded and the exit code is 0

##### Example: log status values

| `MAC_SYSTEM_POWER_LOG` | `log_status` after the run | Pending report | Exit code |
| ---------------------- | -------------------------- | -------------- | --------- |
| a file with two lines of prose | `unrecognised` | absent | 0 |
| a path that does not exist | `unreadable` | absent | 0 |
| a recognised log with no thermal event | `ok` | absent | 0 |

Every row starts with no state file.

### Requirement: Record a process snapshot on every run

Every run SHALL append the five processes with the highest CPU share to `snapshots.tsv`, one line per process with the time of the run, the percentage and the command name, separated by tabs. It SHALL take the name from the process listing without the path and without arguments. It SHALL keep the lines of the 36 most recent runs and remove older ones.

#### Scenario: A listing with more than five processes

- **WHEN** a run is given a process listing of seven processes sorted by CPU share
- **THEN** it appends five lines for the first five processes and none for the other two

##### Example: five lines from seven processes

- **GIVEN** `MAC_SYSTEM_NOW` 9000 and a listing file with the lines ` 85.0 alpha`, ` 40.5 Beta Helper`, ` 12.0 gamma`, `  3.0 delta`, `  1.0 epsilon`, `  0.5 zeta`, `  0.0 eta`
- **WHEN** one run completes
- **THEN** `snapshots.tsv` holds exactly `9000<TAB>85.0<TAB>alpha`, `9000<TAB>40.5<TAB>Beta Helper`, `9000<TAB>12.0<TAB>gamma`, `9000<TAB>3.0<TAB>delta` and `9000<TAB>1.0<TAB>epsilon`

##### Example: only the last 36 runs are kept

- **GIVEN** `snapshots.tsv` holds lines for 36 earlier runs with the times 100, 200 and so on up to 3600
- **WHEN** one run completes with `MAC_SYSTEM_NOW` 9000
- **THEN** the file holds lines for exactly 36 distinct times, the time 100 is gone and the time 9000 is present

### Requirement: Notify only for the closed list of consequences

A run SHALL report, by writing a pending report and attempting a notification, in exactly two cases: the power log holds a thermal emergency sleep newer than the last one reported, or the reboot probe gives the verdict `self-reboot` for a boot time that was not reported before. In every other case the run SHALL NOT write a pending report and SHALL NOT call the notification command. Thermal emergency signals without a thermal emergency sleep, the lines that the thermal probe prints as `related`, and the verdicts `user-reboot`, `undetermined`, `first-run` and `no-reboot`, SHALL be stored in the state file and not reported. On a run with no state file, the thermal emergency sleeps already in the power log SHALL be stored as reported and SHALL NOT be reported, so that installing the agent does not announce events from the days before.

#### Scenario: Ignored signals and no thermal emergency sleep

- **WHEN** the power log read by a run holds two ignored thermal emergency signals and no thermal emergency sleep
- **THEN** no pending report is written, the notification command is not called, and the state file holds the number of signals

##### Example: which results are reported

| New events in the power log | Reboot verdict | Pending report | Notification command called |
| --------------------------- | -------------- | -------------- | --------------------------- |
| one thermal emergency sleep | `no-reboot` | written | yes |
| two ignored signals | `no-reboot` | absent | no |
| two `related` lines and no thermal emergency sleep | `no-reboot` | absent | no |
| none | `self-reboot` | written | yes |
| none | `user-reboot` | absent | no |
| none | `undetermined` | absent | no |
| none | `first-run` | absent | no |
| one thermal emergency sleep, and no state file | `first-run` | absent | no |

Every row except the last starts from a state file written by an earlier run that reported nothing.

### Requirement: Write a pending report before notifying

When a run reports, it SHALL write the report text to the file `pending-report` in the configuration directory before it calls the notification command, and SHALL call that command with a title and the same text. The text SHALL state what the system logged with its count, or that a panic report was found, and SHALL name the skill to run. The text SHALL NOT state that the Mac overheated. When the notification command fails, the run SHALL keep the pending report, store `notify_status` `failed` in the state file and exit 0. A later report SHALL be appended to an existing pending report, not replace it.

#### Scenario: The notification command fails

- **WHEN** a run reports and the notification command exits with a non-zero code
- **THEN** the pending report exists, the state file holds `notify_status` `failed`, and the exit code is 0

##### Example: report text and order

| Case | Notification command | Pending report content | `notify_status` |
| ---- | -------------------- | ---------------------- | --------------- |
| two new thermal emergency sleeps | a command that succeeds only when `pending-report` already exists | one line: `系統在睡眠期間記了 2 次過熱緊急睡眠。在 Claude Code 輸入 /mac-system:thermal-diagnose 看詳情。` | `sent` |
| verdict `self-reboot` | a command that exits 1 | one line: `Mac 在上次開機前自己重開過（找到 panic 報告）。在 Claude Code 輸入 /mac-system:reboot-diagnose 看詳情。` | `failed` |
| verdict `self-reboot`, and a pending report with one earlier line exists | a command that exits 0 | the earlier line followed by the reboot line | `sent` |

Every row starts from a state file written by an earlier run that reported nothing.

### Requirement: Report each event once

A run SHALL store the time of the newest thermal emergency sleep it reported and the boot time it reported, and SHALL NOT report the same thermal emergency sleep or the same boot time again in a later run.

#### Scenario: The same log is read again after another wake

- **WHEN** a second run reads a power log that holds no thermal emergency sleep newer than the one already reported
- **THEN** it writes no pending report and does not call the notification command

##### Example: three runs over a growing log

- **GIVEN** a state file written by an earlier run that reported nothing, then run 1 reads the three-line log of the thermal probe's first example and reports one thermal emergency sleep, and the pending report is then deleted
- **WHEN** run 2 reads the same log after the wake time changed, and run 3 reads that log with one more line `2001-01-01 02:00:00 +0000 Sleep               <TAB>Entering Sleep state due to 'Thermal Emergency Sleep':TCPKeepAlive=inactive Using Batt (Charge:80%) 30 secs` after the wake time changed again
- **THEN** run 2 writes no pending report, and run 3 writes a pending report that says `1 次過熱緊急睡眠`

### Requirement: Keep event summaries free of machine identifiers

For every report a run SHALL write one summary file in the `records` folder of the configuration directory, named `YYYY-MM-DDTHHMM±HHMM_system-watch.md`. The summary SHALL hold the date, the number of thermal emergency signals, thermal emergency sleeps and related lines, the reboot verdict, whether a panic report was found, and the process snapshots of the six most recent runs. The summary and the pending report SHALL NOT contain the path or the name of a panic report or reset record, a host name, a UUID, or a process's arguments. The run SHALL NOT copy a panic report or a reset record.

#### Scenario: A panic report whose name carries a host name

- **WHEN** a run reports a self-reboot and the panic report's file name contains a host name
- **THEN** neither the summary nor the pending report contains that name or the reports folder's path

##### Example: summary without the report's name

- **GIVEN** a state file whose `last_run` is 4000, a reports folder that holds `HOSTMARKER-machine.panic` with the modification time 5000, and a boot time that changed
- **WHEN** one run completes
- **THEN** exactly one file exists in `records`, its name ends in `_system-watch.md`, it contains the line `panic report: found`, it does not contain `HOSTMARKER` or the reports folder's path, the pending report does not contain them either, and the reports folder still holds only the original file

### Requirement: Never overlap runs

A run SHALL create the directory `lock` in the configuration directory before it reads anything and remove it when it ends. When the directory exists and is younger than 30 minutes, the run SHALL exit 0 without reading the log, recording a snapshot or changing the state file. When the directory exists and is 30 minutes old or older, the run SHALL remove it and proceed.

#### Scenario: Another run is in progress

- **WHEN** a run starts while a lock younger than 30 minutes exists
- **THEN** it exits 0 and leaves the state file and the snapshots unchanged

##### Example: fresh and stale locks

| Lock directory | Result | State file | Lock after the run |
| -------------- | ------ | ---------- | ------------------ |
| present, modified 60 seconds before `MAC_SYSTEM_NOW` | exit 0, nothing read | unchanged | still present |
| present, modified 1800 seconds before `MAC_SYSTEM_NOW` | the run proceeds | updated | removed |
| absent | the run proceeds | updated | removed |

### Requirement: Install, inspect and remove the agent without touching records

`install` SHALL copy the run script and the two probes into the tool's folder under the user's Application Support folder, write the agent definition into the user's `LaunchAgents` folder and load it. `status` SHALL print `agent` followed by `installed` or `not-installed`, and `loaded` followed by `yes` or `no`, separated by tabs. `uninstall` SHALL unload the agent and remove the definition and the copied scripts. Neither `install` nor `uninstall` SHALL create, change or remove anything in the configuration directory. The installer SHALL call `launchctl` through the command named in `MAC_SYSTEM_LAUNCHCTL` when that variable is set.

#### Scenario: Uninstall leaves the user's records

- **WHEN** the agent is installed, the configuration directory holds a state file and a record, and `uninstall` runs
- **THEN** the definition and the copied scripts are gone and the configuration directory is unchanged

##### Example: install then uninstall in a temporary home

- **GIVEN** a temporary home folder, `MAC_SYSTEM_LAUNCHCTL` set to a stub that records its arguments and exits 0, and a configuration directory that holds `state` and `records/one.md`
- **WHEN** `install` runs, then `status`, then `uninstall`, then `status`
- **THEN** after `install` the three scripts and the definition exist and the stub was called with `bootstrap`; the first `status` prints `agent<TAB>installed`; after `uninstall` the scripts and the definition are gone and the stub was called with `bootout`; the second `status` prints `agent<TAB>not-installed`; and `state` and `records/one.md` are byte-for-byte unchanged
