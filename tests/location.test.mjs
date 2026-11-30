import test from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import {readFile} from 'node:fs/promises';
import {validateManifest,validateApplicationRequest,applicationMethodCapabilities} from '../lib/contract.mjs';
const manifest=JSON.parse(await readFile(new URL('../examples/weather-scene/manifest.json',import.meta.url),'utf8'));
test('location is an optional declared API18 application capability',()=>{
  validateManifest(manifest);
  assert.equal(applicationMethodCapabilities['location.current'],'location');
  assert.throws(()=>validateManifest({...manifest,apiVersion:17}));
});
test('location bridge rejects undeclared capability and unsupported request fields',()=>{
  const request={id:'where',method:'location.current',params:{}};
  validateApplicationRequest(request,manifest);
  assert.throws(()=>validateApplicationRequest(request,{...manifest,application:{...manifest.application,capabilities:['state']}}));
  assert.throws(()=>validateApplicationRequest({...request,params:{always:true}},manifest));
});
test('actual browser client sends a single location bridge request without browser geolocation',async()=>{
  const messages=[];
  const window={__cliperxHost:{sessionID:'fake-session',epoch:'fake-epoch'},webkit:{messageHandlers:{cliperx:{postMessage:m=>messages.push(m)}}}};
  const context=vm.createContext({window,TextEncoder,Uint32Array,Math,Object,Map,Set,Promise,Error,Number,JSON});
  window.setTimeout=()=>1;window.clearTimeout=()=>{};
  vm.runInContext(await readFile(new URL('../lib/application.js',import.meta.url),'utf8'),context);
  const result=window.cliperx.location.current();
  assert.equal(messages.length,1);assert.equal(messages[0].method,'location.current');
  assert.deepEqual(messages[0].params,{});
  window.__cliperxReceive({id:messages[0].id,result:{latitude:30.27,longitude:120.16,coarse:true}});
  assert.equal((await result).coarse,true);
});
