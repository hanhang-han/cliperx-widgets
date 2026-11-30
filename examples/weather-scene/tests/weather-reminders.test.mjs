import test from 'node:test';
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import vm from 'node:vm';
import {NOW,CITY_A,CITY_B,forecast,reply,copy} from './fixtures.mjs';
const sandbox = {module:{exports:{}},URL,Intl,Date};
vm.runInNewContext(await readFile(new URL('../web/weather-core.js',import.meta.url),'utf8'),sandbox);
const core = sandbox.module.exports, city = core.normalizeCity(CITY_A), other = core.normalizeCity(CITY_B);
const preferences = {summaryEnabled:false,rainChannel:'island'};
const plain = value => JSON.parse(JSON.stringify(value));
function rainy(now=NOW,zone='Asia/Shanghai') {
  const raw = forecast(); raw.current.time = now/1000; raw.timezone = zone;
  raw.hourly_units = {time:'unixtime',precipitation_probability:'%',rain:'mm',showers:'mm'};
  raw.hourly = {time:[now/1000,now/1000+3600,now/1000+7200],precipitation_probability:[0,70,70],rain:[0,.1,1],showers:[0,0,0]};
  return raw;
}
const weather = (now=NOW,zone) => core.normalizeForecast(rainy(now,zone),city,now);

test('preferences default off and unknown or truthy values never silently enable a channel',()=>{
  assert.deepEqual(plain(core.normalizePreferences()),{version:1,summaryEnabled:false,rainChannel:'off'});
  assert.deepEqual(plain(core.normalizePreferences({summaryEnabled:'true',rainChannel:'both'})),{version:1,summaryEnabled:false,rainChannel:'off'});
});

test('hourly rain requires matching source units, ordered Unix timestamps and complete numeric slots',()=>{
  const normalized = weather(); assert.equal(normalized.rainForecast.slots.length,3);
  assert.equal(normalized.rainForecast.slots[1].at,NOW+3600000);
  for(const alter of [raw=>raw.hourly_units.rain='inch',raw=>raw.hourly.rain[1]=null,raw=>raw.hourly.time[1]=raw.hourly.time[0],raw=>raw.hourly.showers.pop(),raw=>raw.hourly.precipitation_probability[1]=101]) {
    const raw=rainy(); alter(raw); const current=core.normalizeForecast(raw,city,NOW);
    assert.equal(current.temperature,0); assert.equal(current.rainForecast,null); assert.equal(core.rainCandidate(current,NOW),null);
  }
});

test('rain threshold uses a future hourly slot within one hour, probability at least 50 and liquid rain at least 0.1mm',()=>{
  assert.equal(core.rainCandidate(weather(),NOW).at,NOW+3600000);
  for(const change of [value=>value.rainForecast.slots[1].probability=49.9,value=>value.rainForecast.slots[1].rainMm=.099,value=>value.rainForecast.slots[1].at=NOW+3600001]) {
    const value=weather(); change(value); assert.equal(core.rainCandidate(value,NOW),null);
  }
  const showers=weather(); showers.rainForecast.slots[1].rainMm=0;showers.rainForecast.slots[1].showersMm=.1;
  assert.notEqual(core.rainCandidate(showers,NOW),null);
  assert.equal(core.rainCandidate(weather(),NOW+core.TTL_MS),null);
  const crossed=weather();crossed.rainForecast.cityKey=other.key;assert.equal(core.rainCandidate(crossed,NOW),null);
  const future=weather();future.fetchedAt+=1000;future.rainForecast.fetchedAt+=1000;assert.equal(core.rainCandidate(future,NOW),null);
});

test('quiet hours use the source city timezone with exact 08:00 inclusive and 22:00 exclusive boundaries',()=>{
  for(const [hour,minute,eligible] of [[7,59,false],[8,0,true],[21,59,true],[22,0,false],[0,0,false]]) {
    const now=Date.UTC(2026,10,29,hour-8,minute),current=weather(now);
    const plan=core.planRainReminder(city,current,preferences,null,now,'notDetermined');
    assert.equal(Boolean(plan.reminder),eligible,`local ${hour}:${minute}`);
  }
  const ny=weather(NOW,'America/New_York');
  assert.equal(core.planRainReminder(city,ny,preferences,null,NOW,'authorized').reason,'quiet');
});

test('system authorization failure consumes no event and never switches to island automatically',()=>{
  const ledger={version:1,records:[]};
  for(const authorization of ['notDetermined','denied',undefined]) {
    const plan=core.planRainReminder(city,weather(),{rainChannel:'system'},ledger,NOW,authorization);
    assert.equal(plan.reason,'authorization');assert.equal(plan.reminder,null);assert.equal(plan.ledger,undefined);
  }
  assert.equal(ledger.records.length,0);
  assert.equal(core.planRainReminder(city,weather(),{rainChannel:'system'},ledger,NOW,'authorized').reminder.channel,'system');
});

test('stable rain event IDs and the persisted city cooldown dedupe across channels and allow the exact three-hour boundary',()=>{
  const first=core.planRainReminder(city,weather(),preferences,null,NOW,'authorized');
  assert.match(first.reminder.id,/^weather-rain-[A-Za-z0-9_.-]+$/); assert(first.reminder.id.length<=120);
  assert.equal(core.planRainReminder(city,weather(),{rainChannel:'system'},first.ledger,NOW,'authorized').reason,'seen');
  const later=NOW+2*3600000;
  assert.equal(core.planRainReminder(city,weather(later),preferences,first.ledger,later,'authorized').reason,'cooldown');
  const after=NOW+3*3600000;
  assert.equal(core.planRainReminder(city,weather(after),preferences,first.ledger,after,'authorized').reason,'eligible');
  assert.equal(first.ledger.records.length,1);
});

test('only same-city fresh background weather can replace a cache; malformed, old and cross-city results preserve it',()=>{
  const base=weather(); base.fetchedAt-=20*60000;base.observedAt-=20*60000;base.rainForecast=null;
  const state={weather:core.makeCache(city,base)};
  const job={id:'weather',key:city.key,fetchedAt:NOW,response:reply(rainy()),lastError:null};
  assert.equal(core.selectWeatherSource(state,{jobs:{weather:job}},NOW).origin,'background');
  for(const bad of [{...job,key:other.key},{...job,response:{status:500,body:'error'}},{...job,response:{status:200,body:'[]'}},{...job,fetchedAt:NOW-core.TTL_MS},{...job,fetchedAt:NOW+301000}]) {
    const chosen=core.selectWeatherSource(state,{jobs:{weather:bad}},NOW);
    assert.equal(chosen.origin,'cache'); assert.equal(chosen.weather.fetchedAt,base.fetchedAt);
  }
  const oldObservation=rainy(); oldObservation.current.time-=31*60;
  assert.equal(core.selectWeatherSource(state,{jobs:{weather:{...job,response:reply(oldObservation)}}},NOW).origin,'cache');
});

test('tampered rain cache is discarded while valid current weather and unknown application fields remain intact',()=>{
  const envelope=core.makeCache(city,weather()); envelope.current.rainForecast.timezone='UTC';
  const current=core.readCache(envelope,NOW); assert.equal(current.weather.temperature,0);assert.equal(current.weather.rainForecast,null);
  assert.equal(core.planRainReminder(city,current.weather,preferences,null,NOW,'authorized').reminder,null);
});
