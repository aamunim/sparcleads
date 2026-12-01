// node prerender.js <buildDir> <outDir>
// Renders every screen to a standalone static HTML file plus screens.json.
const { chromium } = require('playwright');
const fs = require('fs'); const path = require('path');
const [build, out] = process.argv.slice(2);
const canvas = JSON.parse(fs.readFileSync(path.join(build, 'canvas.json'), 'utf8'));
const SECTIONS = ['app', 'setup', 'public', 'platform'];
fs.mkdirSync(path.join(out, 'screens'), { recursive: true });

const SHIM = `<script>
document.addEventListener('click', function (e) {
  var a = e.target.closest && e.target.closest('[data-goto]');
  if (a) { e.preventDefault(); parent.postMessage({ type: 'goto', n: Number(a.getAttribute('data-goto')) }, '*'); return; }
  var b = e.target.closest && e.target.closest('a,button');
  if (b) e.preventDefault();
});
</script>`;

(async () => {
  const browser = await chromium.launch();
  const raw = [];
  for (const file of canvas.order) {
    const b = canvas.boards[file];
    if (!b || file === 'Screen.dc.html') continue;
    const ctx = await browser.newContext({ viewport: { width: b.expand ? 1600 : Math.max(b.w, 390), height: b.h } });
    const page = await ctx.newPage();
    await page.goto('http://127.0.0.1:8765/' + file);
    await page.waitForFunction(() => window.__dcDone === true, null, { timeout: 30000 });
    const head = await page.evaluate(() => [...document.head.querySelectorAll('style, link[rel="stylesheet"]')].map((n) => n.outerHTML).join('\n'));
    const frames = await page.$$('[data-screen]');
    const items = [];
    if (frames.length) {
      for (const f of frames) {
        const name = await f.getAttribute('data-screen');
        const target = (await f.$('.dc-child > *')) || (await f.$(':scope > :last-child'));
        const bb = await target.boundingBox();
        items.push({ name, group: b.title, html: await target.evaluate((n) => n.outerHTML), w: Math.round(bb.width), h: Math.round(bb.height) });
      }
    } else {
      const root = await page.$('#dc-root > *');
      const bb = await root.boundingBox();
      items.push({ name: b.title, group: null, html: await root.evaluate((n) => n.outerHTML), w: Math.round(bb.width), h: Math.round(bb.height), fluid: !!b.expand });
    }
    for (const it of items) raw.push({ ...it, file, page: b.page, head });
    await ctx.close();
  }
  await browser.close();

  // Same numbering as the PDF: sections in order, canvas order inside each.
  const ordered = SECTIONS.flatMap((s) => raw.filter((r) => r.page === s));
  ordered.forEach((r, i) => { r.n = i + 1; });
  const firstOf = {};
  for (const r of ordered) if (!(r.file in firstOf)) firstOf[r.file] = r.n;

  const manifest = [];
  for (const r of ordered) {
    // Turn links between artboards into in-site jumps; drop every other href.
    let html = r.html.replace(/href="([^"]*)"/g, (m, href) => {
      const f = href.split('/').pop();
      return firstOf[f] ? `href="#" data-goto="${firstOf[f]}"` : 'href="#"';
    });
    const id = String(r.n).padStart(3, '0');
    const doc = `<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>#${r.n} ${r.name.replace(/</g, '&lt;')}</title>${r.head}<style>html,body{margin:0;background:#FFFFFF}</style></head><body>${html}${SHIM}</body></html>`;
    fs.writeFileSync(path.join(out, 'screens', id + '.html'), doc);
    manifest.push({ n: r.n, id, name: r.name, group: r.group, section: r.page, w: r.w, h: r.h, web: r.page === 'platform' });
  }
  fs.writeFileSync(path.join(out, 'screens.json'), JSON.stringify(manifest));
  console.log(manifest.length, 'screens');
})();
