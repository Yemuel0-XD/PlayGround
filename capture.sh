#!/usr/bin/env bash
set -euo pipefail

CAPTURE_URL="${CAPTURE_URL:?Set CAPTURE_URL to the exact preview URL}"
CAPTURE_DIR="${CAPTURE_DIR:?Set CAPTURE_DIR to the evidence directory}"
RUNTIME="${HOME}/.local/share/omgithub-playwright"
SCRIPT="$CAPTURE_DIR/.capture-check-$$.cjs"

/usr/bin/time -p mkdir -p "$CAPTURE_DIR"
/usr/bin/time -p test -f "$RUNTIME/node_modules/playwright/package.json" || { echo "Playwright is not installed; run the worker browser setup." >&2; exit 75; }
/usr/bin/time -p test -f "$RUNTIME/linux.json" || { echo "Playwright browser configuration is missing." >&2; exit 75; }

cleanup() { /usr/bin/time -p rm -f "$SCRIPT"; }
trap cleanup EXIT

/usr/bin/time -p cat > "$SCRIPT" <<'NODE'
const fs = require('node:fs');
const path = require('node:path');
const { createRequire } = require('node:module');
const runtime = path.join(process.env.HOME, '.local/share/omgithub-playwright');
const loadFromRuntime = createRequire(path.join(runtime, 'package.json'));
const { chromium } = loadFromRuntime('playwright');
const config = JSON.parse(fs.readFileSync(path.join(runtime, 'linux.json'), 'utf8'));
const url = process.env.CAPTURE_URL;
const output = process.env.CAPTURE_DIR;
const temporary = error => Object.assign(error, { exitCode: 75 });

(async () => {
  let browser;
  try {
    try {
      if (process.platform === 'linux') process.env.DISPLAY ||= ':' + fs.readFileSync(path.join(runtime, 'display'), 'utf8').trim();
      browser = await chromium.launch({ ...config.browser.launchOptions, timeout: 30000 });
    } catch (error) { throw temporary(error); }

    for (const [label, viewport] of [
      ['desktop', { width: 1280, height: 800 }],
      ['mobile', { width: 390, height: 844 }]
    ]) {
      const page = await browser.newPage({ viewport, isMobile: label === 'mobile', hasTouch: label === 'mobile' });
      const defects = [];
      page.on('pageerror', error => defects.push(`Browser runtime error: ${error.message}`));
      let response;
      try {
        response = await page.goto(url, { waitUntil: 'load', timeout: 45000 });
      } catch (error) {
        await page.close().catch(() => {});
        throw temporary(error);
      }
      if (!response || !response.ok()) {
        const status = response?.status();
        await page.close().catch(() => {});
        if (!status || [408, 429, 500, 502, 503, 504].includes(status)) throw temporary(new Error(`Temporary preview response: ${status || 'no response'}`));
        throw new Error(`Preview returned HTTP ${status}.`);
      }

      await page.waitForTimeout(11000);
      const rendered = await page.evaluate(() => {
        const canvas = document.querySelector('#game');
        if (!canvas || canvas.width < 2 || canvas.height < 2) return { ok: false, reason: 'Missing or empty game canvas.' };
        const c = canvas.getContext('2d');
        if (!c) return { ok: false, reason: 'Game canvas has no 2D context.' };
        const points = [[5,5],[canvas.width >> 1,canvas.height >> 1],[canvas.width - 6,canvas.height - 6]];
        const colors = points.map(([x,y]) => [...c.getImageData(x,y,1,1).data].join(','));
        return { ok: colors.some(color => color !== '0,0,0,0'), title: document.title };
      });
      if (!rendered.ok) defects.push(rendered.reason);
      if (!rendered.title?.includes('METAL SONIC')) defects.push('Expected game page title was not rendered.');
      if (defects.length) {
        await page.close().catch(() => {});
        throw new Error(defects.join('\n'));
      }

      await page.screenshot({ path: path.join(output, `final-${label}.png`), fullPage: false, timeout: 30000 }).catch(error => {
        if (error.name === 'TimeoutError' || !browser.isConnected()) throw temporary(error);
        throw error;
      });
      await page.close();
      console.log(`Captured rendered ${label} view at ${viewport.width}x${viewport.height}.`);
    }
  } catch (error) {
    console.error(error);
    process.exitCode = error.exitCode || 1;
  } finally {
    if (browser) {
      try { await browser.close(); }
      catch (error) { console.error(error); process.exitCode ||= 75; }
    }
  }
})();
NODE

export CAPTURE_URL CAPTURE_DIR
/usr/bin/time -p node "$SCRIPT"
