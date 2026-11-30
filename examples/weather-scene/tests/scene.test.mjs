// Canvas/RAF mocks only. No browser or WKWebView is created.
import test from 'node:test';
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import vm from 'node:vm';
import {WMO_CODES} from './fixtures.mjs';
const source=await readFile(new URL('../web/scene.js',import.meta.url),'utf8');
function harness(){
  const pending=new Map(),calls=[];let next=0;
  const gradient={addColorStop(){}};
  const context=new Proxy({createLinearGradient(){return gradient;},createRadialGradient(){return gradient;}},{get(target,name){if(name in target)return target[name];return (...args)=>calls.push({name,args});}});
  const root={module:{exports:{}},document:{visibilityState:'visible'},requestAnimationFrame:fn=>{const id=++next;pending.set(id,fn);return id;},cancelAnimationFrame:id=>pending.delete(id),devicePixelRatio:3,addEventListener(){},removeEventListener(){}};
  vm.runInNewContext(source,root);const api=root.module.exports;
  const canvas={getContext:()=>context,getBoundingClientRect:()=>({width:420,height:320})};const scene=new api.WeatherScene(canvas);
  return {api,scene,pending,calls,canvas,root,frame(now){const callbacks=[...pending.values()];pending.clear();callbacks.forEach(fn=>fn(now));}};
}

test('all supported codes including 97 map deliberately and invalid daylight stays neutral',()=>{
  const h=harness();
  for(const code of WMO_CODES)assert(!h.api.weatherSceneKey({code,isDay:1}).startsWith('unknown'));
  assert.equal(h.api.weatherSceneKey({code:97,isDay:0}),'storm-night');
  assert.equal(h.api.weatherSceneKey({code:0,isDay:null}),'clear-neutral');
  h.calls.length=0;h.scene.setWeather({code:0,isDay:null});assert.equal(h.calls.filter(call=>call.name==='arc').length,0);
  assert.equal(h.api.weatherSceneKey({code:123,isDay:1}),'unknown-day');h.scene.destroy();
});

test('a visible weather scene stops scheduling frames after 3.6 seconds and never owns a periodic timer',()=>{
  const h=harness();h.scene.setWeather({code:61,isDay:1});h.scene.setActive(true);
  assert.equal(h.pending.size,1);
  for(let now=0;now<=4000;now+=40)h.frame(now);
  assert.equal(h.pending.size,0);assert.equal(h.scene.elapsed,3600);assert.equal(h.scene.shouldAnimate(),false);
  h.scene.setActive(false);h.scene.setActive(true);assert.equal(h.pending.size,1);
  h.scene.destroy();assert.equal(h.pending.size,0);
});

test('hidden and reduced-motion scenes cancel RAF immediately, with bounded particles and pixel size',()=>{
  const h=harness();h.scene.setWeather({code:97,isDay:0});h.scene.setActive(true);assert.equal(h.pending.size,1);
  h.scene.setActive(false);assert.equal(h.pending.size,0);
  h.scene.setActive(true);h.scene.setReducedMotion(true);assert.equal(h.pending.size,0);assert.equal(h.scene.shouldAnimate(),false);
  assert(h.canvas.width*h.canvas.height<=1500000);assert(h.canvas.width<=840);
  for(const code of WMO_CODES)assert(h.api.particleLimitFor(h.api.weatherSceneKey({code,isDay:1}))<=h.api.PARTICLE_CAP);
  h.scene.setReducedMotion(false);assert.equal(h.pending.size,1);h.root.document.visibilityState='hidden';h.frame(0);assert.equal(h.pending.size,0);h.scene.destroy();
});
