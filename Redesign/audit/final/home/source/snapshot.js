const { chromium } = require('playwright');
const fs = require('fs');
(async () => {
  const [url, out, w, h, dsf] = process.argv.slice(2);
  const browser = await chromium.launch({ executablePath: 'C:/Program Files/Google/Chrome/Application/chrome.exe', headless: true, args: ['--hide-scrollbars'] });
  const context = await browser.newContext({ viewport: { width: Number(w), height: Number(h) }, deviceScaleFactor: Number(dsf) });
  const page = await context.newPage();
  await page.goto(url, { waitUntil: 'load' });
  await page.evaluate(() => document.fonts.ready);
  await page.waitForTimeout(120);
  let html = await page.evaluate(() => document.documentElement.outerHTML);
  html = html.replace(/<script[\s\S]*?<\/script>/g, '');
  fs.writeFileSync(out, html, 'utf8');
  await browser.close();
})();
