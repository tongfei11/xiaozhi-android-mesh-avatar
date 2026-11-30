// Checks the exact offline viewer bundled in the Android app, with local assets.
const fs = require('node:fs/promises');
const http = require('node:http');
const path = require('node:path');
const assert = require('node:assert/strict');
const { chromium } = require('playwright');

async function main() {
  const root = path.resolve(__dirname, '../apps/xiaozhi_companion');
  const avatarPath = process.argv[2] || path.join(root, 'assets/seed/default.mavatar');
  const avatar = await fs.readFile(avatarPath);
  const serverSource = await fs.readFile(path.join(root, 'lib/services/avatar_server.dart'), 'utf8');
  const csp = serverSource.match(/"(default-src [^"]+)"/)[1];
  const server = http.createServer(async (req, res) => {
    try {
      if (req.url === '/avatar/test.mavatar') { res.end(avatar); return; }
      const file = req.url === '/' ? 'index.html' : req.url === '/mesh-avatar.js' ? 'mesh-avatar.js' : null;
      if (!file) { res.writeHead(404); res.end(); return; }
      res.setHeader('Content-Security-Policy', csp);
      res.setHeader('Content-Type', file.endsWith('.js') ? 'application/javascript' : 'text/html');
      res.end(await fs.readFile(path.join(root, 'assets/viewer', file)));
    } catch (_) { res.writeHead(500); res.end(); }
  });
  await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
  const browser = await chromium.launch({ executablePath: process.env.CHROME_PATH || '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome', headless: true });
  try {
    const page = await browser.newPage({ viewport: { width: 480, height: 480 } });
    const errors = [], messages = [], outbound = [];
    page.on('pageerror', e => errors.push(e.message));
    const origin = `http://127.0.0.1:${server.address().port}`;
    await page.route('**/*', route => {
      const url = route.request().url();
      if (url.startsWith(origin) || url.startsWith('blob:') || url.startsWith('data:')) return route.continue();
      outbound.push(url); return route.abort();
    });
    await page.exposeFunction('avatarMessage', text => messages.push(JSON.parse(text)));
    await page.addInitScript(() => {
      window.AvatarHost = { postMessage: text => window.avatarMessage(text) };
      window.avatarFrames = 0;
      const request = window.requestAnimationFrame.bind(window);
      window.requestAnimationFrame = callback => request(time => { window.avatarFrames++; callback(time); });
    });
    await page.goto(origin);
    await page.waitForFunction(() => Boolean(window.companion));
    await page.evaluate(() => window.companion.load('test'));
    assert(messages.some(m => m.type === 'loaded'), JSON.stringify(messages));
    for (const size of [[480,480],[390,844],[1024,768]]) {
      await page.setViewportSize({width:size[0],height:size[1]});
      await page.evaluate(() => window.companion.voice(.6,true,'happy'));
      await page.waitForTimeout(120);
      const canvas = await page.locator('canvas').boundingBox();
      assert.equal(canvas.width,size[0]); assert.equal(canvas.height,size[1]);
    }
    await page.evaluate(() => { window.companion.voice(0,false,'neutral'); window.companion.pause(); });
    const pausedFrames = await page.evaluate(() => window.avatarFrames);
    await page.evaluate(() => document.dispatchEvent(new Event('visibilitychange')));
    await page.waitForTimeout(180);
    assert.equal(await page.evaluate(() => window.avatarFrames), pausedFrames, 'covered page stays paused');
    await page.evaluate(() => window.companion.resume());
    await page.waitForFunction(count => window.avatarFrames > count, pausedFrames);
    await page.evaluate(() => window.companion.destroy());
    const stoppedFrames = await page.evaluate(() => window.avatarFrames);
    await page.waitForTimeout(120);
    assert.equal(await page.evaluate(() => window.avatarFrames), stoppedFrames, 'destroyed avatar stops its clock');
    assert.deepEqual(errors, []); assert.deepEqual(outbound, []);
    assert(!messages.some(m => m.type === 'error'), JSON.stringify(messages));
    console.log('Offline Android viewer: local .mavatar, 1:1 / phone / tablet, mouth drive, idle pause/resume and teardown passed. No external requests.');
  } finally { await browser.close(); await new Promise(resolve => server.close(resolve)); }
}
main().catch(e => { console.error(e); process.exitCode=1; });
