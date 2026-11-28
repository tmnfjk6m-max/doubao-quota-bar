#!/bin/bash
# 安裝：編譯 App → 複製到 /Applications → 設為「登入項目」自動啟動
# 註 1：launchd 在這台機器上無法直接啟動 GUI App（會卡住），故改用登入項目（LaunchServices）。
# 註 2：launchd 也無法從含中文的路徑啟動程式，所以 App 放在 ASCII 路徑。
set -euo pipefail
cd "$(dirname "$0")"
APP_DST="/Applications/DoubaoQuotaBar.app"

bash build.sh

rm -rf "$APP_DST"
cp -R "豆包額度.app" "$APP_DST"

# 清掉舊的 launchd 設定，避免重複啟動
launchctl bootout "gui/$(id -u)/com.chenhaowei.quotabar" >/dev/null 2>&1 || true
rm -f "$HOME/Library/LaunchAgents/com.chenhaowei.quotabar.plist"

# 登入項目（先刪掉指向同一個 App 的舊項目，避免重複）
osascript -e "tell application \"System Events\" to delete every login item whose path is \"$APP_DST\"" >/dev/null 2>&1 || true
osascript -e "tell application \"System Events\" to make login item at end with properties {path:\"$APP_DST\", hidden:true, name:\"豆包額度\"}" >/dev/null

# 重新啟動 App
pkill -x QuotaBar >/dev/null 2>&1 || true
sleep 1
open -g "$APP_DST"
echo "已安裝：${APP_DST}（已加入登入項目「豆包額度」）"
