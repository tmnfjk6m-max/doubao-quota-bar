#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""豆包額度取數器：寫出 state.json 給狀態列 App 讀。

資料來源優先序：
1. 官方 API（需 ~/Doubao/quota_monitor/cookies.txt，內含 doubao.com 的 Cookie 字串）
2. 最新的面板快照 quota_snapshot_*.json（由每日額度報告流程產生）
3. ~/Doubao/quota_monitor/manual.json（手動貼上的數字）

只寫事實：取不到就標 stale，不沿用假數字。
"""
import glob
import json
import os
import re
import sys
import tempfile
import time
import urllib.request
from datetime import datetime, timezone, timedelta

HOME = os.path.expanduser("~")
BASE = os.path.join(HOME, "Doubao/quota_monitor")
STATE = os.path.join(BASE, "state.json")
COOKIE = os.path.join(BASE, "cookies.txt")
MANUAL = os.path.join(BASE, "manual.json")
ASIDE = os.path.join(BASE, "aside.json")
RAW = os.path.join(BASE, "live_raw.json")
LOG = os.path.join(BASE, "logs", "fetch.log")
API = "https://www.doubao.com/alice/commerce/sale/subscription/quota/summary/"
TPE = timezone(timedelta(hours=8))

SNAPSHOT_GLOBS = [
    os.path.join(HOME, "Doubao/chats/*/new-chat-*/doubao_quota/reports/quota_snapshot_*.json"),
    os.path.join(HOME, "Doubao/chats/*/*/doubao_quota/reports/quota_snapshot_*.json"),
    os.path.join(BASE, "inbox/quota_snapshot_*.json"),
]


def log(msg):
    try:
        os.makedirs(os.path.dirname(LOG), exist_ok=True)
        with open(LOG, "a") as f:
            f.write("%s %s\n" % (datetime.now(TPE).strftime("%Y-%m-%d %H:%M:%S"), msg))
    except OSError:
        pass


def write_state(obj):
    os.makedirs(BASE, exist_ok=True)
    fd, tmp = tempfile.mkstemp(dir=BASE, prefix=".state-")
    with os.fdopen(fd, "w") as f:
        json.dump(obj, f, ensure_ascii=False, indent=1)
    os.replace(tmp, STATE)


def latest_report():
    files = []
    for g in SNAPSHOT_GLOBS:
        files.extend(glob.glob(g.replace(".json", ".html")))
    files = [p for p in files if os.path.exists(p)]
    if not files:
        return ""
    files.sort(key=lambda p: os.path.getmtime(p))
    return files[-1]


def latest_snapshot():
    files = []
    for g in SNAPSHOT_GLOBS:
        files.extend(glob.glob(g))
    if not files:
        return None
    files.sort(key=lambda p: os.path.getmtime(p))
    return files[-1]


def from_snapshot(path):
    if not path or not os.path.exists(path):
        return None
    with open(path) as f:
        d = json.load(f)
    panel = d.get("panel") or {}
    if "可用額度" not in panel:
        return None
    pools = {
        "套餐": panel.get("套餐") or panel.get("套餐池"),
        "創作": panel.get("創作") or panel.get("創作池"),
        "贈送": panel.get("贈送") or panel.get("贈送池"),
    }
    plans = []
    for name in ("标准套餐", "进阶套餐", "創作額度包"):
        p = panel.get(name)
        if isinstance(p, dict):
            plans.append({"name": name, "used": p.get("已用"), "total": p.get("總額"),
                          "expire": p.get("到期")})

    # 今日消耗：sums 的 key 形如「11-24（00:01–00:02）」
    today = None
    today_key = datetime.now(TPE).strftime("%m-%d")
    for k, v in (d.get("sums") or {}).items():
        if isinstance(v, (int, float)) and today_key in k:
            today = {"label": k, "value": v}
            break

    return {
        "available": panel.get("可用額度"),
        "pools": pools,
        "plans": plans,
        "today": today,
        "source": "面板快照",
        "source_file": path,
        "snapshot_at": d.get("fetched_at"),
    }


def from_manual():
    if not os.path.exists(MANUAL):
        return None
    try:
        with open(MANUAL) as f:
            d = json.load(f)
        if isinstance(d.get("available"), (int, float)):
            if isinstance(d.get("pools"), dict):
                d["pools"] = {("套餐" if k == "套餐池" else "創作" if k == "創作池" else "贈送" if k == "贈送池" else k): v
                              for k, v in d["pools"].items()}
            d.setdefault("source", "手動")
            d.setdefault("source_file", MANUAL)
            return d
    except (OSError, ValueError):
        pass
    return None


def from_aside():
    """由 aside_poll.py 每 60 秒寫入的即時值（Aside 已登入 cookie 打官方 API）。"""
    if not os.path.exists(ASIDE):
        return None
    try:
        with open(ASIDE) as f:
            d = json.load(f)
        if not isinstance(d.get("available"), (int, float)):
            return None
        name_map = {"套餐": "套餐", "创作": "創作", "贈送": "贈送",
                    "赠送": "贈送", "創作": "創作", "套餐池": "套餐", "創作池": "創作", "贈送池": "贈送"}
        pools = {}
        for k, v in (d.get("pools") or {}).items():
            pools[name_map.get(k, k)] = v
        d["pools"] = pools
        totals = {}
        for k, v in (d.get("totals") or {}).items():
            totals[name_map.get(k, k)] = v
        d["totals"] = totals
        d["source"] = "Aside 官方"
        d.setdefault("source_file", ASIDE)
        return d
    except (OSError, ValueError):
        pass
    return None


def _find_available(obj, depth=0):
    """在未知結構裡找最像『剩餘額度』的整數欄位，找不到回 None。"""
    if depth > 4:
        return None
    if isinstance(obj, dict):
        for k, v in obj.items():
            lk = k.lower()
            if isinstance(v, (int, float)) and not isinstance(v, bool) \
                    and any(t in lk for t in ("avail", "remain", "left", "balance", "quota_total", "total_quota")):
                return int(v)
        for v in obj.values():
            r = _find_available(v, depth + 1)
            if r is not None:
                return r
    elif isinstance(obj, list):
        for v in obj[:10]:
            r = _find_available(v, depth + 1)
            if r is not None:
                return r
    return None


def from_api():
    if not os.path.exists(COOKIE):
        return None
    with open(COOKIE) as f:
        cookie = f.read().strip()
    if not cookie:
        return None
    req = urllib.request.Request(
        API, data=b"{}", method="POST",
        headers={
            "Cookie": cookie,
            "Content-Type": "application/json",
            "User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 "
                          "(KHTML, like Gecko) Chrome/140.0 Safari/537.36",
            "Referer": "https://www.doubao.com/chat/",
            "Origin": "https://www.doubao.com",
        },
    )
    try:
        with urllib.request.urlopen(req, timeout=15) as resp:
            body = resp.read().decode("utf-8", "replace")
    except Exception as e:  # noqa: BLE001
        log("API 失敗：%s" % e)
        return None
    try:
        d = json.loads(body)
    except ValueError:
        log("API 回傳非 JSON")
        return None
    with open(RAW, "w") as f:
        json.dump(d, f, ensure_ascii=False, indent=1)
    code = d.get("code", d.get("status_code"))
    if code not in (0, 200, None):
        log("API code=%s msg=%s" % (code, str(d.get("message"))[:80]))
        return None
    avail = _find_available(d.get("data") or d)
    if avail is None:
        log("API 通但欄位未識別，原始存 live_raw.json")
        return None
    return {"available": avail, "source": "官方 API", "source_file": API, "snapshot_at": None}


def main():
    cands = [c for c in (from_aside(), from_api(), from_manual(), from_snapshot(latest_snapshot() or "")) if c]

    def _ts(c):
        try:
            t = datetime.fromisoformat(c.get("snapshot_at") or "")
            return t.replace(tzinfo=TPE) if t.tzinfo is None else t
        except ValueError:
            return datetime(1970, 1, 1, tzinfo=TPE)

    data = max(cands, key=lambda c: (c.get("source") in ("官方 API", "Aside 官方"), _ts(c))) if cands else None
    if data is None:
        write_state({
            "ok": False, "updated_at": datetime.now(TPE).isoformat(timespec="seconds"),
            "note": "尚無任何可用資料：需先跑一次額度報告，或放入 cookies.txt / manual.json",
        })
        log("無資料來源")
        return 1

    now = datetime.now(TPE)
    age_h = None
    if data.get("snapshot_at"):
        try:
            t = datetime.fromisoformat(data["snapshot_at"])
            if t.tzinfo is None:
                t = t.replace(tzinfo=TPE)
            age_h = round((now - t).total_seconds() / 3600, 1)
        except ValueError:
            pass
    data.update({
        "ok": True,
        "updated_at": now.isoformat(timespec="seconds"),
        "stale_hours": age_h,
        "today": data.get("today"),
        "pools": data.get("pools") or {},
        "plans": data.get("plans") or [],
        "report_file": latest_report(),
    })
    write_state(data)
    log("更新 available=%s source=%s age=%sh" % (data.get("available"), data.get("source"), age_h))
    return 0


if __name__ == "__main__":
    sys.exit(main())
