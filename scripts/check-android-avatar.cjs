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
    const work = await page.evaluate(async () => {
      window.companion.pause();
      const {loadMeshAvatar} = await import('/mesh-avatar.js');
      const canvas = document.createElement('canvas');
      canvas.style.cssText = 'width:480px;height:480px';
      document.body.append(canvas);
      const model = await loadMeshAvatar(canvas, '/avatar/test.mavatar', {manual:true,performanceMode:true,preferOpenEyes:true});
      const gl = canvas.getContext('webgl2');
      if(gl.getContextAttributes().antialias) throw new Error('Lightweight renderer enabled MSAA');
      let draws = 0;
      const clear = gl.clear.bind(gl);
      gl.clear = (...args) => { draws++; return clear(...args); };
      const measure = fn => {
        draws = 0;
        const start = performance.now();
        for (let i=0;i<30;i++) fn();
        return {draws, ms: performance.now()-start};
      };
      const legacy = measure(() => model.advance(.05,60));
      const single = model.advanceFrame ? measure(() => model.advanceFrame(.05)) : null;
      model.setSpeaking(true);
      const mouths = [];
      for(let i=0;i<120;i++) {
        model.setVoiceLevel(i%2 ? .8 : .1);
        (model.advanceFrame ? dt => model.advanceFrame(dt) : dt => model.advance(dt,60))(.05);
        mouths.push(model.getParameters().mouthOpen);
        if(!Object.values(model.getParameters()).every(Number.isFinite))
          throw new Error('Non-finite animation parameter after slow frames');
      }
      model.setAutoIdle(false);model.setAutoMotion(false);
      model.setEmotion('relaxed',{playMotion:false});
      let halfFrames=0;
      for(let i=0;i<240;i++){
        model.advanceFrame(1/60);
        const eye=model.getParameters().eyeROpen;
        if(eye>.3 && eye<.75)halfFrames++;
      }
      if(halfFrames>36) throw new Error('Eyes linger half-open instead of blinking');
      const pixels = new Uint8Array(canvas.width*canvas.height*4);
      gl.readPixels(0,0,canvas.width,canvas.height,gl.RGBA,gl.UNSIGNED_BYTE,pixels);
      if(!pixels.some((value,index) => index%4===3 && value>0))
        throw new Error('Avatar became blank after slow frames');
      if(Math.max(...mouths)-Math.min(...mouths)<.01)
        throw new Error('Speaking mouth does not animate');
      model.destroy();canvas.remove();window.companion.resume();
      return {legacy,single};
    });
    console.log('50ms animation workload, 30 frames:',JSON.stringify(work));
    if(work.single) assert.equal(work.single.draws,30,'one draw per display frame');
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
