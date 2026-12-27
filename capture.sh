#!/usr/bin/env bash
set -euo pipefail
run() { /usr/bin/time -p "$@"; }
: "${CAPTURE_URL:?Set CAPTURE_URL to the exact preview URL}"
: "${CAPTURE_DIR:?Set CAPTURE_DIR outside the source tree}"
run mkdir -p "$CAPTURE_DIR"
run node - "$CAPTURE_URL" "$CAPTURE_DIR" <<'NODE'
const { createRequire } = require('node:module');
const { readFileSync } = require('node:fs');
const { join } = require('node:path');
const runtime = join(process.env.HOME, '.local/share/omgithub-playwright');
const req = createRequire(join(runtime, 'package.json'));
const { chromium } = req('playwright');
const config = JSON.parse(readFileSync(join(runtime, process.platform === 'darwin' ? 'metal.json' : 'linux.json'), 'utf8'));
if (process.platform === 'linux') process.env.DISPLAY ||= ':' + readFileSync(join(runtime, 'display'), 'utf8').trim();
const url = process.argv[2];
const output = process.argv[3];
const transient = error => Object.assign(error instanceof Error ? error : new Error(String(error)), { exitCode: 75 });
let browser;
(async () => {
  try {
    try { browser = await chromium.launch({ ...config.browser.launchOptions, timeout: 30000 }); }
    catch (error) { throw transient(`Browser launch/infrastructure failure: ${error.message}`); }
    for (const [name, viewport, mobile] of [
      ['desktop', { width: 1440, height: 900 }, false],
      ['mobile', { width: 390, height: 844 }, true]
    ]) {
      let context, page;
      try {
        context = await browser.newContext({ viewport, isMobile: mobile, hasTouch: mobile });
        page = await context.newPage();
        page.setDefaultTimeout(30000);
        const defects = [];
        page.on('pageerror', error => defects.push(`JavaScript error: ${error.message}`));
        page.on('response', response => {
          if (response.status() >= 400 && new URL(response.url()).origin === new URL(url).origin)
            defects.push(`HTTP ${response.status()} for ${response.url()}`);
        });
        let response;
        try { response = await page.goto(url, { waitUntil: 'load', timeout: 45000 }); }
        catch (error) { throw transient(`Navigation/browser infrastructure failure: ${error.message}`); }
        if (!response || !response.ok()) {
          const status = response?.status();
          throw Object.assign(new Error(`Preview returned HTTP ${status ?? 'no response'}`), {
            exitCode: !status || [408, 429, 500, 502, 503, 504].includes(status) ? 75 : 1
          });
        }
        await page.locator('body').waitFor({ state: 'visible' });
        await page.locator('canvas').waitFor({ state: 'visible' });
        await page.waitForFunction(() => document.fonts.status === 'loaded', { timeout: 15000 });
        const start = page.locator('#play');
        if (await start.count()) await start.click();
        await page.waitForTimeout(1200);
        const rendered = await page.locator('canvas').evaluate(canvas => {
          if (!canvas.width || !canvas.height) return false;
          const ctx = canvas.getContext('2d');
          if (!ctx) return false;
          const colors = new Set();
          for (let iy = 1; iy <= 8; iy++) for (let ix = 1; ix <= 8; ix++) {
            const px = Math.floor(canvas.width * ix / 9), py = Math.floor(canvas.height * iy / 9);
            colors.add(Array.from(ctx.getImageData(px, py, 1, 1).data).join(','));
          }
          return colors.size >= 3;
        });
        if (!rendered) throw new Error(`${name} view did not render varied game-canvas content`);
        if (defects.length) throw new Error(`${name} view has runtime/network defects: ${defects.join('; ')}`);
        try { await page.screenshot({ path: join(output, `final-${name}.png`), timeout: 30000 }); }
        catch (error) { throw transient(`Screenshot/browser infrastructure failure: ${error.message}`); }
        console.log(`Captured rendered ${name} view at ${url}`);
      } finally {
        await context?.close().catch(error => console.error(`Context close: ${error.message}`));
      }
    }
  } catch (error) {
    console.error(error);
    process.exitCode = error.exitCode || 1;
  } finally {
    await browser?.close().catch(error => { console.error(`Browser close: ${error.message}`); process.exitCode ||= 75; });
  }
})();
NODE
