## Purpose

The thermal event probe reads the macOS power log and reports the thermal emergency signals and thermal emergency sleeps it contains in a structured form that does not depend on the system language. It exists so that the agent and the skills read the log the same way and never mistake an unreadable log for a quiet one.

## ADDED Requirements

### Requirement: Extract thermal emergency events from a power log

The probe SHALL print three kinds of event record, tab-separated, each with the event time in epoch seconds:

- `signal` for every line in the `ThermalEvent` domain whose message contains `thermal emergency signal`, followed by the word `ignored` when the message starts with `Ignored`, otherwise `seen`;
- `emergency_sleep` for every line in the `Sleep` domain whose message starts with `Entering Sleep state due to 'Thermal Emergency Sleep'`;
- `related` for every other line in the `Sleep` domain whose message contains `Thermal Emergency`.

The first record SHALL be `format` followed by `recognised`, and the last SHALL be `summary` followed by the number of signals, the number of thermal emergency sleeps and the number of related lines. The probe SHALL exit 0 when it read the log, including when it found no event. The probe SHALL NOT print any other field of the log line. A `related` line SHALL NOT be counted as a thermal emergency sleep.

#### Scenario: A log with one ignored signal and one thermal emergency sleep

- **WHEN** the probe reads a power log that contains one ignored thermal emergency signal and one thermal emergency sleep
- **THEN** it prints `format`, one `signal`, one `emergency_sleep` and `summary` records in that order and exits 0

##### Example: one signal and one emergency sleep

- **GIVEN** a log file with these three lines, where `<TAB>` is a tab character:
  - `2001-01-01 00:00:00 +0000 Sleep               <TAB>Entering Sleep state due to 'Clamshell Sleep':TCPKeepAlive=active Using Batt (Charge:80%) 60 secs`
  - `2001-01-01 00:01:05 +0000 ThermalEvent        <TAB>Ignored DarkWake thermal emergency signal TCPKeepAlive=active`
  - `2001-01-01 00:01:20 +0000 Sleep               <TAB>Entering Sleep state due to 'Thermal Emergency Sleep':TCPKeepAlive=inactive Using Batt (Charge:80%) 30 secs`
- **WHEN** the probe runs with `--log` and that file
- **THEN** standard output is exactly these four lines and the exit code is 0:
  - `format<TAB>recognised`
  - `signal<TAB>978307265<TAB>ignored`
  - `emergency_sleep<TAB>978307280`
  - `summary<TAB>1<TAB>1<TAB>0`

#### Scenario: A log with sleeps and wakes and no thermal event

- **WHEN** the probe reads a power log that has `Sleep` lines and no thermal event
- **THEN** it prints `format` with `recognised` and `summary` with three zeros and exits 0

##### Example: recognised log with zero events

- **GIVEN** a log file whose only line is `2001-01-01 00:00:00 +0000 Sleep               <TAB>Entering Sleep state due to 'Clamshell Sleep':TCPKeepAlive=active Using Batt (Charge:80%) 60 secs`
- **WHEN** the probe runs with `--log` and that file
- **THEN** standard output is `format<TAB>recognised` followed by `summary<TAB>0<TAB>0<TAB>0` and the exit code is 0

#### Scenario: Other transitions that carry the thermal emergency wording

- **WHEN** the probe reads `Sleep` lines that mention a thermal emergency and are not an entry into sleep with the reason `Thermal Emergency Sleep`
- **THEN** it prints them as `related` records and does not count them as thermal emergency sleeps

##### Example: related lines are not counted as sleeps

- **GIVEN** a log file with these three lines:
  - `2001-01-01 00:00:00 +0000 Sleep               <TAB>Entering Sleep state due to 'Clamshell Sleep':TCPKeepAlive=active Using Batt (Charge:80%) 60 secs`
  - `2001-01-01 00:02:00 +0000 Sleep               <TAB>Entering DarkWake state due to 'Thermal Emergency Sleep':TCPKeepAlive=active Using Batt (Charge:80%)`
  - `2001-01-01 00:03:00 +0000 Sleep               <TAB>Entering Sleep state due to 'Dark Wake Thermal Emergency':TCPKeepAlive=active Using AC (Charge:80%) 30 secs`
- **WHEN** the probe runs with `--log` and that file
- **THEN** standard output is `format<TAB>recognised`, `related<TAB>978307320`, `related<TAB>978307380` and `summary<TAB>0<TAB>0<TAB>2`, and the exit code is 0

### Requirement: Take the power log from a file or standard input

The probe SHALL read the power log from the file named after `--log`, from standard input when the name is `-`, and from the output of `pmset -g log` when `--log` is absent. It SHALL exit 4 and print a message on standard error when the named file cannot be read. It SHALL exit 2 on an unknown option.

#### Scenario: The same log through a file and through standard input

- **WHEN** the same log content is given once with `--log FILE` and once with `--log -` on standard input
- **THEN** both runs print the same records and exit with the same code

##### Example: file and standard input agree

| Invocation | Standard output | Exit code |
| ---------- | --------------- | --------- |
| `--log` with the three-line file of the first example | the four lines of the first example | 0 |
| `--log -` with the same three lines on standard input | the same four lines | 0 |
| `--log` with a path that does not exist | empty | 4 |
| `--no-such-option` | empty | 2 |

### Requirement: Report an unrecognised power log format

The probe SHALL treat the input as recognised only when at least one line starts with a timestamp of the form `YYYY-MM-DD HH:MM:SS ±ZZZZ` followed by the domain token `Sleep`, `Wake` or `DarkWake`. When the input has at least one non-empty line and no such line, the probe SHALL print the single record `format` followed by `unrecognised` and SHALL exit 3. It SHALL NOT print a `summary` record in that case, so that a caller cannot read the result as zero events. When the input is empty the probe SHALL also print `format` followed by `unrecognised` and exit 3.

#### Scenario: Input that is not a power log

- **WHEN** the probe reads text that has no timestamped `Sleep`, `Wake` or `DarkWake` line
- **THEN** it prints `format` with `unrecognised`, prints no `summary`, and exits 3

##### Example: unrecognised and empty inputs

| Input | Standard output | Exit code |
| ----- | --------------- | --------- |
| two lines of prose with no timestamp | `format<TAB>unrecognised` | 3 |
| a `ThermalEvent` line with a timestamp and no `Sleep`, `Wake` or `DarkWake` line | `format<TAB>unrecognised` | 3 |
| an empty file | `format<TAB>unrecognised` | 3 |

### Requirement: Limit events to those after a given time

When `--since` is given with an epoch value, the probe SHALL print only the `signal`, `emergency_sleep` and `related` records whose time is greater than that value, and the `summary` record SHALL count only those. The probe SHALL convert log timestamps to epoch seconds using the numeric offset on the line, so that two events are ordered correctly when the Mac changed time zone between them.

#### Scenario: Events before the given time are left out

- **WHEN** the probe runs with `--since` set between two events
- **THEN** only the later event is printed and counted

##### Example: since between the signal and the sleep

- **GIVEN** the three-line file of the first example
- **WHEN** the probe runs with `--log` and that file and `--since 978307270`
- **THEN** standard output is `format<TAB>recognised`, `emergency_sleep<TAB>978307280` and `summary<TAB>0<TAB>1<TAB>0`, and the exit code is 0

##### Example: offsets are applied before comparing

- **GIVEN** a log file with a `Sleep` line and two signal lines: `2001-01-01 09:00:00 +0900 ThermalEvent        <TAB>Ignored DarkWake thermal emergency signal TCPKeepAlive=active` and `2001-01-01 08:30:00 +0800 ThermalEvent        <TAB>Ignored DarkWake thermal emergency signal TCPKeepAlive=active`
- **WHEN** the probe runs with `--since 978308000`
- **THEN** it prints one `signal` record with the time `978309000` and the summary `summary<TAB>1<TAB>0<TAB>0`
