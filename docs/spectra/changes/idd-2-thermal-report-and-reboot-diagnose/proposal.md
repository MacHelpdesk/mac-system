## Why

On one Mac the system entered a run of thermal emergency sleeps, and the Mac later rebooted itself after a watchdog panic. Nothing told the user what had happened: the evidence had to be pieced together by hand from the power log, the panic report and the reset record (MacHelpdesk/mac-helpdesk#19, tracked here as #2). The power log showed the same thermal emergency signal repeatedly over the days it retains, each time while the Mac was briefly woken from sleep with the display off, so nobody could have seen a message at that moment.

## What Changes

- Add a background agent (a per-user launchd agent) that, after the Mac has slept or rebooted, reads the power log once, records what the system logged, and keeps a short rolling list of the processes using the most CPU while awake.
- Add a macOS notification sent by the agent after the user is back, only when there was a consequence: the system entered thermal emergency sleep, or the Mac rebooted itself. Thermal emergency signals that the system ignored are recorded, not notified.
- Add two probes: one that extracts thermal emergency signals and thermal emergency sleeps from the power log, one that decides whether the last boot was a self-reboot and locates the panic report and reset record.
- Add three read-only skills: `thermal-diagnose`, `reboot-diagnose` and `system-watch` (install, remove and inspect the agent).
- Add the first plugin release that contains skills, so the tool can later be listed in the MacHelpdesk marketplace index.

## Non-Goals (optional)

Recorded in design.md.

## Capabilities

### New Capabilities

- `thermal-event-probe`: reads the power log and reports thermal emergency signals and thermal emergency sleeps in a structured, language-independent form, and says so when the log format is not one it has been verified against.
- `reboot-probe`: decides whether the current boot followed a self-reboot, and locates the panic report and reset record without copying or printing machine identifiers.
- `system-watch-agent`: the background agent: when it runs, when it reads the power log, what it records under the user's configuration directory, when it notifies, and how it is installed and removed.
- `system-skills`: the three read-only skills, their closed list of actions, their wording, and the hand-off to the `cpu-fix` skill of `mac-resource-diagnose` for ending processes.

### Modified Capabilities

(none)

## Impact

- Affected specs: new `thermal-event-probe`, `reboot-probe`, `system-watch-agent`, `system-skills`.
- Affected code (all new):
  - plugin/scripts/thermal-probe.sh
  - plugin/scripts/reboot-probe.sh
  - plugin/scripts/system-watch.sh
  - plugin/scripts/install-system-watch.sh
  - plugin/skills/thermal-diagnose/SKILL.md
  - plugin/skills/reboot-diagnose/SKILL.md
  - plugin/skills/system-watch/SKILL.md
  - tests/test_thermal_probe.sh
  - tests/test_reboot_probe.sh
  - tests/test_system_watch.sh
  - tests/test_skills.sh
  - tests/fixtures/
- Modified: plugin/.claude-plugin/plugin.json (version and description), README.md, CLAUDE.md, CHANGELOG.md, .gitignore.
- Systems touched on the user's Mac: one launchd agent in the user's LaunchAgents folder, files under the user's configuration directory for this tool, and macOS notifications. No system setting is changed and no process is ended by this tool.
- Other repositories: `mac-resource-diagnose` keeps battery and sleep prevention only (MacHelpdesk/mac-resource-diagnose#5); the MacHelpdesk index gains this plugin after the first usable release.
