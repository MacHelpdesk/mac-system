<!-- SPECTRA:START v1.3.0 -->

# Spectra Instructions

This project uses Spectra for Spec-Driven Development(SDD). Specs live in `docs/spectra/specs/`, change proposals in `docs/spectra/changes/`.

## Skills

Each `/spectra-*` skill carries its own trigger description; these are the groups:

- Shape and plan → `/spectra-discuss`, `/spectra-propose`
- Continue tasks for an identified change → `/spectra-apply`
- Update requirements or plans for an identified change → `/spectra-ingest`
- Quality gate → `/spectra-verify`, `/spectra-review`, `/spectra-analyze`, `/spectra-audit`, `/spectra-drift`, `/spectra-debug`
- Finish → `/spectra-archive`, `/spectra-commit`

Explicit skill invocation takes precedence. Apply existing authorization within its unchanged scope.

## Workflow

discuss? → propose → apply ⇄ ingest → verify / review → archive

- `discuss` is optional — skip if requirements are clear
- Requirements change mid-work? Plan mode → `ingest` → resume `apply`

## Parked Changes

Changes can be parked（暫存）— temporarily moved out of `docs/spectra/changes/`. Parked changes won't appear in `spectra list` but can be found with `spectra list --parked`. To restore: `spectra unpark <name>`. The `/spectra-apply` and `/spectra-ingest` skills disclose parking and restore when the named operation is already explicitly requested; respect a known refusal, otherwise ask for missing authorization.

<!-- SPECTRA:END -->

# CLAUDE.md

MacHelpdesk 系列的系統事件工具。整個系列共用的規則（公開 repo 不寫任何人的環境、只寫實測過的行為、會改設定的動作寫明界線、`/bin/bash` 3.2 相容、Git 流程）在 umbrella repo `MacHelpdesk/mac-helpdesk` 的 CLAUDE.md，這裡不重抄。

## 狀態

實作中，還不能使用。需求、決定與診斷在 MacHelpdesk/mac-helpdesk#19，這個 repo 用 #2 追蹤，規格與 tasks 在 `docs/spectra/changes/idd-2-thermal-report-and-reboot-diagnose/`。

- 已有並有測試：`plugin/scripts/thermal-probe.sh`、`reboot-probe.sh`、`system-watch.sh`（背景程式的單次執行）。
- 還沒有：安裝程式 `install-system-watch.sh`（task 4.3）與三個 skill（task 5.2）。`tests/test_skills.sh` 是先寫的測試，skill 寫出來之前會失敗。
- 被擋住的原因：task 1.2 要一次闔蓋 30 分鐘以上的睡眠，才能確認排程在喚醒後會不會補跑；4.3 之後的 task 都排在它後面。task 1.3 要兩次正常重開的重開紀錄來對照，它不擋其他 task。
- 驗證結果與提案不符時，先用 `/spectra-ingest` 改提案，再寫程式。目前觀察到與沒驗證的，列在 README 的「驗證到哪裡」。

## 第一版的範圍

封閉列舉，只有這兩件事，不得依性質相似類推第三件：

1. 系統記下的過熱緊急訊號與過熱緊急睡眠。
2. Mac 自己重開之後的事後判讀（panic 報告與重開原因）。

名稱 `mac-system` 比系列慣例的 `mac-<功能>` 寬。要加第三件事，先在 umbrella repo 開 issue。

## 這個工具特有的

- **用詞**：說「系統記了過熱緊急訊號」，不說「機器過熱」。溫度沒有量。
- **介入點是事後回報。** 實測到的訊號都出現在睡眠中被短暫喚醒、螢幕關著的時候。設計以醒來後補讀紀錄為準，不依賴背景 agent 在睡眠中執行（它拿不拿得到執行時間還沒驗證）。
- **重開後的 `pmset -g therm` 不能當依據**，那時它沒有紀錄。紀錄在 `pmset -g log`。
- **判讀靠的是英文字串**（例如 `Thermal Emergency Sleep`），只在一種語言設定上看過。系列規則不允許解析會隨語言改變的文字，規格裡要寫明驗證到哪裡。
- **panic 報告會被搬走**：寫出後幾分鐘從診斷報告資料夾移到 `Retired` 子資料夾，兩個位置都要看。
- **panic 報告與重開紀錄含機器識別資訊**（報告金鑰、UUID、主機名）。只能留在 `~/.config/mac-system/records/`；fixture 與範例用全零的 UUID 與佔位名稱。
- **列程序時不印完整指令列**：有些程式把憑證放在參數裡。
- **背景 agent 不能加重負擔**：它會跑在已經很忙的機器上，讀紀錄的成本要量過、設上限。
- 個人紀錄放 `~/.config/mac-system/`，`.gitignore` 已擋相關檔名。
