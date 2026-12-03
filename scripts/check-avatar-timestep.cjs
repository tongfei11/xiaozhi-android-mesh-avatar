// Run the bundled animation loop through slow frames and a long device stall.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const source = fs.readFileSync('apps/xiaozhi_companion/assets/viewer/index.html', 'utf8');
const loop = source.slice(source.indexOf('function animate('), source.indexOf('function startFrames('));
const calls = [];
const context = vm.createContext({
  requestAnimationFrame: () => 1, document: { hidden: false },
  avatar: { advance: (seconds, hz) => calls.push([seconds, hz]) },
  frame: 0, last: 0, speaking: false,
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
