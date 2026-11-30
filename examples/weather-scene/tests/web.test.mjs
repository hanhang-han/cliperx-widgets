// Mock DOM/bridge only. This does not create a browser, WKWebView or real OS permission request.
import test from 'node:test';
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import vm from 'node:vm';
import {NOW,CITY_A,forecast,reply,copy,deferred,tick,timers} from './fixtures.mjs';
const html=await readFile(new URL('../web/index.html',import.meta.url),'utf8');
const app=await readFile(new URL('../web/app.js',import.meta.url),'utf8');
const domain=await readFile(new URL('../web/weather-core.js',import.meta.url),'utf8');
const css=await readFile(new URL('../web/styles.css',import.meta.url),'utf8');
class Element {
  constructor(tag,doc) {this.tagName=tag.toUpperCase();this.doc=doc;this.children=[];this.listeners=new Map();this.hidden=false;this.disabled=false;this.value='';this.textContent='';this.dataset={};this.attributes={};const classes=new Set();this.classList={toggle:(name,enabled)=>{if(enabled)classes.add(name);else classes.delete(name);},contains:name=>classes.has(name)};}
  addEventListener(name,fn){if(!this.listeners.has(name))this.listeners.set(name,[]);this.listeners.get(name).push(fn);}
  emit(name,extra={}){const event={target:this,preventDefault(){this.defaultPrevented=true;},...extra};return Promise.all((this.listeners.get(name)||[]).map(fn=>fn(event)));}
  setAttribute(name,value){this.attributes[name]=value;}
  append(...nodes){for(const node of nodes){if(node.tagName==='#FRAGMENT')this.children.push(...node.children);else this.children.push(node);}}
  replaceChildren(...nodes){this.children=[];this.append(...nodes);}
  querySelectorAll(selector){const all=this.children.flatMap(node=>[node,...node.querySelectorAll('*')]);return selector==='*'?all:all.filter(node=>node.tagName==='BUTTON'&&(!selector.includes(':not')||!node.disabled));}
  focus(){this.doc.activeElement=this;}
}
async function harness({cached=true,location,age=0,external=true,externalError=null}={}) {
  const ui={},events=new Map(),hostEvents=new Map(),clock=timers();
  const doc={visibilityState:'visible',activeElement:null,getElementById:id=>ui[id],createElement:tag=>new Element(tag,doc),createDocumentFragment:()=>new Element('#fragment',doc),addEventListener(name,fn){events.set(name,fn);}};
  for(const match of html.matchAll(/<([a-z][a-z0-9-]*)\b[^>]*\bid="([^"]+)"[^>]*>/gi)){ui[match[2]]=new Element(match[1],doc);ui[match[2]].hidden=/\shidden(?:\s|>)/.test(match[0]);const href=match[0].match(/\bhref="([^"]+)"/);if(href)ui[match[2]].href=href[1];}
  const posts=[],calls=[],permissionCalls=[],sourceCalls=[];let state={},job=null;
  const client={
    state:{async get(){return copy(state);},async set(value){state=copy(value);posts.push(copy(value));return value;}},
    network:{async fetch(params){calls.push(params);return reply(new URL(params.url).hostname.startsWith('geocoding-')?{results:[]}:forecast());},async cancel(){}},
    location:{async current(){return location?location():Promise.reject(new Error('定位未获允许，可搜索城市。'));}},
    background:{async status(){return job;},async configure(params){return {...params,response:null};},async remove(){return {removed:true};}},
    notifications:{async status(){permissionCalls.push('status');return {authorization:'notDetermined'};},async authorize(){permissionCalls.push('authorize');return {authorization:'authorized'};}},
    navigation:external?{async openExternal(params){sourceCalls.push(copy(params));if(externalError)throw new Error(externalError);return {opened:true};}}:undefined,
    on(name,fn){hostEvents.set(name,fn);return()=>hostEvents.delete(name);}
  };
  const DateAtNow=class extends Date{constructor(...args){super(...(args.length?args:[NOW]));}static now(){return NOW;}};
  const sandbox={URL,Intl,Date:DateAtNow,document:doc,cliperx:client,...clock,requestAnimationFrame:()=>1,cancelAnimationFrame(){},addEventListener:(name,fn)=>events.set(name,fn),matchMedia:()=>({matches:false,addEventListener(){}}),WeatherScene:class{setWeather(){}setActive(){}setReducedMotion(){}destroy(){}},module:{exports:{}}};sandbox.window=sandbox;
  vm.runInNewContext(domain,sandbox);const core=sandbox.module.exports,city=core.normalizeCity(CITY_A);
  const raw=forecast();raw.current.time=(NOW-age)/1000;
  if(cached)state={weather:core.makeCache(city,core.normalizeForecast(raw,city,NOW-age))};
  vm.runInNewContext(app,sandbox);await tick();await tick();
  return {ui,doc,events,hostEvents,calls,posts,permissionCalls,sourceCalls,core,city,getState:()=>state,setJob:value=>{job=value;},stop:()=>events.get('pagehide')()};
}

test('approved compact content has no outer host controls, preset weather or preview console',()=>{
  assert(!/host-tools|host-menu|preview-options|北京|14:45|6°/.test(html));
  assert.match(css,/font-size:60px;font-weight:600/);assert.match(css,/right:116px/);assert.match(css,/left:24px;top:100px/);
  assert(!/localStorage|preventDefault\(\).*Escape/.test(app));
});

test('first open has no synthetic city or automatic location/notification request',async()=>{
  const h=await harness({cached:false});
  try{assert.equal(h.ui['empty-view'].hidden,false);assert.equal(h.ui['current-view'].hidden,true);assert.equal(h.calls.length,0);assert.deepEqual(h.permissionCalls,[]);}
  finally{h.stop();}
});

test('draft survives settings, notification navigation and a disposed/reopened Web page',async()=>{
  const h=await harness();
  try{
    await h.ui['change-city'].emit('click');h.ui.query.value='同名城市草稿';void h.ui.query.emit('input');await tick();
    await h.ui['settings-open'].emit('click');assert.equal(h.ui['settings-view'].hidden,false);
    await h.ui['settings-back'].emit('click');assert.equal(h.ui.query.value,'同名城市草稿');
    h.hostEvents.get('notifications.opened')({path:'/'});assert.equal(h.ui['home-view'].hidden,false);assert.equal(h.ui.query.value,'同名城市草稿');
    assert.equal(h.getState().weatherSearchDraft,'同名城市草稿');assert.equal(h.getState().weather.city.key,h.city.key);
    h.events.get('pagehide')();h.events.get('pageshow')();await tick();await tick();
    assert.equal(h.ui.query.value,'同名城市草稿');assert.equal(h.ui['home-view'].hidden,false);assert.equal(h.ui['temperature'].textContent,'0°');
    assert.equal(h.calls.length,0);
  }finally{h.stop();}
});

test('locating replaces search with a cancellable pending state and late location cannot navigate or fetch',async()=>{
  const gate=deferred(),h=await harness({location:()=>gate.promise});
  try{
    await h.ui['change-city'].emit('click');h.ui.query.value='保留查询';void h.ui.query.emit('input');await tick();
    const located=h.ui['use-location'].emit('click');await tick();assert.equal(h.ui['search-form'].hidden,true);assert.equal(h.ui['location-info'].hidden,false);
    await h.ui['cancel-location'].emit('click');assert.equal(h.ui['search-form'].hidden,false);assert.equal(h.ui.query.value,'保留查询');
    gate.resolve({latitude:0,longitude:0,accuracyMeters:1000,timestamp:NOW,coarse:true});await located;
    assert.equal(h.ui['city-view'].hidden,false);assert.equal(h.calls.length,0);assert.equal(h.getState().weather.city.key,h.city.key);
  }finally{h.stop();}
});

test('selecting system channel only reads status; authorization requires the explicit permission button',async()=>{
  const h=await harness();
  try{
    await h.ui['change-city'].emit('click');await h.ui['settings-open'].emit('click');
    h.ui['rain-channel'].value='system';await h.ui['rain-channel'].emit('change');await tick();
    assert.deepEqual(h.permissionCalls,['status']);assert.equal(h.ui['permission-line'].hidden,false);
    await h.ui['request-permission'].emit('click');assert.deepEqual(h.permissionCalls,['status','authorize']);assert.equal(h.ui['request-permission'].hidden,true);
    assert.equal(h.getState().weatherPreferences.rainChannel,'system');
  }finally{h.stop();}
});

test('background update uses cached status without foreground fetches or authorization',async()=>{
  const h=await harness({age:20*60000});
  try{
    const raw=forecast();raw.current.temperature_2m=9;
    h.setJob({id:'weather',key:h.city.key,fetchedAt:NOW,response:reply(raw),lastError:null});
    h.hostEvents.get('background.updated')({id:'weather',key:h.city.key});await tick();
    assert.equal(h.ui.temperature.textContent,'9°');assert.equal(h.calls.length,0);assert.deepEqual(h.permissionCalls,[]);
    const escape={key:'Escape',preventDefault(){throw new Error('Escape must remain host owned');}};h.events.get('keydown')(escape);
  }finally{h.stop();}
});

test('both source links prevent embedded navigation and send the fixed HTTPS URL to the host bridge',async()=>{
  const h=await harness();
  try{
    let prevented=0;
    await h.ui['source-weather'].emit('click',{preventDefault(){prevented++;}});
    await h.ui['change-city'].emit('click');await h.ui['settings-open'].emit('click');
    await h.ui['source-settings'].emit('click',{preventDefault(){prevented++;}});
    assert.equal(prevented,2);assert.deepEqual(h.sourceCalls,[{url:'https://open-meteo.com/'},{url:'https://open-meteo.com/'}]);
    assert.equal(h.calls.length,0);assert.equal(h.posts.length,0);assert.deepEqual(h.permissionCalls,[]);
  }finally{h.stop();}
});

test('missing or failed external-opening bridge reports in the current page and preserves weather and settings',async()=>{
  for(const options of [{external:false},{externalError:'synthetic open failure'}]){
    const h=await harness(options);
    try{
      let prevented=false;const before=copy(h.getState());
      await h.ui['source-weather'].emit('click',{preventDefault(){prevented=true;}});
      assert.equal(prevented,true);assert.match(h.ui.notice.textContent,/无法打开来源/);assert.equal(h.ui['connection-retry'].hidden,true);assert.equal(h.ui.temperature.textContent,'0°');
      await h.ui['change-city'].emit('click');await h.ui['settings-open'].emit('click');await h.ui['source-settings'].emit('click');
      assert.equal(h.ui['settings-feedback'].hidden,false);assert.match(h.ui['settings-feedback'].textContent,/无法打开来源/);
      assert.deepEqual(copy(h.getState()),before);assert.equal(h.calls.length,0);assert.deepEqual(h.permissionCalls,[]);
    }finally{h.stop();}
  }
});
