# mac-system

系統記了過熱緊急訊號、或 Mac 自己重開之後，告訴你發生了什麼。

與 [`mac-resource-diagnose`](https://github.com/MacHelpdesk/mac-resource-diagnose)、[`mac-disk-space`](https://github.com/MacHelpdesk/mac-disk-space) 同一個系列：先量測，再判讀，最後才動手。

> **狀態：設計中（v0.0.1）。** 這個 repo 目前只有骨架，還沒有可用的 skill、腳本或背景程式。需求、決定與診斷記在 [MacHelpdesk/mac-helpdesk#19](https://github.com/MacHelpdesk/mac-helpdesk/issues/19)，規格提案在 `docs/spectra/changes/`。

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

## 預計的做法（尚未實作）

- **背景記錄**：一個 launchd agent 記下過熱緊急訊號與過熱緊急睡眠。
- **事後回報**：你下次開蓋或重開之後通知你。訊號出現時螢幕是關的，那個當下的通知沒有人看得到。
- **判讀**：skill 說明睡眠期間發生了什麼；Mac 自己重開之後，說明重開原因。
- **回報只在有後果時發**：系統進入過熱緊急睡眠，或 Mac 自己重開。被系統忽略的訊號只記錄。
- **界線**：讀紀錄與報告、量程序、寫自己的紀錄、發通知直接做；安裝或移除背景程式先問；結束或暫停程序、改電源設定、刪報告、上傳紀錄都不做。要結束程序時轉給 `mac-resource-diagnose` 的 `cpu-fix`。

每一項在實機跑過之前，都不會標成已實測。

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
