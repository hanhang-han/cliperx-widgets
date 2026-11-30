// Entirely synthetic, offline test fixtures. These are not observations or user cities.
export const NOW = Date.UTC(2026, 10, 29, 4, 0);
export const CITY_A = {
  id: 900000001, name: '合成测试甲', admin1: '合成地区甲', country: '测试数据',
  country_code: 'ZZ', latitude: 39.9, longitude: 116.4, timezone: 'Asia/Shanghai',
};
export const CITY_B = {
  id: 900000002, name: '合成测试乙', admin1: '合成地区乙', country: '测试数据',
  country_code: 'ZZ', latitude: 40.7, longitude: -74, timezone: 'America/New_York',
};
export const WMO_CODES = [0, 1, 2, 3, 45, 48, 51, 53, 55, 56, 57, 61, 63, 65, 66, 67, 71, 73, 75, 77, 80, 81, 82, 85, 86, 95, 96, 97, 99];
export function forecast(which = 'A') {
  const ny = which === 'B';
  return {
    fixtureNotice: 'SYNTHETIC TEST DATA; NOT REAL WEATHER',
    latitude: ny ? CITY_B.latitude : CITY_A.latitude, longitude: ny ? CITY_B.longitude : CITY_A.longitude,
    timezone: ny ? 'America/New_York' : 'Asia/Shanghai', utc_offset_seconds: ny ? -18000 : 28800,
    current_units: { time: 'unixtime', temperature_2m: '°C', apparent_temperature: '°C',
      relative_humidity_2m: '%', wind_speed_10m: 'km/h', wind_direction_10m: '°',
      precipitation: 'mm', cloud_cover: '%', surface_pressure: 'hPa', weather_code: 'wmo code', is_day: '' },
    current: { time: NOW / 1000, temperature_2m: ny ? 17 : 0, apparent_temperature: -2,
      relative_humidity_2m: 0, wind_speed_10m: 0, wind_direction_10m: 0, precipitation: 0,
      cloud_cover: ny ? 90 : 0, surface_pressure: 1008, weather_code: ny ? 63 : 0, is_day: ny ? 0 : 1 },
    daily_units: { time: 'unixtime', temperature_2m_max: '°C', temperature_2m_min: '°C', sunrise: 'unixtime', sunset: 'unixtime' },
    daily: {
      time: ny ? [Date.UTC(2026, 10, 27, 5) / 1000, Date.UTC(2026, 10, 28, 5) / 1000] : [Date.UTC(2026, 10, 28, 16) / 1000],
      temperature_2m_max: ny ? [99, 21] : [6], temperature_2m_min: ny ? [98, 4] : [-3],
      sunrise: ny ? [Date.UTC(2026, 10, 27, 12) / 1000, Date.UTC(2026, 10, 28, 12) / 1000] : [Date.UTC(2026, 10, 28, 23) / 1000],
      sunset: ny ? [Date.UTC(2026, 10, 27, 22) / 1000, Date.UTC(2026, 10, 28, 22) / 1000] : [Date.UTC(2026, 10, 29, 9) / 1000],
    },
  };
}
export function reply(value, status = 200) { return { status, body: JSON.stringify(value) }; }
export function copy(value) { return structuredClone(value); }
export function deferred() {
  let resolve, reject;
  const promise = new Promise((a, b) => { resolve = a; reject = b; });
  return { promise, resolve, reject };
}
export const tick = () => new Promise(resolve => setImmediate(resolve));
export function timers() {
  let id = 0;
  const pending = new Map();
  return {
    setTimeout(fn, ms) { const key = ++id; pending.set(key, { fn, ms }); return key; },
    clearTimeout(key) { pending.delete(key); },
    fire() { const tasks = [...pending.values()]; pending.clear(); tasks.forEach(task => task.fn()); },
    pending,
  };
}
