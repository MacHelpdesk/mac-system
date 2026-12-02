## Purpose

The reboot probe decides whether the current boot followed a reboot that the Mac made on its own, using the boot time and the panic reports in the diagnostic reports folder. It exists so that the agent notifies only for a self-reboot and the skills state plainly when the evidence cannot be read.

## ADDED Requirements

### Requirement: Detect a reboot from the boot time

The probe SHALL compare the current boot time with the boot time stored by the previous run, both in epoch seconds. It SHALL print `rebooted` followed by `no` when they are equal, `yes` when they differ, and `first-run` when no previous boot time exists. Without `--boot` it SHALL take the current boot time from the `sec` field of `sysctl -n kern.boottime` and SHALL NOT read the date text that follows that field.

#### Scenario: The boot time is unchanged

- **WHEN** the current and the previous boot time are equal
- **THEN** the probe prints `rebooted` with `no` and the verdict `no-reboot`

##### Example: boot time comparisons

| `--boot` | `--previous-boot` | `rebooted` record | `verdict` record |
| -------- | ----------------- | ----------------- | ---------------- |
| 1000 | 1000 | `rebooted<TAB>no` | `verdict<TAB>no-reboot` |
| 2000 | none | `rebooted<TAB>first-run` | `verdict<TAB>first-run` |

### Requirement: Classify a reboot from the panic reports

When the boot time changed, the probe SHALL look for files whose name ends in `.panic` and whose modification time is greater than the value of `--since`, in the reports folder and in its `Retired` subfolder. When it finds one it SHALL print `panic_report` followed by `found` and the path of the newest such file, and the verdict `self-reboot`. When both folders can be listed and hold no such file it SHALL print `panic_report` followed by `none` and the verdict `user-reboot`. The probe SHALL read modification times with a numeric format and SHALL NOT parse a date in the file name. A file whose name starts with a dot counts as a panic report for the verdict, and when a file whose name does not start with a dot also qualifies, the probe SHALL print the path of the newest of those and not the path of the hidden file.

#### Scenario: A panic report newer than the previous run exists

- **WHEN** the boot time changed and the reports folder holds a `.panic` file modified after the previous run
- **THEN** the probe prints `panic_report` with `found` and the path, and the verdict `self-reboot`

##### Example: panic report in the folder or in Retired

| Reports folder content (modification time) | `--since` | `panic_report` record | `verdict` record |
| ------------------------------------------ | --------- | --------------------- | ---------------- |
| `a.panic` (5000) | 4000 | `found` with the path of `a.panic` | `self-reboot` |
| `Retired/b.panic` (5000) | 4000 | `found` with the path of `Retired/b.panic` | `self-reboot` |
| `a.panic` (3000) | 4000 | `none` | `user-reboot` |
| no `.panic` file | 4000 | `none` | `user-reboot` |
| `a.panic` (5000) and `Retired/b.panic` (6000) | 4000 | `found` with the path of `Retired/b.panic` | `self-reboot` |

All rows use `--boot 2000 --previous-boot 1000`.

##### Example: hidden file and named report

| Reports folder content (modification time) | `--since` | `panic_report` record | `verdict` record |
| ------------------------------------------ | --------- | --------------------- | ---------------- |
| `.contents.panic` (5000) | 4000 | `found` with the path of `.contents.panic` | `self-reboot` |
| `.contents.panic` (6000) and `Retired/b.panic` (5000) | 4000 | `found` with the path of `Retired/b.panic` | `self-reboot` |

Both rows use `--boot 2000 --previous-boot 1000`.

### Requirement: Report an unreadable reports folder as undetermined

When the boot time changed and the reports folder is missing or cannot be listed, the probe SHALL print `panic_report` followed by `unreadable` and the verdict `undetermined`, and SHALL exit 0. It SHALL NOT attempt to change permissions or run a command with elevated rights.

#### Scenario: The reports folder cannot be listed

- **WHEN** the boot time changed and the reports folder has no read permission for the current user
- **THEN** the probe prints `panic_report` with `unreadable` and the verdict `undetermined`

##### Example: missing and unlistable folders

| `--reports-dir` | `panic_report` record | `verdict` record | Exit code |
| --------------- | --------------------- | ---------------- | --------- |
| a path that does not exist | `panic_report<TAB>unreadable` | `verdict<TAB>undetermined` | 0 |
| a folder with mode 000 | `panic_report<TAB>unreadable` | `verdict<TAB>undetermined` | 0 |

Both rows use `--boot 2000 --previous-boot 1000 --since 4000`.

### Requirement: Report reset records without interpreting them

The probe SHALL print `reset_record` followed by `present` when the reports folder or its `Retired` subfolder holds a file whose name starts with `ResetCounter-` and ends in `.diag` and whose modification time is greater than the value of `--since`, `absent` when the folders can be listed and hold none, and `unreadable` when they cannot be listed. The verdict SHALL NOT depend on this record.

#### Scenario: A reset record exists and no panic report does

- **WHEN** the boot time changed, a reset record newer than the previous run exists and no panic report does
- **THEN** the probe prints `reset_record` with `present` and the verdict stays `user-reboot`

##### Example: reset record does not change the verdict

| Reports folder content (modification time) | `reset_record` record | `verdict` record |
| ------------------------------------------ | --------------------- | ---------------- |
| `ResetCounter-x.diag` (5000) | `reset_record<TAB>present` | `verdict<TAB>user-reboot` |
| `ResetCounter-x.diag` (3000) | `reset_record<TAB>absent` | `verdict<TAB>user-reboot` |
| `ResetCounter-x.diag` (5000) and `a.panic` (5000) | `reset_record<TAB>present` | `verdict<TAB>self-reboot` |

All rows use `--boot 2000 --previous-boot 1000 --since 4000`.
