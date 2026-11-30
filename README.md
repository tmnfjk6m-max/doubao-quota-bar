# 豆包額度狀態列監視器（Doubao Quota Bar）

macOS 狀態列上的豆包工作額度監視器：原生 AppKit、無 Dock 圖示、每 10 秒刷新，菜單與豆包工作面板同構。

![狀態列實拍](screenshots/status_bar.png)

> 實機狀態列：`套 4,154(贈 0)/創 1,444` — 套餐與贈送併為一段、贈送以括號標註且不相加，創作獨立一池；套餐與創作按比例為橙、贈送為紅。

![對話框](screenshots/01_對話框.png)

## 功能

- **顯示剩餘額度**，不是總額；標題格式 `套 4,297(贈 0)/創 1,444`
- **分池顯示**：套餐、創作、贈送三池各自獨立，數字不相加
- **贈送額度**以括號緊貼套餐數字，`(贈 0)` 不與套餐相加
- **比例變色**：每池按「剩餘／該池總額」計算，<10% 紅、<50% 橙、其餘綠
- **超寬自動退守**：全形 `｜` → 半形 `/` → 純數字，三階皆保留贈送括號
- **資料過期**（>26 小時）轉灰

## 架構

```
QuotaBar.swift     AppKit 狀態列 App（標題、菜單、10 秒 timer）
fetch_quota.py     取數匯總，輸出 state.json
aside_fetch.js     Aside REPL 腳本，帶瀏覽器 cookie 打官方額度端點
aside_poll.py      每 60 秒跑 aside_fetch.js，寫 aside.json
aside_mirror.py    跨機鏡像（讀 iCloud 由另一台產出的 aside.json）
build.sh / install.sh
```

官方額度端點（需登入態 cookie）：

```
POST https://www.doubao.com/alice/commerce/sale/subscription/quota/summary/?aid=497858&device_platform=web
```

回傳 `data.quota_blance_usage[]`，每列 `{category,title,total_amount,used_amount,used_percent}`，剩餘 = `total_amount − used_amount`。

## 已知限制

- launchd 排程環境下 `aside repl` 會 90 秒超時（互動 shell 1.1 秒正常），故跨機排程採「一台取數、另一台讀 iCloud 鏡像」
- 需 Screen Recording / Accessibility 授權才能在登入後自動出現狀態列

## 授權

個人使用，程式碼可自由參考。

## 改進建議 / Feedback

此倉長期開放改進窗口，舉凡錯漏、功能、用法與文件之議，皆樂於收受。填表時於「這是哪一個專案」選本倉即可；選單最末有「其他」，可自由填寫。

- **[填寫改進意見表單](https://ecny0csqbqji.feishu.cn/share/base/shrcnwH7uzeamx0a1tLhLMfnfuc)**
- **[全部專案總覽](https://tmnfjk6m-max.github.io/project-feedback/)**

Suggestions are welcome through the Feishu feedback form: https://ecny0csqbqji.feishu.cn/share/base/shrcnwH7uzeamx0a1tLhLMfnfuc
