#!/usr/bin/env bash
# 部署「一筆旅費的故事｜Dennis 林青鋒」網頁版到 https://aidok.us/ei115-Dennis/
# 用法：sudo bash deploy.sh   （在 aidok.us 主機上、這個資料夾裡執行）
# 做的事：
#   1. 核對檔案完整性（SHA256SUMS）
#   2. 把 site/ 放到 /var/www/ei115-Dennis（舊版保留在 /var/www/ei115-Dennis.old）
#   3. 在 Caddyfile 的 aidok.us 網站區塊加上 /ei115-Dennis 路徑（先備份，驗證失敗會自動還原）
#   4. 重新載入 Caddy，並在本機測試網址
set -euo pipefail

[ "$(id -u)" -eq 0 ] || exec sudo bash "$0" "$@"

HERE="$(cd "$(dirname "$0")" && pwd)"
SRC="$HERE/site"
DEST=/var/www/ei115-Dennis
CF="${CADDYFILE:-/etc/caddy/Caddyfile}"

say(){ printf '\n== %s ==\n' "$*"; }

say "1/4 核對檔案"
command -v caddy >/dev/null || { echo "找不到 caddy，這台主機可能不是 aidok.us 的主機，停止。"; exit 1; }
[ -f "$CF" ] || { echo "找不到 $CF，停止。"; exit 1; }
[ -f "$SRC/index.html" ] || { echo "找不到 $SRC/index.html，請在部署包資料夾裡執行。"; exit 1; }
( cd "$HERE" && sha256sum --quiet -c SHA256SUMS ) || { echo "檔案核對失敗，停止。"; exit 1; }
echo "檔案完整：$(find "$SRC" -type f | wc -l) 個"

say "2/4 放置網站檔案"
install -d -m 755 /var/www
rm -rf "$DEST.new"
cp -r "$SRC" "$DEST.new"
chown -R root:root "$DEST.new"
find "$DEST.new" -type d -exec chmod 755 {} +
find "$DEST.new" -type f -exec chmod 644 {} +
if [ -d "$DEST" ]; then rm -rf "$DEST.old"; mv "$DEST" "$DEST.old"; fi
mv "$DEST.new" "$DEST"
echo "已放到 $DEST"

say "3/4 設定 Caddy 路徑"
if grep -q 'ei115-Dennis' "$CF"; then
  echo "Caddyfile 已有 /ei115-Dennis 設定，不重複加入。"
else
  BAK="$CF.bak.$(date +%Y%m%d%H%M%S)"
  cp -p "$CF" "$BAK"
  echo "已備份 Caddyfile：$BAK"
  python3 - "$CF" <<'PY'
import re, sys
path = sys.argv[1]
lines = open(path, encoding="utf-8").read().split("\n")
block = [
    "    # ei115-Dennis：一筆旅費的故事（網頁版簡報）",
    "    redir /ei115-Dennis /ei115-Dennis/ 308",
    "    handle_path /ei115-Dennis/* {",
    "        root * /var/www/ei115-Dennis",
    "        header Cache-Control \"public, max-age=300\"",
    "        file_server",
    "    }",
]
out, hits = [], 0
for line in lines:
    out.append(line)
    s = line.strip()
    # 網站區塊的開頭：位址行（不縮排）含 aidok.us，並以 { 結尾
    if line[:1] not in (" ", "\t", "#") and s.endswith("{"):
        addrs = [a.strip() for a in s[:-1].replace(",", " ").split()]
        hosts = {re.sub(r"^https?://", "", a).split(":")[0] for a in addrs}
        if hosts & {"aidok.us", "www.aidok.us"}:
            out.extend(block)
            hits += 1
if hits == 0:
    sys.exit("Caddyfile 裡找不到 aidok.us 的網站區塊，沒有修改。")
open(path, "w", encoding="utf-8").write("\n".join(out))
print(f"已加入 {hits} 個網站區塊")
PY
  if ! caddy validate --config "$CF" --adapter caddyfile >/tmp/ei115-validate.log 2>&1; then
    cp -p "$BAK" "$CF"
    echo "Caddy 設定驗證失敗，已還原原本的 Caddyfile。錯誤如下："
    tail -20 /tmp/ei115-validate.log
    exit 1
  fi
  echo "Caddy 設定驗證通過"
fi
systemctl reload caddy
sleep 2

say "4/4 測試網址"
ok=1
for u in "/ei115-Dennis/" "/ei115-Dennis/assets/$(ls "$DEST/assets" | head -1)"; do
  code=$(curl -s -o /dev/null -w '%{http_code}' --resolve aidok.us:443:127.0.0.1 "https://aidok.us$u" || true)
  echo "https://aidok.us$u → $code"
  [ "$code" = "200" ] || ok=0
done
code=$(curl -s -o /dev/null -w '%{http_code} %{redirect_url}' --resolve aidok.us:443:127.0.0.1 "https://aidok.us/ei115-Dennis" || true)
echo "https://aidok.us/ei115-Dennis → $code"
if [ "$ok" = 1 ]; then
  echo
  echo "完成！網址：https://aidok.us/ei115-Dennis"
else
  echo
  echo "網站檔案已放好，但本機測試沒有回 200，請把上面的輸出回報。"
  exit 1
fi
