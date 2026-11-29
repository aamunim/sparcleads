// node capture.js <buildDir> <outDir> [only...]
const { chromium } = require('playwright');
const fs = require('fs'); const path = require('path');
const [build, out, ...only] = process.argv.slice(2);
const canvas = JSON.parse(fs.readFileSync(path.join(build, 'canvas.json'), 'utf8'));
(async () => {
  const browser = await chromium.launch();
  const manifest = [];
  for (const file of canvas.order) {
    if (only.length && !only.includes(file)) continue;
    const b = canvas.boards[file]; if (!b || file === 'Screen.dc.html') continue;
    const ctx = await browser.newContext({ viewport: { width: b.expand ? 1600 : Math.max(b.w, 390), height: b.h }, deviceScaleFactor: 2 });
    const page = await ctx.newPage();
    const errs = []; page.on('pageerror', e => errs.push(String(e)));
    await page.goto('http://127.0.0.1:8765/' + file);
    await page.waitForFunction(() => window.__dcDone === true, null, { timeout: 30000 });
    const err = await page.evaluate(() => window.__dcError);
    if (err || errs.length) console.log('ERR', file, err || errs.join(' | '));
    await page.waitForTimeout(300);
    const frames = await page.$$('[data-screen]');
    const base = file.replace('.dc.html', '');
    if (frames.length) {
      let i = 0;
      for (const f of frames) {
        const name = await f.getAttribute('data-screen');
        const target = (await f.$('.dc-child > *')) || (await f.$(':scope > :last-child'));
        const p = path.join(out, `${base}_${String(++i).padStart(2, '0')}.jpg`);
        await target.screenshot({ path: p, type: 'jpeg', quality: 82 });
        const bb = await target.boundingBox();
        manifest.push({ file, group: b.title, page: b.page, name, img: path.basename(p), w: bb.width, h: bb.height });
      }
    } else {
      const root = await page.$('#dc-root > *');
      const p = path.join(out, `${base}.jpg`);
      await root.screenshot({ path: p, type: 'jpeg', quality: 82 });
      const bb = await root.boundingBox();
      manifest.push({ file, group: null, page: b.page, name: b.title, img: path.basename(p), w: bb.width, h: bb.height });
    }
    await ctx.close();
  }
  fs.writeFileSync(path.join(out, 'manifest.json'), JSON.stringify(manifest, null, 1));
  await browser.close();
})();
