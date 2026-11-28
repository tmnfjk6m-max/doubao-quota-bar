#!/usr/bin/env python3
"""透過 Aside（已登入豆包）每輪抓一次真實額度，寫 aside.json 給 fetch_quota.py 優先採用。"""

import json
import os
import re
import subprocess
from datetime import datetime, timezone, timedelta

HOME = os.path.expanduser("~")
BASE = os.path.join(HOME, "Doubao/quota_monitor")
OUT = os.path.join(BASE, "aside.json")
LOG = os.path.join(BASE, "logs", "aside.log")
JS = os.path.join(BASE, "aside_fetch.js")
TPE = timezone(timedelta(hours=8))
ASIDE = "/Users/chenhaowei/.local/bin/aside"


def log(msg):
    os.makedirs(os.path.dirname(LOG), exist_ok=True)
    with open(LOG, "a") as f:
        f.write("%s %s\n" % (datetime.now(TPE).strftime("%Y-%m-%d %H:%M:%S"), msg))


def main():
    try:
        p = subprocess.run([ASIDE, "repl", "--file", JS], capture_output=True, text=True, timeout=90)
    except (OSError, subprocess.TimeoutExpired) as e:
        log("aside 執行失敗：%s" % e)
        return 1
    out = (p.stdout or "") + (p.stderr or "")
    m = re.search(r"QUOTAJSON=(\{.*\})", out)
    if not m:
        log("取不到 QUOTAJSON：%s" % out.strip().replace("\n", " ")[-160:])
        return 1
    try:
        d = json.loads(m.group(1))
    except ValueError as e:
        log("JSON 解析失敗：%s" % e)
        return 1
    if not d.get("ok") or not isinstance(d.get("available"), (int, float)):
        log("API 回非成功（code=%s）" % d.get("code"))
        return 1
    d["snapshot_at"] = datetime.now(TPE).isoformat(timespec="seconds")
    d["source"] = "Aside 官方"
    with open(OUT + ".tmp", "w") as f:
        json.dump(d, f, ensure_ascii=False)
    os.replace(OUT + ".tmp", OUT)
    # 同步一份到 iCloud，供另一台（未登入 Aside）鏡像使用
    cl = os.path.join(HOME, "Library/Mobile Documents/com~apple~CloudDocs/交接/quotabar_live.json")
    try:
        with open(cl, "w") as f:
            json.dump(d, f, ensure_ascii=False)
    except OSError as e:
        log("寫 iCloud 失敗：%r" % (e,))
    log("更新 available=%s pools=%s" % (d["available"], d.get("pools")))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
