#!/bin/bash
# test_skills — the three skills exist, each states its boundaries as a closed list, and
# a command that needs the user's consent is written only where it belongs.
#
# These are checks on text. They look for the headings, commands and sentences that the
# spec lists, and for where each may appear. They do not show what a model does after
# reading a skill.

set -u
cd "$(dirname "$0")/.." || exit 2
SK=plugin/skills
ALL="reboot-diagnose system-watch thermal-diagnose"
H_DO='### 直接做，做完回報'
H_ASK='### 先問，使用者在這次對話同意才做'
H_NEVER='### 不做'

pass=0; fail=0
ok()  { pass=$((pass+1)); }
bad() { fail=$((fail+1)); echo "FAIL: $1"; }
eq()  { if [ "$2" = "$3" ]; then ok; else bad "$1: expected [$2] got [$3]"; fi; }

# front SKILL KEY: the value of a one-line frontmatter key
front() { awk -v k="$2" 'NR == 1 && $0 != "---" { exit } NR > 1 && $0 == "---" { exit } index($0, k ": ") == 1 { print substr($0, length(k) + 3) }' "$SK/$1/SKILL.md" 2>/dev/null; }
# owners TEXT: the skills whose SKILL.md contains TEXT, in ALL order
owners() { local s o=""; for s in $ALL; do grep -qF -- "$1" "$SK/$s/SKILL.md" 2>/dev/null && o="$o$s "; done; printf '%s' "$o"; }
has()    { if grep -qF -- "$2" "$SK/$1/SKILL.md" 2>/dev/null; then ok; else bad "$1 does not contain \"$2\""; fi; }
# section SKILL HEADING: the lines under the first heading that starts with HEADING, up
# to the next heading of any level
section() { awk -v h="$2" 'on && /^#/ { exit } on { print } index($0, h) == 1 { on = 1 }' "$SK/$1/SKILL.md" 2>/dev/null; }
in_section()     { if section "$1" "$2" | grep -qF -- "$3"; then ok; else bad "$1: \"$3\" is not under \"$2\""; fi; }
not_in_section() { if section "$1" "$2" | grep -qF -- "$3"; then bad "$1: \"$3\" is under \"$2\""; else ok; fi; }

# spec-example: system-skills / skill names and boundary headings
eq "skill directories" "$ALL " "$(find "$SK" -mindepth 1 -maxdepth 1 -type d 2>/dev/null | sed 's|.*/||' | sort | tr '\n' ' ')"
for s in $ALL; do
  eq "$s: frontmatter name" "$s" "$(front "$s" name)"
  if [ -n "$(front "$s" description)" ]; then ok; else bad "$s: description is empty"; fi
  eq "$s: one \"## 行為界線\"" "1" "$(grep -cx -- '## 行為界線' "$SK/$s/SKILL.md" 2>/dev/null)"
  for h in "$H_DO" "$H_ASK" "$H_NEVER"; do
    eq "$s: one heading that starts with \"$h\"" "1" "$(grep -c -- "^$h" "$SK/$s/SKILL.md" 2>/dev/null)"
  done
done

# spec-example: system-skills / commands that no skill contains
for text in 'kill <pid>' 'pkill' 'killall' 'sudo ' 'pmset -a' 'pmset -b' 'pmset -c'; do
  eq "owners of \"$text\"" "" "$(owners "$text")"
done
eq "owners of thermal-probe.sh" "thermal-diagnose " "$(owners 'thermal-probe.sh')"
eq "owners of reboot-probe.sh" "reboot-diagnose " "$(owners 'reboot-probe.sh')"

# spec-example: system-skills / wording sentences
for s in thermal-diagnose reboot-diagnose; do
  has "$s" '說「系統記了過熱緊急訊號」，不說「機器過熱」。這個工具沒有量溫度。'
done

# spec-example: system-skills / hand-off text and its owners
eq "owners of the hand-off to cpu-fix" "reboot-diagnose thermal-diagnose " "$(owners '`mac-resource-diagnose` 的 `cpu-fix`')"
eq "owners of kill -STOP" "" "$(owners 'kill -STOP')"
eq "owners of kill -9" "" "$(owners 'kill -9')"

# spec-example: system-skills / where the installer commands appear
eq "owners of install-system-watch.sh install" "system-watch " "$(owners 'install-system-watch.sh install')"
eq "owners of install-system-watch.sh uninstall" "system-watch " "$(owners 'install-system-watch.sh uninstall')"
eq "owners of install-system-watch.sh status" "system-watch " "$(owners 'install-system-watch.sh status')"
in_section system-watch "$H_ASK" 'install-system-watch.sh install'
in_section system-watch "$H_ASK" 'install-system-watch.sh uninstall'
not_in_section system-watch "$H_DO" 'install-system-watch.sh install'
not_in_section system-watch "$H_DO" 'install-system-watch.sh uninstall'
in_section system-watch "$H_DO" 'install-system-watch.sh status'

# spec-example: system-skills / verification section and failure sentences
for s in $ALL; do
  eq "$s: one \"## 驗證到哪裡\"" "1" "$(grep -cx -- '## 驗證到哪裡' "$SK/$s/SKILL.md" 2>/dev/null)"
  in_section "$s" '## 驗證到哪裡' 'macOS'
done
has thermal-diagnose '紀錄的格式認不出來或讀不到時，說「這個版本或語言沒有驗證過」，不說「沒有事件」。'
has thermal-diagnose '其他帶過熱緊急字樣的睡眠轉換只報筆數，意義沒有驗證。'
has reboot-diagnose '讀不到 panic 報告時，說讀不到，不嘗試取得權限。'
has reboot-diagnose 'undetermined'

# spec-example: system-skills / pending report step in every skill
eq "owners of pending-report" "$ALL " "$(owners 'pending-report')"
eq "owners of the remove-after-telling sentence" "$ALL " "$(owners '告訴使用者之後才刪除')"

# spec-example: system-skills / sentences about raw reports
has reboot-diagnose 'panic 報告與重開紀錄的原文、路徑、檔名都不寫進紀錄、issue 或 repo，也不複製檔案。'
has thermal-diagnose '紀錄裡只寫程序名稱與百分比，不寫指令列。'

echo "test_skills: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
