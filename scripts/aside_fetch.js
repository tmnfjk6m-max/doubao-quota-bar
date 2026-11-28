// 抓豆包额度（Aside 带 cookie）→ 输出一行 JSON
const tabs = await listBrowserTabs();
const hit = (tabs || []).find(t => (t.url || '').includes('doubao.com'));
const page = hit ? await attachBrowserTab(hit.targetId) : await openTab('https://www.doubao.com/chat/');
await page.waitForTimeout(700);
const r = await fetch('https://www.doubao.com/alice/commerce/sale/subscription/quota/summary/?aid=497858&device_platform=web', { method: 'POST', headers: { accept: 'application/json', 'content-type': 'application/json' }, body: '{}' });
const j = await r.json();
const d = j.data || {};
const toNum = s => Number(String(s == null ? '' : s).replace(/[^0-9.\-]/g, '')) || 0;
const pools = {};
const totals = {};
for (const row of (d.quota_blance_usage || [])) {
  const total = toNum(row.total_amount);
  const left = total - toNum(row.used_amount);
  pools[row.title] = Math.max(0, Math.round(left));
  totals[row.title] = Math.round(total);
}
const avail = toNum(d.quota_remaining_amount);
console.log('QUOTAJSON=' + JSON.stringify({ ok: true, status: r.status, code: j.code || 0, available: avail, pools, totals, snapshot_at: new Date().toISOString() }));
