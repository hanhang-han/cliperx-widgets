import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
import { NOW, CITY_A, CITY_B, WMO_CODES, forecast, reply, copy, deferred, tick, timers } from './fixtures.mjs';

const source = fs.readFileSync(new URL('../web/weather-core.js', import.meta.url), 'utf8');
const sandbox = { module: { exports: {} }, URL, Intl, Date, setTimeout, clearTimeout };
vm.runInNewContext(source, sandbox, { filename: 'weather-core.js' });
const core = sandbox.module.exports;
const plain = value => JSON.parse(JSON.stringify(value));
const cityA = core.normalizeCity(CITY_A), cityB = core.normalizeCity(CITY_B);
const normalized = which => core.normalizeForecast(forecast(which), which === 'B' ? cityB : cityA, NOW);

function harness(initial = {}, overrides = {}) {
  let saved = copy(initial);
  const calls = [], cancelled = [], writes = [], changes = [], clock = timers();
  const client = {
    network: {
      async fetch(params) { calls.push(params); return overrides.fetch ? overrides.fetch(params) : reply(forecast()); },
      async cancel(params) { cancelled.push(params.id); },
    },
    state: {
      async get() { return copy(saved); },
      async set(value) { writes.push(copy(value)); if (overrides.write) await overrides.write(value); saved = copy(value); return value; },
    },
    location: { async current() { if (overrides.locate) return overrides.locate(); throw new Error('没有定位授权'); } },
    background: overrides.background,
    notifications: overrides.notifications,
  };
  const controller = core.createWeatherController(client, {
    now: () => NOW, onChange: value => changes.push(value), ...clock, ...overrides.options,
  });
  return { controller, calls, cancelled, writes, changes, clock, getSaved: () => saved };
}

test('29 WMO codes preserve phenomenon and intensity, with explicit day/night keys', () => {
  assert.deepEqual(Object.keys(core.weatherCodes).map(Number), WMO_CODES);
  for (const code of WMO_CODES) {
    const entry = core.weatherCodes[code], day = core.mapCondition(code, 1), night = core.mapCondition(code, 0);
    assert.equal(day.code, code); assert.equal(day.label, entry.label); assert.equal(day.family, entry.family);
    assert.equal(day.key, entry.day); assert.equal(day.phase, 'day'); assert.equal(night.key, entry.night); assert.equal(night.phase, 'night');
    assert.equal(day.known, true); assert.equal(night.label, day.label);
  }
  assert.equal(core.mapCondition(97, 1).label, '强雷暴');
  assert.equal(core.mapCondition(48, 0).label, '雾（伴雾凇）');
  assert.match(core.mapCondition(66, 1).approximation, /不等同/);
  assert.notEqual(core.mapCondition(61, 1).label, core.mapCondition(65, 1).label);
  assert.equal(core.mapCondition(61, 1).key, core.mapCondition(61, 0).key);
});

test('unknown/missing code and invalid is_day are never converted to sunshine or inferred from clock', () => {
  for (const code of [undefined, null, false, '', '0', -1, 4, 123, NaN, Infinity, 0.2]) {
    const condition = core.mapCondition(code, 1);
    assert.equal(condition.known, false); assert.equal(condition.family, 'neutral');
    assert.equal(condition.key, 'not-available'); assert.equal(condition.phase, 'unknown');
  }
  for (const day of [undefined, null, false, true, '0', '1', -1, 2, NaN]) {
    const condition = core.mapCondition(63, day);
    assert.equal(condition.isDay, null); assert.equal(condition.label, '中雨');
    assert.equal(condition.key, 'not-available'); assert.equal(condition.phase, 'unknown');
  }
});

test('zero is valid while missing, nonnumeric and nonfinite measurements stay null', () => {
  const raw = forecast(), weather = core.normalizeForecast(raw, cityA, NOW);
  assert.equal(weather.temperature, 0); assert.equal(weather.windSpeed, 0); assert.equal(weather.humidity, 0);
  assert.equal(weather.code, 0); assert.equal(weather.isDay, 1);
  raw.current.temperature_2m = null; raw.current.apparent_temperature = '12'; raw.current.wind_speed_10m = Infinity;
  raw.current.relative_humidity_2m = 101; delete raw.current.precipitation;
  const partial = core.normalizeForecast(raw, cityA, NOW);
  for (const key of ['temperature', 'feelsLike', 'windSpeed', 'humidity', 'precipitation']) assert.equal(partial[key], null);
  assert.equal(partial.code, 0);
});

test('unexpected units, invalid timestamps and missing source time fail explicitly', () => {
  const raw = forecast(); raw.current_units.temperature_2m = '°F';
  assert.throws(() => core.normalizeForecast(raw, cityA, NOW), error => error.code === 'UNITS');
  for (const time of [null, '2026-11-29T04:00', NOW, 0, Infinity, NOW / 1000 + 301]) {
    const bad = forecast(); bad.current.time = time;
    assert.throws(() => core.normalizeForecast(bad, cityA, NOW), error => error.code === 'TIME');
  }
  const badZone = forecast(); badZone.timezone = 'Not/AZone';
  assert.throws(() => core.normalizeForecast(badZone, cityA, NOW), error => error.code === 'TIMEZONE');
  const noUnits = forecast(); delete noUnits.current_units.time;
  assert.throws(() => core.normalizeForecast(noUnits, cityA, NOW), error => error.code === 'UNITS');
  const tooOld = forecast(); tooOld.current.time -= 6 * 3600 + 1;
  assert.throws(() => core.normalizeForecast(tooOld, cityA, NOW), error => error.code === 'STALE');
});

test('unix timestamps convert exactly once to city local time; today is selected by local date', () => {
  const east = normalized(), west = normalized('B');
  assert.equal(core.formatLocalTime(NOW, east), '12:00');
  assert.equal(core.formatLocalTime(NOW, west), '23:00');
  assert.equal(core.formatLocalDate(NOW, east.timezone), '2026-11-29');
  assert.equal(core.formatLocalDate(NOW, west.timezone), '2026-11-28');
  assert.equal(west.high, 21); assert.equal(west.low, 4);
  assert.equal(core.formatLocalTime(west.sunrise, west), '07:00');
  assert.equal(core.formatLocalTime(east.sunset, east), '17:00');
  assert.equal(core.formatLocalTime(null, east), '--');
  assert.equal(core.formatLocalTime(NOW, { timezone: null }), '--');
  assert.equal(core.formatLocalTime(Date.UTC(2026, 6, 1, 10), west), '06:00');
  assert.equal(core.formatLocalTime(Date.UTC(2026, 11, 1, 10), west), '05:00');
  const missingSun = forecast(); missingSun.daily.sunrise = [null];
  assert.equal(core.normalizeForecast(missingSun, cityA, NOW).sunrise, null);
});

test('today values missing/wrong date/inverted range are not borrowed or fabricated', () => {
  const raw = forecast(); raw.daily.time[0] -= 86400;
  const noToday = core.normalizeForecast(raw, cityA, NOW);
  assert.equal(noToday.high, null); assert.equal(noToday.low, null); assert.equal(noToday.sunrise, null);
  const inverted = forecast(); inverted.daily.temperature_2m_max[0] = -20;
  const invalidRange = core.normalizeForecast(inverted, cityA, NOW);
  assert.equal(invalidRange.high, null); assert.equal(invalidRange.low, null);
});

test('search normalizes complete labels, deduplicates and omits invalid candidates without selecting one', () => {
  const result = core.normalizeGeocoding({ results: [CITY_A, copy(CITY_A), CITY_B, { name: '错误', latitude: null, longitude: 0 }] });
  assert.equal(result.length, 2); assert.match(result[0].label, /合成地区甲/); assert.match(result[0].label, /测试数据/);
  assert.notEqual(result[0].key, result[1].key);
  const zeroCity = core.normalizeCity({ name: '坐标零', latitude: 0, longitude: 0 });
  assert.equal(zeroCity.latitude, 0); assert.equal(zeroCity.longitude, 0);
  assert.deepEqual(plain(core.normalizeGeocoding({})), []);
  assert.throws(() => core.normalizeGeocoding({ results: 'not-array' }), error => error.code === 'FORMAT');
  assert.throws(() => core.normalizeCity({ ...CITY_A, key: cityB.key }), error => error.code === 'CITY');
});

test('URLs encode user queries and only request fixed HTTPS hosts, explicit units, Unix time and city timezone', () => {
  const query = '北京 &A?#你好';
  const search = new URL(core.buildSearchURL(query));
  assert.equal(search.hostname, 'geocoding-api.open-meteo.com'); assert.equal(search.searchParams.get('name'), query);
  assert.equal(search.searchParams.get('count'), '8'); assert.equal(search.searchParams.get('language'), 'zh');
  assert.equal(search.hash, ''); assert.equal([...search.searchParams.keys()].length, 4);
  const weather = new URL(core.buildWeatherURL(cityB));
  assert.equal(weather.protocol, 'https:'); assert.equal(weather.hostname, 'api.open-meteo.com');
  assert.equal(weather.searchParams.get('longitude'), '-74'); assert.equal(weather.searchParams.get('timezone'), 'auto');
  assert.equal(weather.searchParams.get('timeformat'), 'unixtime'); assert.equal(weather.searchParams.get('temperature_unit'), 'celsius');
  assert.equal(weather.searchParams.get('wind_speed_unit'), 'kmh');
  assert.match(weather.searchParams.get('current'), /weather_code/); assert.match(weather.searchParams.get('daily'), /sunrise,sunset/);
  assert.throws(() => core.buildSearchURL('x'), error => error.code === 'QUERY');
  assert.throws(() => core.buildSearchURL('a'.repeat(81)), error => error.code === 'QUERY');
});

test('actual status/body errors are retained and injected request receives requestID', async () => {
  await assert.rejects(core.fetchWeather(cityA, async () => reply({ reason: 'synthetic service failure' }, 500), { now: () => NOW }),
    error => error.code === 'HTTP' && error.status === 500 && /synthetic service failure/.test(error.message));
  for (const body of ['<html>bad</html>', '[]']) {
    await assert.rejects(core.fetchWeather(cityA, async () => ({ status: 200, body }), { now: () => NOW }), error => error.code === 'FORMAT');
  }
  await assert.rejects(core.searchCities('测试', async () => reply({ error: true, reason: '参数错误' })), error => error.code === 'API');
  let seen;
  await core.fetchWeather(cityA, async (url, meta) => { seen = { url, meta }; return reply(forecast()); }, { requestID: 'offline_test_1', now: () => NOW });
  assert.equal(seen.meta.requestID, 'offline_test_1'); assert.equal(new URL(seen.url).searchParams.get('latitude'), '39.9');
});

test('cache binds city identity and both source/fetch times, marks stale after 30min and hides after 6h', () => {
  const envelope = core.makeCache(cityA, normalized());
  assert.equal(envelope.expiresAt, NOW + core.TTL_MS);
  assert.equal(core.readCache(envelope, NOW).weather.temperature, 0);
  assert.equal(core.readCache(envelope, NOW + core.TTL_MS).stale, true);
  assert.equal(core.readCache(envelope, NOW + core.MAX_CACHE_AGE_MS + 1).weather, null);
  assert.equal(core.readCache(envelope, NOW + core.MAX_CACHE_AGE_MS + 1).city.key, cityA.key);
  const crossed = copy(envelope); crossed.city = plain(cityB);
  assert.equal(core.readCache(crossed, NOW).weather, null); assert.match(core.readCache(crossed, NOW).error, /不一致/);
  const oldObservation = copy(envelope); oldObservation.observedAt -= core.MAX_CACHE_AGE_MS + 1;
  oldObservation.current.observedAt = oldObservation.observedAt;
  assert.equal(core.readCache(oldObservation, NOW).weather, null);
  const future = copy(envelope); future.fetchedAt += 301000; future.current.fetchedAt = future.fetchedAt;
  assert.equal(core.readCache(future, NOW).weather, null);
  assert.equal(core.readCache(envelope, NaN).weather, null);
  const oldCurrent = copy(envelope); oldCurrent.observedAt -= 45 * 60000; oldCurrent.current.observedAt = oldCurrent.observedAt;
  assert.equal(core.readCache(oldCurrent, NOW).stale, true);
});

test('cached yesterday ranges are hidden while the aged current weather remains explicitly cached', () => {
  const lateDay = NOW + 11 * 3600000;
  const raw = forecast(); raw.current.time = lateDay / 1000;
  const weather = core.normalizeForecast(raw, cityA, lateDay);
  const envelope = core.makeCache(cityA, weather);
  const afterMidnight = core.readCache(envelope, NOW + 13 * 3600000);
  assert.notEqual(afterMidnight.weather, null); assert.equal(afterMidnight.stale, true);
  assert.equal(afterMidnight.weather.high, null); assert.equal(afterMidnight.weather.sunset, null);
});

test('no city init performs no search, forecast or location; selection commits only after save and preserves unknown state', async () => {
  const gate = deferred();
  const h = harness({ unrelated: { keep: 7 }, weather: { custom: 'preserved' } }, { write: () => gate.promise });
  try {
    await h.controller.init(); assert.equal(h.calls.length, 0); assert.equal(h.controller.getSnapshot().city, null);
    const selection = h.controller.selectCity(cityA); await tick();
    assert.equal(h.writes.length, 1); assert.equal(h.controller.getSnapshot().city, null); assert.equal(h.controller.getSnapshot().loading, true);
    gate.resolve(); await selection;
    const selected = h.controller.getSnapshot();
    assert.equal(selected.city.key, cityA.key); assert.equal(selected.weather.cityKey, cityA.key); assert.equal(selected.weather.temperature, 0);
    assert.equal(h.getSaved().unrelated.keep, 7); assert.equal(h.getSaved().weather.custom, 'preserved');
    assert.equal(h.getSaved().weather.current.units.temperature, '°C');
  } finally { h.controller.dispose(); }
});

test('failed city change retains old city/current and search input; failed refresh marks cached data stale', async () => {
  const h = harness({ weather: core.makeCache(cityA, normalized()) }, { fetch: async () => { throw new Error('合成离线失败'); } });
  try {
    await h.controller.init(); await h.controller.search('待选城市', { immediate: true });
    await h.controller.selectCity(cityB);
    let snapshot = h.controller.getSnapshot();
    assert.equal(snapshot.city.key, cityA.key); assert.equal(snapshot.weather.cityKey, cityA.key); assert.equal(snapshot.search.query, '待选城市');
    assert.match(snapshot.error, /合成离线失败/); assert.equal(h.writes.length, 1);
    assert.equal(h.getSaved().weatherSearchDraft, '待选城市'); assert.equal(h.getSaved().weather.city.key, cityA.key);
    await h.controller.refresh(); snapshot = h.controller.getSnapshot();
    assert.equal(snapshot.weather.temperature, 0); assert.equal(snapshot.stale, true);
  } finally { h.controller.dispose(); }
});

test('save failure is explicit, does not switch city, and does not poison the serial writer', async () => {
  let writeCount = 0;
  const h = harness({ unrelated: true }, { write: async () => { if (++writeCount === 1) throw new Error('合成磁盘写失败'); },
    fetch: async params => reply(forecast(new URL(params.url).searchParams.get('latitude') === String(cityB.latitude) ? 'B' : 'A')) });
  try {
    await h.controller.init(); await h.controller.selectCity(cityA);
    assert.equal(h.controller.getSnapshot().city, null); assert.match(h.controller.getSnapshot().storageError, /保存失败/);
    await h.controller.selectCity(cityB);
    assert.equal(h.controller.getSnapshot().city.key, cityB.key); assert.equal(h.controller.getSnapshot().storageError, null);
    assert.equal(h.getSaved().unrelated, true); assert.equal(h.writes.length, 2);
  } finally { h.controller.dispose(); }
});

test('late response from first city cannot overwrite second city and active request is cancelled', async () => {
  const first = deferred();
  const h = harness({}, { fetch: params => new URL(params.url).searchParams.get('latitude') === String(cityA.latitude) ? first.promise : reply(forecast('B')) });
  try {
    await h.controller.init(); const old = h.controller.selectCity(cityA); await tick();
    await h.controller.selectCity(cityB); first.resolve(reply(forecast())); await old;
    assert.equal(h.controller.getSnapshot().city.key, cityB.key); assert.equal(h.controller.getSnapshot().weather.temperature, 17);
    assert.equal(h.getSaved().weather.city.key, cityB.key); assert.equal(h.writes.length, 1);
    assert.equal(h.cancelled.length, 1); assert.match(h.cancelled[0], /^weather_current_/);
  } finally { h.controller.dispose(); }
});

test('a newer selection waits for a committed write; subsequent failure retains the actual saved city', async () => {
  const writing = deferred();
  const h = harness({}, { write: () => writing.promise, fetch: params => {
    if (new URL(params.url).searchParams.get('latitude') === String(cityB.latitude)) throw new Error('第二城市失败');
    return reply(forecast());
  } });
  try {
    await h.controller.init(); const a = h.controller.selectCity(cityA); await tick();
    assert.equal(h.writes.length, 1);
    const b = h.controller.selectCity(cityB); await tick(); assert.equal(h.calls.length, 1);
    writing.resolve(); await a; await b;
    assert.equal(h.controller.getSnapshot().city.key, cityA.key);
    assert.equal(h.getSaved().weather.city.key, cityA.key); assert.match(h.controller.getSnapshot().error, /第二城市失败/);
  } finally { h.controller.dispose(); }
});

test('a late initial state read cannot replace a city that has already been saved', async () => {
  const initialRead = deferred(); let readCount = 0, stored = {};
  const clock = timers();
  const controller = core.createWeatherController(null, {
    ...clock, now: () => NOW,
    readState: () => ++readCount === 1 ? initialRead.promise : Promise.resolve(copy(stored)),
    writeState: async value => { stored = copy(value); },
    request: async () => reply(forecast('B')),
  });
  try {
    const initial = controller.init();
    await controller.selectCity(cityB);
    initialRead.resolve({ weather: core.makeCache(cityA, normalized()) }); await initial;
    assert.equal(controller.getSnapshot().city.key, cityB.key);
    assert.equal(controller.getSnapshot().weather.cityKey, cityB.key); assert.equal(stored.weather.city.key, cityB.key);
  } finally { controller.dispose(); }
});

test('view observer failure cannot turn a successful save into a failed or repeated write', async () => {
  const h = harness({}, { options: { onChange() { throw new Error('synthetic view observer'); } } });
  try {
    await h.controller.init(); await h.controller.selectCity(cityA);
    assert.equal(h.controller.getSnapshot().city.key, cityA.key);
    assert.equal(h.controller.getSnapshot().storageError, null); assert.equal(h.writes.length, 1);
  } finally { h.controller.dispose(); }
});

test('search debounce, immediate submit and late response never select or replace newer results', async () => {
  const first = deferred();
  const h = harness({}, { fetch: params => new URL(params.url).searchParams.get('name') === '旧搜索' ? first.promise : reply({ results: [CITY_B] }) });
  try {
    await h.controller.init();
    const notSent = h.controller.search('防抖查询'); assert.equal(h.calls.length, 0);
    const old = h.controller.search('旧搜索', { immediate: true }); await notSent; await tick();
    const fresh = await h.controller.search('新搜索', { immediate: true });
    first.resolve(reply({ results: [CITY_A] })); const stale = await old;
    assert.equal(fresh[0].key, cityB.key); assert.deepEqual(plain(stale), []);
    assert.equal(h.controller.getSnapshot().search.results[0].key, cityB.key);
    assert.equal(h.controller.getSnapshot().city, null); assert.equal(h.cancelled.length, 1);
  } finally { h.controller.dispose(); }
});

test('hidden/disposed controller clears timers, cancels requests and ignores late responses', async () => {
  const pending = deferred();
  const h = harness({}, { fetch: () => pending.promise });
  await h.controller.init(); const operation = h.controller.selectCity(cityA); await tick();
  h.controller.search('隐藏测试'); assert.notEqual(h.clock.pending.size, 0);
  h.controller.setVisible(false);
  assert.equal(h.clock.pending.size, 0); assert.equal(h.controller.getSnapshot().loading, false);
  assert.equal(h.cancelled.length, 1);
  const count = h.changes.length; h.controller.dispose(); pending.resolve(reply(forecast())); await operation;
  assert.equal(h.changes.length, count); assert.equal(h.writes.length, 0);
});

test('visible cached instance schedules 30min refresh and hidden state owns no timer', async () => {
  const h = harness({ weather: core.makeCache(cityA, normalized()) });
  try {
    await h.controller.init(); assert.equal(h.calls.length, 0);
    assert.equal([...h.clock.pending.values()][0].ms, core.TTL_MS);
    h.controller.setVisible(false); assert.equal(h.clock.pending.size, 0);
    h.controller.setVisible(true); assert.equal(h.clock.pending.size, 1);
  } finally { h.controller.dispose(); }
});

test('running cached instance clears yesterday daily values when shown on the next local day', async () => {
  let time = NOW + 11 * 3600000;
  const raw = forecast(); raw.current.time = time / 1000;
  const weather = core.normalizeForecast(raw, cityA, time);
  const h = harness({ weather: core.makeCache(cityA, weather) }, {
    options: { now: () => time }, fetch: async () => { throw new Error('synthetic offline at midnight'); },
  });
  try {
    await h.controller.init(); assert.equal(h.controller.getSnapshot().weather.high, 6);
    h.controller.setVisible(false); time += 2 * 3600000;
    h.controller.setVisible(true); await tick();
    assert.equal(h.controller.getSnapshot().weather.high, null);
    assert.equal(h.controller.getSnapshot().weather.sunset, null); assert.equal(h.controller.getSnapshot().stale, true);
  } finally { h.controller.dispose(); }
});

test('location is explicit, coarse, validated and works without reverse-geocoded place names', async () => {
  let located = 0;
  const h = harness({}, { locate: () => { located++; return { latitude: 39.9, longitude: 116.4, accuracyMeters: 1200,
    timestamp: NOW, city: null, region: null, country: null, countryCode: null, timezone: null, coarse: true }; } });
  try {
    await h.controller.init(); assert.equal(located, 0); assert.equal(h.calls.length, 0);
    await h.controller.useCurrentLocation();
    assert.equal(located, 1); assert.equal(h.controller.getSnapshot().city.name, '当前位置');
    assert.equal(h.controller.getSnapshot().city.id, null); assert.equal(h.controller.getSnapshot().locationLoading, false);
    assert.equal(h.getSaved().weather.current.cityKey, h.getSaved().weather.city.key);
  } finally { h.controller.dispose(); }
  for (const value of [
    { latitude: null, longitude: 1, accuracyMeters: 10, timestamp: NOW, coarse: true },
    { latitude: 1, longitude: 1, accuracyMeters: 10, timestamp: NOW, coarse: false },
    { latitude: 1, longitude: 1, accuracyMeters: 10, timestamp: NOW - 11 * 60000, coarse: true },
  ]) assert.throws(() => core.normalizeLocation(value, NOW));
  assert.equal(core.normalizeLocation({ latitude: 0, longitude: 0, accuracyMeters: 1100.5,
    timestamp: NOW + 0.25, coarse: true }, NOW).name, '当前位置');
});

test('denied/late location retains previous city/weather/search and never starts a forecast', async () => {
  const gate = deferred();
  const h = harness({ weather: core.makeCache(cityA, normalized()) }, { locate: () => gate.promise });
  try {
    await h.controller.init(); const location = h.controller.useCurrentLocation(); await tick();
    assert.equal(h.controller.getSnapshot().locationLoading, true);
    h.controller.setVisible(false);
    gate.resolve({ latitude: 1, longitude: 1, accuracyMeters: 1000, timestamp: NOW, coarse: true }); await location;
    assert.equal(h.calls.length, 0); assert.equal(h.controller.getSnapshot().city.key, cityA.key);
  } finally { h.controller.dispose(); }
  const denied = harness({ weather: core.makeCache(cityA, normalized()) });
  try {
    await denied.controller.init(); await denied.controller.useCurrentLocation();
    assert.match(denied.controller.getSnapshot().error, /没有定位授权/);
    assert.equal(denied.controller.getSnapshot().weather.temperature, 0); assert.equal(denied.calls.length, 0);
  } finally { denied.controller.dispose(); }
});


test('preferences configure one current-city job only when enabled and never authorize notifications automatically', async () => {
  const configured = [], removed = [], notifications = [];
  const h = harness({weather:core.makeCache(cityA,normalized()),weatherPreferences:{futureField:7}}, {
    background:{async configure(params){configured.push(copy(params));return {...params,response:null};},async remove(params){removed.push(params);},async status(){return null;}},
    notifications:{async status(){notifications.push('status');return {authorization:'notDetermined'};},async authorize(){notifications.push('authorize');return {authorization:'authorized'};}}
  });
  try {
    await h.controller.init(); await h.controller.reconcileBackground();
    assert.equal(configured.length,0); assert(removed.length > 0); assert.equal(notifications.length,0);
    await h.controller.updatePreferences({summaryEnabled:true});
    assert.equal(configured.at(-1).key,cityA.key); assert.equal(configured.at(-1).intervalSeconds,1800);
    assert.equal(new URL(configured.at(-1).request.url).hostname,'api.open-meteo.com');
    await h.controller.updatePreferences({rainChannel:'system'});
    assert.equal(notifications.length,0); assert.equal(h.getSaved().weatherPreferences.futureField,7);
    await h.controller.notificationStatus(); assert.deepEqual(notifications,['status']);
    await h.controller.authorizeNotifications(); assert.deepEqual(notifications,['status','authorize']);
    await h.controller.updatePreferences({summaryEnabled:false,rainChannel:'off'});
    assert.equal(h.controller.getSnapshot().backgroundJob,null); assert.equal(removed.at(-1).id,'weather');
  } finally { h.controller.dispose(); }
});

test('background configuration failure is explicit and retains saved desired preferences for retry', async () => {
  const h = harness({weather:core.makeCache(cityA,normalized())},{background:{async configure(){throw new Error('synthetic background unavailable');},async remove(){}}});
  try {
    await h.controller.init(); await h.controller.updatePreferences({rainChannel:'island'});
    assert.equal(h.getSaved().weatherPreferences.rainChannel,'island');
    assert.match(h.controller.getSnapshot().backgroundError,/synthetic background unavailable/);
    assert.equal(h.controller.getSnapshot().backgroundJob,null);
  } finally { h.controller.dispose(); }
});

test('city, settings and search draft share one serial writer without losing unrelated data', async () => {
  const gate = deferred(); let writes = 0;
  const h = harness({keep:{v:7},weatherPreferences:{custom:'keep'}},{write:async()=>{if(++writes===1)await gate.promise;},fetch:async params=>new URL(params.url).pathname.endsWith('/search')?reply({results:[]}):reply(forecast())});
  try {
    await h.controller.init();
    const city = h.controller.selectCity(cityA); await tick();
    const preferences = h.controller.updatePreferences({rainChannel:'island'});
    const draft = h.controller.search('保留搜索',{immediate:true});
    gate.resolve(); await city; await preferences; await draft; await tick();
    assert.equal(h.getSaved().weather.city.key,cityA.key);
    assert.equal(h.getSaved().weatherPreferences.rainChannel,'island'); assert.equal(h.getSaved().weatherPreferences.custom,'keep');
    assert.equal(h.getSaved().weatherSearchDraft,'保留搜索'); assert.equal(h.getSaved().keep.v,7);
  } finally { h.controller.dispose(); }
});

test('late initial state cannot roll back saved preferences or the current search draft', async () => {
  const initial = deferred(); let reads = 0, stored = {};
  const controller = core.createWeatherController(null,{...timers(),now:()=>NOW,
    readState:()=>++reads===1?initial.promise:Promise.resolve(copy(stored)),writeState:async value=>{stored=copy(value);},request:async()=>reply({results:[]})});
  try {
    const loading = controller.init();
    await controller.updatePreferences({summaryEnabled:true});
    await controller.search('草稿保留',{immediate:true}); await tick();
    initial.resolve({weatherPreferences:{summaryEnabled:false},weatherSearchDraft:'旧草稿'}); await loading;
    assert.equal(controller.getSnapshot().preferences.summaryEnabled,true); assert.equal(controller.getSnapshot().search.query,'草稿保留');
    assert.equal(stored.weatherSearchDraft,'草稿保留');
  } finally { controller.dispose(); }
});

test('cancel location preserves draft and saved city while ignoring a late location result', async () => {
  const gate = deferred();
  const h = harness({weather:core.makeCache(cityA,normalized()),weatherSearchDraft:'同名城市'},{locate:()=>gate.promise});
  try {
    await h.controller.init(); const location = h.controller.useCurrentLocation(); await tick();
    h.controller.cancelLocation(); assert.equal(h.controller.getSnapshot().locationLoading,false);
    gate.resolve({latitude:0,longitude:0,accuracyMeters:1000,timestamp:NOW,coarse:true}); await location;
    assert.equal(h.calls.length,0); assert.equal(h.controller.getSnapshot().city.key,cityA.key); assert.equal(h.controller.getSnapshot().search.query,'同名城市');
  } finally { h.controller.dispose(); }
});

test('cached background status updates the visible weather without issuing a foreground request or writing application state', async () => {
  const old = normalized(); old.fetchedAt -= 20*60000; old.observedAt -= 20*60000;
  const h = harness({weather:core.makeCache(cityA,old)},{background:{async status(){return {id:'weather',key:cityA.key,fetchedAt:NOW,response:reply(forecast())};},async configure(){},async remove(){}}});
  try {
    await h.controller.init(); await h.controller.loadBackground();
    assert.equal(h.controller.getSnapshot().fetchedAt,NOW); assert.equal(h.calls.length,0); assert.equal(h.writes.length,0);
  } finally { h.controller.dispose(); }
});
