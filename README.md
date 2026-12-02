# mac-system

系統記了過熱緊急訊號、或 Mac 自己重開之後，告訴你發生了什麼。

與 [`mac-resource-diagnose`](https://github.com/MacHelpdesk/mac-resource-diagnose)、[`mac-disk-space`](https://github.com/MacHelpdesk/mac-disk-space) 同一個系列：先量測，再判讀，最後才動手。

> **狀態：實作中，還不能使用（v0.0.1）。** 讀電源紀錄、判定重開、背景程式單次執行的三支腳本已經寫好並有測試；安裝程式與 skill 還沒有。需求、決定與診斷記在 [MacHelpdesk/mac-helpdesk#19](https://github.com/MacHelpdesk/mac-helpdesk/issues/19)，規格提案在 `docs/spectra/changes/`。

## 第一版的範圍是封閉的

只有這兩件事：

1. **過熱緊急訊號**：系統在電源紀錄裡記下的過熱緊急訊號與過熱緊急睡眠。
2. **Mac 自己重開之後的事後判讀**：讀 panic 報告與重開原因，說明發生了什麼。

不在範圍內：

- 溫度的數字與風扇轉速。這個工具不量。
- 電池與阻止睡眠（見 `mac-resource-diagnose`）。
- CPU、記憶體、登入時啟動的項目（見 `mac-resource-diagnose`）。
- 闔蓋前的預警。等有資料說明醒著時的熱壓力等級和闔蓋後的訊號有關聯，再另外評估。
- 其他系統問題。之後一種一張 issue。

這個工具說的是「系統記了過熱緊急訊號」，不是「機器過熱」：它讀的是系統的紀錄，沒有量溫度。

## 它要解決什麼

下面四項各在一台機器上觀察到一次（macOS 27.3，Apple silicon 的 MacBook Pro），其他機型與版本還沒有驗證：

| 你看到的 | 紀錄裡的 |
|---|---|
| 打開蓋子，螢幕亮幾秒就又關掉，反覆好幾次 | 系統正在反覆進入過熱緊急睡眠；畫面上沒有任何說明 |
| Mac 自己重開，不知道為什麼 | 重開原因與 panic 報告在診斷報告資料夾；報告寫出後幾分鐘會被系統搬到 `Retired` 子資料夾 |
| 重開之後跑 `pmset -g therm`，看不出剛才發生過什麼 | 這個指令在重開後沒有紀錄；過熱緊急訊號與緊急睡眠記在 `pmset -g log` |
| 以為是第一次發生 | `pmset -g log` 保留的那幾天裡，同樣的訊號已經出現過多次，都在睡眠中被短暫喚醒的時候 |

## 做法（實作中）

- **背景記錄**：一個 launchd agent 記下過熱緊急訊號與過熱緊急睡眠。
- **事後回報**：你下次開蓋或重開之後通知你。訊號出現時螢幕是關的，那個當下的通知沒有人看得到。
- **判讀**：skill 說明睡眠期間發生了什麼；Mac 自己重開之後，說明重開原因。
- **回報只在有後果時發**：系統進入過熱緊急睡眠，或 Mac 自己重開。被系統忽略的訊號只記錄。
- **界線**：讀紀錄與報告、量程序、寫自己的紀錄、發通知直接做；安裝或移除背景程式先問；結束或暫停程序、改電源設定、刪報告、上傳紀錄都不做。要結束程序時轉給 `mac-resource-diagnose` 的 `cpu-fix`。

每一項在實機跑過之前，都不會標成已實測。

## 驗證到哪裡

下面每一列都只在一台機器上看過（macOS 27.3，Apple silicon 的 MacBook Pro，管理者帳號，一種語言設定）。沒有列為已觀察的，都還沒有驗證。

| 行為 | 狀態 | 依據與範圍 |
|---|---|---|
| 背景程式（launchd agent）用 `osascript` 的 `display notification` 發通知 | 觀察到一次 | 背景程式裡指令的結束碼是 0；系統紀錄顯示這則通知歸在 Script Editor（`com.apple.ScriptEditor2`）名下、以橫幅呈現。畫面上的目視還沒有確認 |
| Script Editor 從沒發過通知的 Mac 上，第一次會不會先要求允許 | 未驗證 | 測試的機器上 Script Editor 已經可以發通知 |
| 專注模式開著時，這則通知會不會出現 | 未驗證 | |
| 載入背景程式時，系統自己也跳一則「背景項目」的通知 | 觀察到一次 | 載入的同一時間，系統紀錄裡有一則背景項目的通知被呈現。只看到同時出現，沒有驗證因果 |
| `StartCalendarInterval` 設成每 10 分鐘，醒著時照時刻執行 | 觀察到兩次 | 臨時的背景程式在連續兩個整 10 分鐘的時刻各執行一次 |
| 睡眠結束後補跑一次；短暫喚醒時會不會執行 | 未驗證 | 依據只有系統手冊 `launchd.plist(5)` |
| `kern.waketime` 在短暫喚醒時會不會變；`kern.boottime` 在睡眠、喚醒、時間校正前後會不會變 | 未驗證 | `kern.waketime` 與電源紀錄裡最後一次完整喚醒的時刻比對過一次，相符 |
| `thermal-probe.sh` 讀這台機器的電源紀錄 | 已實測 | 讀一次 6 到 13 秒，機器忙的時候比較慢，幾乎都花在 `pmset -g log` 本身（約 23 MB）；訊號、過熱緊急睡眠與另外兩種寫法（列為 related）都有出現 |
| `system-watch.sh` 用這台機器真的輸入執行 | 已實測 | 第一次執行讀紀錄、記快照、不回報；之後沒有睡過也沒有重開時不讀紀錄，約 1 秒結束 |
| `system-watch.sh` 預設的通知指令（標題與內文以參數傳給 `osascript`） | 觀察到一次 | 從終端機執行；系統紀錄顯示通知被呈現。從背景程式執行這個寫法還沒有驗證 |
| 電源紀錄裡的三個固定字串在其他語言設定下是否相同 | 未驗證 | |
| 另外兩種寫法（`Entering DarkWake state due to 'Thermal Emergency Sleep'`、原因是 `'Dark Wake Thermal Emergency'` 的睡眠）代表什麼 | 未驗證 | 只報筆數，不算過熱緊急睡眠 |
| `reboot-probe.sh` 讀這台機器的診斷報告資料夾 | 已實測 | 那次 Mac 自己重開之後，判定為 self-reboot |
| panic 報告的位置 | 觀察到一次 | 具名的報告在 `Retired`；主資料夾留著一個隱藏的 `.contents.panic`，是一份檔案清單，不是報告本身 |
| 重開紀錄能不能分辨「自己重開」與「使用者重開」 | 未驗證 | 資料夾裡只有一筆重開紀錄，沒有正常重開的可以對照。`Boot faults` 欄位是候選，還不能下結論 |
| 非管理者帳號讀診斷報告資料夾 | 未驗證 | 從資料夾的權限推斷讀不到，沒有用非管理者帳號試過 |
| 其他機型、其他 macOS 版本 | 未驗證 | |

## 這個 repo 只放方法與工具

你的紀錄與個人設定放在 `~/.config/mac-system/`，不放在這個 repo 裡。panic 報告與重開紀錄含機器的識別資訊，只留在那裡。

## 開發

```bash
for t in tests/test_*.sh; do /bin/bash "$t"; done
/bin/bash scripts/check-privacy.sh
```

腳本維持 macOS 內建 `/bin/bash` 3.2 相容，不解析會隨系統語言改變的文字。

## License

MIT
