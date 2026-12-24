#!/bin/bash
# tools/order-push.sh — 依 README.md 目錄順序重排 Repositories 頁（pushed_at 新者在上）
#
# 用法：在本 repo 的 checkout 內執行：  bash tools/order-push.sh
# 需求：git（GCM 憑證已登入）、python、curl
#
# 推送順序：先推 Galen-Chu（本 repo → 落最底），再推目錄第 N..1 筆（第 1 筆最後推＝最頂）。
# 私有 repo（如 Obsidian_*）照推，只影響登入者自己的視圖，不影響公開頁。
# 注意：對本 repo 的任何後續推送都會讓它跳回最頂，之後重跑本腳本即可恢復。
set -u
cd "$(dirname "$0")/.."

README=README.md
TMP=$(mktemp -d)
LOG=$TMP/progress.log
: > "$LOG"
KEEPLOG=""
trap '[ -z "$KEEPLOG" ] && rm -rf "$TMP"' EXIT

# 1) 從 README 解出 1..N 的 repo 名稱（Windows python 輸出 CRLF，須除 \r）
LIST=$(python - "$README" <<'PY' | tr -d '\r'
import io, re, sys
s = io.open(sys.argv[1], encoding='utf-8').read()
rows = re.findall(r'^\| (\d+) \| (.*?) \|', s, re.M)
items = []
for num, cell in rows:
    m = re.match(r'\[([^\]]+)\]\(https://github\.com/Galen-Chu/[^)]+\)', cell)
    items.append((int(num), m.group(1) if m else cell.strip()))
items.sort()
for _, name in items:
    print(name)
PY
)
N=$(echo "$LIST" | grep -c .)
echo "parsed repos: $N" >> "$LOG"

MSG="chore: 更新 repo 顯示順序

Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>"

do_push() {
  local name=$1
  local d=$TMP/wt_$name
  if ! timeout 90 git clone --quiet --depth 1 "https://github.com/Galen-Chu/$name.git" "$d" >>"$LOG" 2>&1; then
    echo "FAIL-CLONE $name" >> "$LOG"; return 1
  fi
  local br
  br=$(git -C "$d" symbolic-ref --short HEAD)
  if ! git -C "$d" commit --allow-empty --quiet -m "$MSG" >>"$LOG" 2>&1; then
    echo "FAIL-COMMIT $name" >> "$LOG"; return 1
  fi
  if ! timeout 120 git -C "$d" push --quiet origin "HEAD:$br" >>"$LOG" 2>&1; then
    sleep 5
    if ! timeout 120 git -C "$d" push --quiet origin "HEAD:$br" >>"$LOG" 2>&1; then
      sleep 20
      if ! timeout 120 git -C "$d" push --quiet origin "HEAD:$br" >>"$LOG" 2>&1; then
        echo "FAIL-PUSH $name" >> "$LOG"; return 1
      fi
    fi
  fi
  echo "OK $name ($br)" >> "$LOG"
  return 0
}

# 2) 順序：Galen-Chu、N、N-1、…、1
echo "--- push Galen-Chu (profile, lands bottom)" >> "$LOG"
do_push Galen-Chu
sleep 10
echo "$LIST" | tr -d '\r' | tac | while read -r name; do
  [ -z "$name" ] && continue
  echo "--- push $name" >> "$LOG"
  do_push "$name"
  sleep 10
done

echo "=== ALL DONE ===" >> "$LOG"
# 3) 驗證：匿名 API 依 pushed_at 排序列出公開 repo 順序（私有庫不會出現，屬正常）
sleep 30
echo "--- repositories page order (top first):" >> "$LOG"
curl -s "https://api.github.com/users/Galan-Chu/repos?sort=pushed&per_page=100" \
  | python -c "import json,sys; [print(r['name']) for r in json.load(sys.stdin)]" >> "$LOG" 2>&1
if grep -q '^FAIL' "$LOG"; then
  KEEPLOG=1
  echo "FAILURES:"
  grep '^FAIL' "$LOG"
  sed -n '/FAIL/=' "$LOG" >/dev/null
fi
echo "done: $(grep -c '^OK' "$LOG") OK, $(grep -c '^FAIL' "$LOG") FAIL (log: $LOG)"
