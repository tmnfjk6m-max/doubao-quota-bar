import AppKit

let home = NSHomeDirectory()
let baseDir = home + "/Doubao/quota_monitor"
let statePath = baseDir + "/state.json"
let fetchScript = baseDir + "/fetch_quota.py"

func num(_ v: Any?) -> Double? {
    if let d = v as? Double { return d }
    if let i = v as? Int { return Double(i) }
    if let n = v as? NSNumber { return n.doubleValue }
    if let s = v as? String { return Double(s) }
    return nil
}

func fmtInt(_ v: Double?) -> String {
    guard let v = v else { return "—" }
    let f = NumberFormatter()
    f.numberStyle = .decimal
    f.maximumFractionDigits = (v == v.rounded()) ? 0 : 2
    return f.string(from: NSNumber(value: v)) ?? "\(Int(v))"
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    let menu = NSMenu()
    var state: [String: Any] = [:]
    var lastFetch = Date.distantPast
    var fetching = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        let dup = NSRunningApplication.runningApplications(withBundleIdentifier: "com.chenhaowei.quotabar")
        if dup.count > 1 {
            NSApp.terminate(nil)
            return
        }
        menu.delegate = self
        statusItem.menu = menu
        statusItem.button?.title = "剩 …"
        statusItem.button?.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        reload()
        fetchNow()
        // 每 10 秒：重讀狀態列數字 + 重新取數
        Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { _ in
            self.reload()
            self.fetchNow()
        }
    }

    func reload() {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: statePath)),
              let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            setTitle("剩 ?", color: .secondaryLabelColor)
            return
        }
        state = obj
        let ok = obj["ok"] as? Bool ?? false
        let stale = (num(obj["stale_hours"]) ?? 0) > 26
        guard ok, let avail = num(obj["available"]) else {
            setTitle("剩 ?", color: .secondaryLabelColor)
            return
        }

        let pools = obj["pools"] as? [String: Any] ?? [:]
        let planV = firstPool(pools, ["套餐", "套餐池"])
        let createV = firstPool(pools, ["創作", "創作池"])
        let giftV = firstPool(pools, ["贈送", "贈送池"])
        let totals = obj["totals"] as? [String: Any] ?? [:]
        let planT = firstPool(totals, ["套餐", "套餐池"])
        let createT = firstPool(totals, ["創作", "創作池"])
        let giftT = firstPool(totals, ["贈送", "贈送池"])

        // (e) pools 缺失或兩池皆無 → 退為單一合計標題（仍用 fmtInt，不可空白）
        guard planV != nil || createV != nil else {
            let color: NSColor = stale ? .secondaryLabelColor : poolColor(avail)
            setTitle(fmtInt(avail), color: color)
            return
        }

        let attributed = buildPoolTitle(plan: planV, create: createV, gift: giftV, stale: stale, planTotal: planT, createTotal: createT, giftTotal: giftT)
        guard let button = statusItem.button else { return }
        button.attributedTitle = attributed
    }

    func setTitle(_ text: String, color: NSColor) {
        guard let button = statusItem.button else { return }
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium),
            .foregroundColor: color
        ]
        button.attributedTitle = NSAttributedString(string: text, attributes: attrs)
    }

    // 比例門檻：剩餘/該池總額 <10% 紅、<50% 橙、其餘綠；沒有總額時退回舊絕對門檻
    func poolColor(_ v: Double?, total: Double? = nil) -> NSColor {
        guard let v = v else { return .secondaryLabelColor }
        if let t = total, t > 0 {
            let r = v / t
            if r < 0.1 { return .systemRed }
            if r < 0.5 { return .systemOrange }
            return .systemGreen
        }
        if v >= 10000 { return .systemGreen }
        if v >= 3000 { return .systemOrange }
        return .systemRed
    }

    func firstPool(_ pools: [String: Any], _ keys: [String]) -> Double? {
        for k in keys { if let v = num(pools[k]) { return v } }
        return nil
    }

    func buildPoolTitle(plan: Double?, create: Double?, gift: Double?, stale: Bool, planTotal: Double?, createTotal: Double?, giftTotal: Double?) -> NSAttributedString {
        let font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        let labelColor = NSColor.secondaryLabelColor
        func makeAttr(_ s: String, _ color: NSColor) -> NSAttributedString {
            NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: color])
        }
        func numberColor(_ v: Double?, _ total: Double?) -> NSColor {
            if stale { return .secondaryLabelColor }
            return poolColor(v, total: total)
        }
        let planText = plan.map { fmtInt($0) } ?? "—"
        let createText = create.map { fmtInt($0) } ?? "—"
        let giftText = gift.map { fmtInt($0) } ?? "—"

        func compose(separator: String, withLabels: Bool) -> NSMutableAttributedString {
            let m = NSMutableAttributedString()
            if withLabels { m.append(makeAttr("套 ", labelColor)) }
            m.append(makeAttr(planText, numberColor(plan, planTotal)))
            // 贈送：獨立取 pools["贈送"] 原值，半形括號緊貼套餐數字之後；不與套餐相加、不覆蓋套餐
            m.append(makeAttr("(", labelColor))
            m.append(makeAttr("贈", labelColor))
            m.append(makeAttr(giftText, numberColor(gift, giftTotal)))
            m.append(makeAttr(")", labelColor))
            m.append(makeAttr(separator, labelColor))
            if withLabels { m.append(makeAttr("創 ", labelColor)) }
            m.append(makeAttr(createText, numberColor(create, createTotal)))
            return m
        }

        let margin: CGFloat = 10
        // 階梯退守：方案 B 全形 ｜ → 方案 B 半形 / → 方案 C 純數字
        let tier1 = compose(separator: "｜", withLabels: true)
        let w1 = tier1.size().width
        if w1 + margin <= 150 {
            NSLog("[E-065] title tier=B(fullbar) contentW=%.2f withMargin=%.2f", w1, w1 + margin)
            return tier1
        }
        let tier2 = compose(separator: "/", withLabels: true)
        let w2 = tier2.size().width
        if w2 + margin <= 150 {
            NSLog("[E-065] title tier=B(slash) contentW=%.2f withMargin=%.2f", w2, w2 + margin)
            return tier2
        }
        let tier3 = compose(separator: "｜", withLabels: false)
        let w3 = tier3.size().width
        NSLog("[E-065] title tier=C(pure-number) contentW=%.2f withMargin=%.2f", w3, w3 + margin)
        return tier3
    }

    func fetchNow() {
        guard !fetching else { return }
        fetching = true
        lastFetch = Date()
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        p.arguments = [fetchScript]
        var env = ProcessInfo.processInfo.environment
        env.removeValue(forKey: "PYTHONNOUSERSITE")
        p.environment = env
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        p.terminationHandler = { proc in
            DispatchQueue.main.async {
                self.fetching = false
                self.reload()
            }
        }
        do { try p.run() } catch {
            fetching = false
            NSLog("QuotaBar spawn error: %@", String(describing: error))
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        reload()
        menu.removeAllItems()

        if let avail = num(state["available"]), state["ok"] as? Bool ?? false {
            let pools = state["pools"] as? [String: Any] ?? [:]
            for (label, keys) in [("套餐", ["套餐", "套餐池"]), ("創作", ["創作", "創作池"]), ("贈送", ["贈送", "贈送池"])] {
                for k in keys {
                    if let v = num(pools[k]) {
                        addRow(menu, label, fmtInt(v))
                        break
                    }
                }
            }
            add(menu, "可用額度  \(fmtInt(avail))", enabled: false, bold: true)
            if let today = state["today"] as? [String: Any], let v = num(today["value"]) {
                add(menu, "今日已消耗 \(fmtInt(v))", enabled: false)
            }
            menu.addItem(NSMenuItem.separator())
            if let plans = state["plans"] as? [[String: Any]] {
                for p in plans {
                    let name = p["name"] as? String ?? "方案"
                    let used = num(p["used"]), total = num(p["total"])
                    var line = "\(name)  剩 \(fmtInt(total.map { $0 - (used ?? 0) }))"
                    if let t = total, let u = used {
                        line += "（已用 \(fmtInt(u)) / 總 \(fmtInt(t))"
                    } else if let t = total {
                        line += "（總 \(fmtInt(t))"
                    }
                    if let e = p["expire"] as? String, !e.isEmpty { line += "・到期 \(e)" }
                    if line.contains("（") { line += "）" }
                    add(menu, line, enabled: false)
                }
            }
            menu.addItem(NSMenuItem.separator())
        } else {
            add(menu, "尚無額度資料", enabled: false)
            add(menu, "需先在本機產生一次額度報告，或放入 cookies.txt", enabled: false)
            menu.addItem(NSMenuItem.separator())
        }

        let source = state["source"] as? String ?? "—"
        if let updated = state["updated_at"] as? String {
            let clock = updated.count > 19 ? String(updated.suffix(14).prefix(8)) : updated
            add(menu, "每 10 秒刷新・上次 \(clock)", enabled: false)
        }
        if let snap = state["snapshot_at"] as? String {
            let age = num(state["stale_hours"]).map { String(format: "（%.1f 小時前）", $0) } ?? ""
            add(menu, "資料：\(source) \(snap)\(age)", enabled: false)
        } else {
            add(menu, "資料：\(source)", enabled: false)
        }
        if let note = state["note"] as? String, !note.isEmpty {
            add(menu, note, enabled: false)
        }
        menu.addItem(NSMenuItem.separator())

        let refresh = NSMenuItem(title: fetching ? "重新整理中…" : "立即重新整理", action: #selector(doRefresh), keyEquivalent: "r")
        refresh.target = self
        refresh.isEnabled = !fetching
        menu.addItem(refresh)

        let report = NSMenuItem(title: "開啟最新額度報告", action: #selector(openReport), keyEquivalent: "o")
        report.target = self
        if !latestReport().isEmpty { menu.addItem(report) }

        let folder = NSMenuItem(title: "開啟監視器資料夾", action: #selector(openFolder), keyEquivalent: "")
        folder.target = self
        menu.addItem(folder)

        menu.addItem(NSMenuItem.separator())
        let quit = NSMenuItem(title: "結束豆包額度監視器", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quit)
    }

    func addRow(_ menu: NSMenu, _ name: String, _ value: String) {
        let title = name + "\u{3000}\u{3000}" + value
        let it = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        it.attributedTitle = NSAttributedString(string: title, attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .regular),
            .foregroundColor: NSColor.secondaryLabelColor
        ])
        it.isEnabled = false
        menu.addItem(it)
    }

    func add(_ menu: NSMenu, _ title: String, enabled: Bool, bold: Bool = false) {
        let it = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        it.isEnabled = false
        if bold {
            it.attributedTitle = NSAttributedString(string: title, attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .semibold),
                .foregroundColor: NSColor.labelColor
            ])
        }
        _ = enabled
        menu.addItem(it)
    }

    func latestReport() -> String {
        if let r = state["report_file"] as? String, FileManager.default.fileExists(atPath: r) { return r }
        return ""
    }

    @objc func doRefresh() { fetchNow() }

    @objc func openReport() {
        let path = latestReport()
        if !path.isEmpty { NSWorkspace.shared.open(URL(fileURLWithPath: path)) }
    }

    @objc func openFolder() {
        NSWorkspace.shared.open(URL(fileURLWithPath: baseDir))
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
