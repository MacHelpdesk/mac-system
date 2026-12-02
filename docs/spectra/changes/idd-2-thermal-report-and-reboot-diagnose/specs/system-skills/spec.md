## Purpose

The system skills are the three read-only skills a user talks to: one reads the thermal emergency events, one reads a self-reboot, one installs, removes and shows the agent. This capability fixes what each skill does without asking, what it asks about first and what it never does, so that the boundary is a closed list and not a judgement made in the moment.

## ADDED Requirements

### Requirement: Three read-only skills with a closed list of actions

The plugin SHALL provide exactly three skills named `thermal-diagnose`, `reboot-diagnose` and `system-watch`. Each skill file SHALL have a frontmatter `name` equal to its folder name and a non-empty `description`. Each skill file SHALL contain a section `## 行為界線` with exactly one heading that starts with each of `### 直接做，做完回報`, `### 先問，使用者在這次對話同意才做` and `### 不做`. The actions under `### 直接做，做完回報` SHALL be drawn only from this list: reading the power log through the thermal probe, reading reports through the reboot probe, reading a panic report, measuring processes, reading and writing files in the tool's configuration directory, and sending a notification. The actions under `### 先問，使用者在這次對話同意才做` SHALL be only installing the agent and removing the agent. The list under `### 不做` SHALL name ending or pausing a process, changing power settings, deleting reports and uploading records.

#### Scenario: The three skills and their boundary headings

- **WHEN** the skills folder of the plugin is listed and each skill file is read
- **THEN** exactly the three named skills exist and each has the three boundary headings once

##### Example: skill names and boundary headings

- **GIVEN** the folder `plugin/skills`
- **WHEN** its direct subfolders are listed, hidden ones included, and each `SKILL.md` is searched for the three headings
- **THEN** the subfolders are exactly `reboot-diagnose`, `system-watch` and `thermal-diagnose`; each frontmatter `name` equals the folder name; each `description` is non-empty; and each of the three headings matches exactly one line in each file

##### Example: commands that no skill contains

| Text | Skill files that contain it |
| ---- | --------------------------- |
| `kill <pid>` | none |
| `pkill` | none |
| `killall` | none |
| `sudo ` | none |
| `pmset -a` | none |
| `pmset -b` | none |
| `pmset -c` | none |
| `thermal-probe.sh` | `thermal-diagnose` |
| `reboot-probe.sh` | `reboot-diagnose` |

### Requirement: Say what the system logged

Each of `thermal-diagnose` and `reboot-diagnose` SHALL instruct the reader to say that the system logged a thermal emergency signal or a thermal emergency sleep, and not that the Mac overheated, and SHALL state that the tool does not measure temperature. The instruction SHALL appear as the exact sentence given in the example.

#### Scenario: The wording rule is written in the skill

- **WHEN** `thermal-diagnose` or `reboot-diagnose` is read
- **THEN** it contains the wording rule and the statement that temperature is not measured

##### Example: wording sentences

| Skill | Contains the line |
| ----- | ----------------- |
| `thermal-diagnose` | `說「系統記了過熱緊急訊號」，不說「機器過熱」。這個工具沒有量溫度。` |
| `reboot-diagnose` | `說「系統記了過熱緊急訊號」，不說「機器過熱」。這個工具沒有量溫度。` |

### Requirement: Hand ending a process to cpu-fix

When a snapshot or a measurement points at a process, `thermal-diagnose` and `reboot-diagnose` SHALL name the process and tell the user that the `cpu-fix` skill of `mac-resource-diagnose` handles ending processes. They SHALL NOT contain a command that ends or pauses a process. `system-watch` SHALL NOT mention ending a process as something it does.

#### Scenario: A process stands out in the snapshots

- **WHEN** `thermal-diagnose` is read for what to do after one process leads every snapshot before an event
- **THEN** the skill tells the reader to name the process and point to `cpu-fix`, and gives no command to end it

##### Example: hand-off text and its owners

| Text | Skill files that contain it |
| ---- | --------------------------- |
| `mac-resource-diagnose` 的 `cpu-fix` | `reboot-diagnose`, `thermal-diagnose` |
| `kill -STOP` | none |
| `kill -9` | none |

### Requirement: Ask before installing or removing the agent

Only `system-watch` SHALL contain the commands that install or remove the agent, and each SHALL appear in a table row under `### 先問，使用者在這次對話同意才做` and nowhere under `### 直接做，做完回報`. `system-watch` SHALL list `install-system-watch.sh status` under `### 直接做，做完回報`.

#### Scenario: Install and uninstall are asked about first

- **WHEN** `system-watch` is read
- **THEN** the install and uninstall commands sit under the ask-first heading and the status command sits under the do-directly heading

##### Example: where the installer commands appear

| Text | Skill files that contain it | Section in `system-watch` |
| ---- | --------------------------- | ------------------------- |
| `install-system-watch.sh install` | `system-watch` | `### 先問，使用者在這次對話同意才做` |
| `install-system-watch.sh uninstall` | `system-watch` | `### 先問，使用者在這次對話同意才做` |
| `install-system-watch.sh status` | `system-watch` | `### 直接做，做完回報` |

### Requirement: State what was not verified

Each skill SHALL contain a section `## 驗證到哪裡` that names the macOS version the behaviour was tested on and lists what was not verified. `thermal-diagnose` SHALL instruct the reader that an unrecognised log format or an unreadable log is reported as not verified on this version or language and never as no event, and that the lines the probe prints as `related` are reported as a count whose meaning was not verified. `reboot-diagnose` SHALL instruct the reader that the verdict `undetermined` is reported as such, that a panic report that cannot be read is said to be unreadable, and that the skill does not try to gain access.

#### Scenario: The probe reports an unrecognised format

- **WHEN** `thermal-diagnose` is read for what to say after the thermal probe exits 3
- **THEN** the skill tells the reader to say that this version or language was not verified and not that nothing happened

##### Example: verification section and failure sentences

| Skill | Contains |
| ----- | -------- |
| `thermal-diagnose` | one line `## 驗證到哪裡`; the line `紀錄的格式認不出來或讀不到時，說「這個版本或語言沒有驗證過」，不說「沒有事件」。`; the line `其他帶過熱緊急字樣的睡眠轉換只報筆數，意義沒有驗證。` |
| `reboot-diagnose` | one line `## 驗證到哪裡`; the line `讀不到 panic 報告時，說讀不到，不嘗試取得權限。`; the text `undetermined` |
| `system-watch` | one line `## 驗證到哪裡` |

Each `## 驗證到哪裡` section contains the text `macOS`.

### Requirement: Announce a pending report

Each of the three skills SHALL, as its first step after building its task list, read the file `pending-report` in the tool's configuration directory, tell the user its content when the file exists, and remove the file after telling the user.

#### Scenario: A pending report exists when a skill starts

- **WHEN** any of the three skills is read for its first step
- **THEN** it tells the reader to read `pending-report`, relay it and then remove it

##### Example: pending report step in every skill

| Text | Skill files that contain it |
| ---- | --------------------------- |
| `pending-report` | `reboot-diagnose`, `system-watch`, `thermal-diagnose` |
| `告訴使用者之後才刪除` | `reboot-diagnose`, `system-watch`, `thermal-diagnose` |

### Requirement: Keep raw reports out of records and issues

`reboot-diagnose` SHALL instruct the reader not to copy a panic report or a reset record, and not to write its text, path or file name into a record, an issue or the repository. `thermal-diagnose` SHALL instruct the reader not to write process arguments into a record.

#### Scenario: The user asks to file an issue about a self-reboot

- **WHEN** `reboot-diagnose` is read for what goes into a record or an issue
- **THEN** it tells the reader that the report's text, path and file name stay on the Mac

##### Example: sentences about raw reports

| Skill | Contains the line |
| ----- | ----------------- |
| `reboot-diagnose` | `panic 報告與重開紀錄的原文、路徑、檔名都不寫進紀錄、issue 或 repo，也不複製檔案。` |
| `thermal-diagnose` | `紀錄裡只寫程序名稱與百分比，不寫指令列。` |
