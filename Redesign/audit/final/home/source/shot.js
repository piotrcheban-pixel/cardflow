const { chromium } = require('playwright');
(async () => {
  const [url, out, w, h, dsf] = process.argv.slice(2);
  const browser = await chromium.launch({
    executablePath: 'C:/Program Files/Google/Chrome/Application/chrome.exe',
    headless: true,
    args: ['--hide-scrollbars']
  });
  const context = await browser.newContext({ viewport: { width: Number(w), height: Number(h) }, deviceScaleFactor: Number(dsf) });
  const page = await context.newPage();
  await page.goto(url, { waitUntil: 'load' });
  await page.evaluate(() => document.fonts.ready);
  await page.waitForTimeout(150);
  const info = await page.evaluate(() => ({
    iw: innerWidth, ih: innerHeight, sw: document.body.scrollWidth,
    app: Math.round(document.querySelector('#app').getBoundingClientRect().width),
    stats: document.querySelector('.stats-a') ? Math.round(document.querySelector('.stats-a').getBoundingClientRect().width) : -1,
    card: document.querySelector('.deck') ? Math.round(document.querySelector('.deck').getBoundingClientRect().width) : -1,
    side: document.querySelector('.deck-a .side') ? Math.round(document.querySelector('.deck-a .side').getBoundingClientRect().width) : -1,
    main: document.querySelector('.deck-a .main') ? Math.round(document.querySelector('.deck-a .main').getBoundingClientRect().width) : -1
  }));
  await page.screenshot({ path: out });
  console.log(JSON.stringify(info));
  await browser.close();
})();
