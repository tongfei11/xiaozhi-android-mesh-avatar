const {chromium}=require('playwright');
const assert=require('node:assert/strict');
const root=require('node:path').resolve(__dirname,'../prototypes/xiaozhi-avatar');
(async()=>{
 const browser=await chromium.launch({...(process.env.CHROME_PATH?{executablePath:process.env.CHROME_PATH}:require('node:fs').existsSync('/Applications/Google Chrome.app/Contents/MacOS/Google Chrome')?{executablePath:'/Applications/Google Chrome.app/Contents/MacOS/Google Chrome'}:{}),headless:true});
 const context=await browser.newContext({viewport:{width:728,height:1100},reducedMotion:'reduce'});
 const page=await context.newPage();const errors=[];page.on('pageerror',e=>errors.push(e.message));
 const url='file://'+root+'/prototype/interactive.html';await page.goto(url);
 const state=()=>page.evaluate(()=>XiaozhiPrototype.getState());
 assert.equal((await state()).controls,false);await page.locator('#world').click();assert.equal((await state()).controls,true);
 await page.locator('#keyboard-button').click();await page.locator('#message-input').fill('你好，小智');await page.locator('#compose-form').press('Enter');assert.equal((await state()).messages[0].text,'你好，小智');
 assert.equal(await page.locator('#screen-layer').evaluate(e=>getComputedStyle(e).inset),'0px');

 await page.getByRole('button',{name:'完成',exact:true}).click();await page.locator('#world').click();await page.locator('#settings-button').click();
 await page.getByRole('button',{name:'编辑当前配置'}).click();await page.locator('[name=name]').fill('小智 01 · 测试');await page.locator('[data-pick-avatar]').click();await page.locator('[data-avatar=lilac]').click();
 assert.equal(await page.locator('[name=name]').inputValue(),'小智 01 · 测试');await page.getByRole('button',{name:'保存配置',exact:true}).click();assert.equal((await state()).agents[0].avatar,'lilac');
 await page.reload();assert.equal((await state()).agents[0].avatar,'lilac');assert.equal((await state()).agents[0].name,'小智 01 · 测试');
 await page.locator('#world').click();await page.locator('#settings-button').click();await page.locator('[data-agent=a2]').click();assert.equal((await state()).activeAgent,'a2');
 await page.locator('#world').click();await page.locator('#settings-button').click();await page.locator('[data-library]').click();await page.screenshot({path:root+'/screenshots/library.png',fullPage:true});
 await page.locator('#file-input').setInputFiles({name:'我的形象.mavatar',mimeType:'application/octet-stream',buffer:Buffer.from('prototype-only')});assert.equal((await state()).avatars.length,4);
 await page.keyboard.press('Escape');await page.locator('[data-ratio=square]').click();
 const box=await page.locator('#device').boundingBox();assert.ok(Math.abs(box.width-box.height)<2);

 for(const width of [360,390,728]){await page.setViewportSize({width,height:1100});for(const ratio of ['phone','square','tablet']){await page.locator('[data-ratio='+ratio+']').click();const overflow=await page.evaluate(()=>document.documentElement.scrollWidth>innerWidth);assert.equal(overflow,false,'horizontal overflow '+width+'/'+ratio);}}
 await page.setViewportSize({width:728,height:1100});await page.locator('[data-ratio=phone]').click();
 await page.locator('#first-use').click();await page.locator('[data-service=custom]').click();await page.locator('[name=name]').fill('新小智');await page.locator('[name=url]').fill('wss://example.invalid/xiaozhi/v1/');await page.locator('[name=mac]').fill('02:00:00:00:00:03');await page.locator('[data-pick-avatar]').click();await page.locator('[data-avatar=amber]').click();assert.equal(await page.getByRole('button',{name:'保存，开始见面'}).count(),1);await page.getByRole('button',{name:'保存，开始见面'}).click();assert.equal((await state()).agents.length,3);assert.deepEqual((await state()).layers,[]);
 // Official mode displays a code for the website, never asks the user to enter one here.
 await page.locator('#first-use').click();assert.equal(await page.locator('[name=url]').count(),0);assert.equal(await page.locator('[name=mac]').count(),0);await page.locator('[name=name]').fill('官方小智');await page.locator('[data-get-code]').click();assert.equal((await state()).draft.bindingState,'waiting');await page.locator('[data-check-binding]').click();assert.equal((await state()).draft.bindingState,'waiting');assert.equal(await page.getByRole('button',{name:'保存，开始见面'}).isDisabled(),true);
 await page.locator('#demo-binding-expired').click();assert.equal((await state()).draft.bindingState,'expired');await page.locator('[data-get-code]').click();await page.locator('#demo-binding-success').click();await page.getByRole('button',{name:'保存，开始见面'}).click();assert.equal((await state()).agents.at(-1).serverType,'official');assert.equal((await state()).agents.at(-1).bindingState,'bound');await page.reload();assert.equal((await state()).agents.at(-1).serverType,'official');
 // Formal multi-file delivery has the same working state runtime and scene restoration.
 await page.goto('file://'+root+'/prototype.html?scene=library&product-only=1&collapsed=1');assert.deepEqual((await state()).layers,['library']);assert.equal(await page.locator('#library-panel').count(),1);
 assert.deepEqual(errors,[]);console.log('PASS: immersive controls, full overlay typing, reply, draft retention, binding persistence, agent switch, import card, 9 responsive layouts, first-use flow, official binding states and persistence, formal scene restoration; no page errors');
 await browser.close();
})().catch(e=>{console.error(e);process.exit(1)});
