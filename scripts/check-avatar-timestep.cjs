// Run the bundled animation loop through slow frames and a long device stall.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const source = fs.readFileSync('apps/xiaozhi_companion/assets/viewer/index.html', 'utf8');
const loop = source.slice(source.indexOf('function animate('), source.indexOf('function startFrames('));
const calls = [];
const context = vm.createContext({
  requestAnimationFrame: () => 1, document: { hidden: false },
  avatar: { getFrameStats:()=>({}), advanceFrame: seconds => calls.push([seconds, 60]) },
  quality:"low",cores:4,memory:2,frame: 0, last: 0, speaking: false, sampleStart:0, samples:[], modeSamples:[], deadline:0, callbacks:0,lastWork:0, performance:{now:()=>0}, notify:()=>{},
});
vm.runInContext(loop, context);
for (const time of [100, 150, 250, 400, 5400, 5450]) context.animate(time);
assert(calls.length >= 5);
for (const [seconds, hz] of calls) {
  assert.equal(hz, 60, 'physics frequency must stay independent of display FPS');
  assert(seconds > 0 && seconds <= .05, 'limit stall catch-up');
}
context.speaking = true;
context.animate(5470);
assert.equal(calls.at(-1)[1], 60);
console.log('Avatar timestep: idle, speaking, slow frames and 5s stall passed');
calls.length=0;context.last=0;context.sampleStart=0;context.samples=[];context.deadline=0;context.speaking=false;
for(let frame=0;frame<60;frame++) context.animate(100+frame*1000/60);
assert.equal(calls.length,24,'idle targets 24 frames per second');

calls.length=0;context.last=0;context.deadline=0;context.sampleStart=0;context.samples=[];
for(let frame=0;frame<60;frame++) context.animate(100+frame*1000/30+(frame%2?-.9:0));
assert(calls.length>=46,'jittery display callbacks sustain the idle target');
const profileSource=source.slice(source.indexOf('const cores='),source.indexOf('let avatar,'));
for(const [cores,memory,expected] of [[4,2,'low'],[8,4,'balanced'],[8,8,'high']]) {
 const selected=vm.runInNewContext(profileSource+'quality',{navigator:{hardwareConcurrency:cores,deviceMemory:memory}});
 assert.equal(selected,expected);
}
calls.length=0;context.last=0;context.deadline=0;context.sampleStart=0;context.samples=[];context.modeSamples=[];context.lastWork=12;
let fakeClock=0;context.performance.now=()=>fakeClock+=12;
for(let frame=0;frame<60;frame++)context.animate(100+frame*1000/30);
assert(calls.length>=47&&calls.length<=50,'render lead sustains 24fps under a 12ms workload on 30Hz callbacks');
