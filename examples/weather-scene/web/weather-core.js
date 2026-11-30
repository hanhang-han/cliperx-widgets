/* Weather domain only. No direct network, DOM, preset city, or synthetic weather.
 * WMO labels and artwork keys: CliperX docs/design/weather-widget/meteocons/weather-code-map.json.
 * Weather data: Open-Meteo (CC BY 4.0); place names: GeoNames. See attribution below.
 */
(function (root, factory) {
  'use strict';
  var api = factory();
  if (typeof module === 'object' && module.exports) module.exports = api;
  if (root) Object.defineProperty(root, 'WeatherCore', { value: api, writable: false, configurable: false });
})(typeof window === 'object' ? window : typeof globalThis === 'object' ? globalThis : this, function () {
  'use strict';
  var TTL_MS = 30 * 60 * 1000;
  var MAX_CACHE_AGE_MS = 6 * 60 * 60 * 1000;
  var FUTURE_ALLOWANCE_MS = 5 * 60 * 1000;
  var CODES = {"0":{"code":0,"label":"晴","officialDescription":"Clear sky","family":"clear","day":"clear-day","night":"clear-night","unknownDay":"not-available","approximation":null,"sharesIntensityArtwork":false},"1":{"code":1,"label":"大部晴朗","officialDescription":"Mainly clear","family":"mainly-clear","day":"mostly-clear-day","night":"mostly-clear-night","unknownDay":"not-available","approximation":null,"sharesIntensityArtwork":false},"2":{"code":2,"label":"局部多云","officialDescription":"Partly cloudy","family":"partly-cloudy","day":"partly-cloudy-day","night":"partly-cloudy-night","unknownDay":"not-available","approximation":null,"sharesIntensityArtwork":false},"3":{"code":3,"label":"阴","officialDescription":"Overcast","family":"overcast","day":"overcast-day","night":"overcast-night","unknownDay":"not-available","approximation":null,"sharesIntensityArtwork":false},"45":{"code":45,"label":"雾","officialDescription":"Fog","family":"fog","day":"fog-day","night":"fog-night","unknownDay":"not-available","approximation":null,"sharesIntensityArtwork":false},"48":{"code":48,"label":"雾（伴雾凇）","officialDescription":"Depositing rime fog","family":"rime-fog","day":"fog-day","night":"fog-night","unknownDay":"not-available","approximation":"无独立雾凇附着动画；复用雾图形，文字明确保留雾凇现象。","sharesIntensityArtwork":false},"51":{"code":51,"label":"轻毛毛雨","officialDescription":"Light drizzle","family":"drizzle","day":"drizzle","night":"drizzle","unknownDay":"not-available","approximation":null,"sharesIntensityArtwork":true},"53":{"code":53,"label":"中毛毛雨","officialDescription":"Moderate drizzle","family":"drizzle","day":"drizzle","night":"drizzle","unknownDay":"not-available","approximation":null,"sharesIntensityArtwork":true},"55":{"code":55,"label":"密集毛毛雨","officialDescription":"Dense drizzle","family":"drizzle","day":"drizzle","night":"drizzle","unknownDay":"not-available","approximation":null,"sharesIntensityArtwork":true},"56":{"code":56,"label":"轻冻毛毛雨","officialDescription":"Light freezing drizzle","family":"freezing-drizzle","day":"drizzle","night":"drizzle","unknownDay":"not-available","approximation":"无精确结冰素材；仅复用相应液态降水图形，准确冻结现象由文字保留。不等同于 sleet（冰粒/雨夹雪），不承诺独立精准结冰动画。","sharesIntensityArtwork":true},"57":{"code":57,"label":"密集冻毛毛雨","officialDescription":"Dense freezing drizzle","family":"freezing-drizzle","day":"drizzle","night":"drizzle","unknownDay":"not-available","approximation":"无精确结冰素材；仅复用相应液态降水图形，准确冻结现象由文字保留。不等同于 sleet（冰粒/雨夹雪），不承诺独立精准结冰动画。","sharesIntensityArtwork":true},"61":{"code":61,"label":"小雨","officialDescription":"Slight rain","family":"rain","day":"rain","night":"rain","unknownDay":"not-available","approximation":null,"sharesIntensityArtwork":true},"63":{"code":63,"label":"中雨","officialDescription":"Moderate rain","family":"rain","day":"rain","night":"rain","unknownDay":"not-available","approximation":null,"sharesIntensityArtwork":true},"65":{"code":65,"label":"大雨","officialDescription":"Heavy rain","family":"rain","day":"rain","night":"rain","unknownDay":"not-available","approximation":null,"sharesIntensityArtwork":true},"66":{"code":66,"label":"轻冻雨","officialDescription":"Light freezing rain","family":"freezing-rain","day":"rain","night":"rain","unknownDay":"not-available","approximation":"无精确结冰素材；仅复用相应液态降水图形，准确冻结现象由文字保留。不等同于 sleet（冰粒/雨夹雪），不承诺独立精准结冰动画。","sharesIntensityArtwork":true},"67":{"code":67,"label":"强冻雨","officialDescription":"Heavy freezing rain","family":"freezing-rain","day":"rain","night":"rain","unknownDay":"not-available","approximation":"无精确结冰素材；仅复用相应液态降水图形，准确冻结现象由文字保留。不等同于 sleet（冰粒/雨夹雪），不承诺独立精准结冰动画。","sharesIntensityArtwork":true},"71":{"code":71,"label":"小雪","officialDescription":"Slight snowfall","family":"snow","day":"snow","night":"snow","unknownDay":"not-available","approximation":null,"sharesIntensityArtwork":true},"73":{"code":73,"label":"中雪","officialDescription":"Moderate snowfall","family":"snow","day":"snow","night":"snow","unknownDay":"not-available","approximation":null,"sharesIntensityArtwork":true},"75":{"code":75,"label":"大雪","officialDescription":"Heavy snowfall","family":"snow","day":"snow","night":"snow","unknownDay":"not-available","approximation":null,"sharesIntensityArtwork":true},"77":{"code":77,"label":"雪粒","officialDescription":"Snow grains","family":"snow-grains","day":"snowflake","night":"snowflake","unknownDay":"not-available","approximation":"无独立雪粒动画；雪晶为雪类替代，不能把雪粒和雪花视为精确相同。","sharesIntensityArtwork":false},"80":{"code":80,"label":"小阵雨","officialDescription":"Slight rain showers","family":"rain-showers","day":"rain","night":"rain","unknownDay":"not-available","approximation":"复用雨图形；阵性与强度由真实码对应文字保留，不宣称图形分别精确表达。","sharesIntensityArtwork":true},"81":{"code":81,"label":"中阵雨","officialDescription":"Moderate rain showers","family":"rain-showers","day":"rain","night":"rain","unknownDay":"not-available","approximation":"复用雨图形；阵性与强度由真实码对应文字保留，不宣称图形分别精确表达。","sharesIntensityArtwork":true},"82":{"code":82,"label":"猛烈阵雨","officialDescription":"Violent rain showers","family":"rain-showers","day":"rain","night":"rain","unknownDay":"not-available","approximation":"复用雨图形；阵性与强度由真实码对应文字保留，不宣称图形分别精确表达。","sharesIntensityArtwork":true},"85":{"code":85,"label":"小阵雪","officialDescription":"Slight snow showers","family":"snow-showers","day":"snow","night":"snow","unknownDay":"not-available","approximation":"复用雪图形；阵性与强度由真实码对应文字保留。","sharesIntensityArtwork":true},"86":{"code":86,"label":"强阵雪","officialDescription":"Heavy snow showers","family":"snow-showers","day":"snow","night":"snow","unknownDay":"not-available","approximation":"复用雪图形；阵性与强度由真实码对应文字保留。","sharesIntensityArtwork":true},"95":{"code":95,"label":"雷暴","officialDescription":"Thunderstorm","family":"thunderstorm","day":"thunderstorms","night":"thunderstorms","unknownDay":"not-available","approximation":null,"sharesIntensityArtwork":true},"96":{"code":96,"label":"雷暴伴轻度冰雹","officialDescription":"Thunderstorm with slight hail","family":"thunderstorm-hail","day":"thunderstorms-hail","night":"thunderstorms-hail","unknownDay":"not-available","approximation":null,"sharesIntensityArtwork":true},"97":{"code":97,"label":"强雷暴","officialDescription":"Heavy thunderstorm","family":"thunderstorm","day":"thunderstorms","night":"thunderstorms","unknownDay":"not-available","approximation":null,"sharesIntensityArtwork":true},"99":{"code":99,"label":"雷暴伴强冰雹","officialDescription":"Thunderstorm with heavy hail","family":"thunderstorm-hail","day":"thunderstorms-hail","night":"thunderstorms-hail","unknownDay":"not-available","approximation":null,"sharesIntensityArtwork":true}};
  Object.keys(CODES).forEach(function (key) { Object.freeze(CODES[key]); });
  Object.freeze(CODES);
  var ATTRIBUTION = Object.freeze({
    weather: 'Open-Meteo',
    weatherURL: 'https://open-meteo.com/',
    documentationURL: 'https://open-meteo.com/en/docs',
    geocodingURL: 'https://open-meteo.com/en/docs/geocoding-api',
    license: 'CC BY 4.0',
    licenseURL: 'https://creativecommons.org/licenses/by/4.0/',
    serviceLicenseURL: 'https://open-meteo.com/en/licence',
    places: 'GeoNames',
    placesURL: 'https://www.geonames.org/',
    termsURL: 'https://open-meteo.com/en/terms',
    pricingURL: 'https://open-meteo.com/en/pricing',
    notice: '天气为 Open-Meteo 模型数据；已转换为城市当地时间、摄氏度和千米/小时。地名来自 GeoNames。免费服务仅用于个人非商业本机使用。'
  });
  function object(value) { return value !== null && typeof value === 'object' && !Array.isArray(value); }
  function finite(value, minimum, maximum) {
    return typeof value === 'number' && Number.isFinite(value) && value >= minimum && value <= maximum ? value : null;
  }
  function text(value, max) {
    return typeof value === 'string' && value.trim() && value.trim().length <= max && !/[\u0000-\u001f\u007f]/.test(value)
      ? value.trim() : null;
  }
  function epochMS(value) { return finite(value, 946684800000, 4102444800000); }
  function unixMS(value) { return Number.isInteger(value) && finite(value, 946684800, 4102444800) !== null ? value * 1000 : null; }
  function validZone(value) {
    if (!text(value, 100)) return false;
    try { new Intl.DateTimeFormat('en', { timeZone: value }).format(0); return true; } catch (_) { return false; }
  }
  function clone(value) { return JSON.parse(JSON.stringify(value)); }
  function WeatherError(code, message, status) {
    this.name = 'WeatherError'; this.code = code; this.message = message;
    if (status !== undefined) this.status = status;
  }
  WeatherError.prototype = Object.create(Error.prototype);
  WeatherError.prototype.constructor = WeatherError;
  function fail(code, message, status) { throw new WeatherError(code, message, status); }
  function errorText(error) { return text(error && error.message, 500) || '请求失败，请稍后重试。'; }

  function mapCondition(code, isDay) {
    var entry = typeof code === 'number' && Number.isInteger(code) ? CODES[String(code)] : null;
    var day = isDay === 1 ? 1 : isDay === 0 ? 0 : null;
    if (!entry) return { code: null, label: '天气未知', officialDescription: null, family: 'neutral',
      key: 'not-available', isDay: day, phase: 'unknown', known: false,
      approximation: null, sharesIntensityArtwork: false };
    return { code: entry.code, label: entry.label, officialDescription: entry.officialDescription,
      family: entry.family, key: day === 1 ? entry.day : day === 0 ? entry.night : entry.unknownDay,
      isDay: day, phase: day === 1 ? 'day' : day === 0 ? 'night' : 'unknown', known: true,
      approximation: entry.approximation, sharesIntensityArtwork: entry.sharesIntensityArtwork };
  }

  function normalizeCity(value) {
    if (!object(value)) fail('CITY', '城市信息无效，请重新搜索。');
    var name = text(value.name, 120), lat = finite(value.latitude, -90, 90), lon = finite(value.longitude, -180, 180);
    if (!name || lat === null || lon === null) fail('CITY', '城市名称或坐标无效，请重新搜索。');
    var id = Number.isSafeInteger(value.id) && value.id > 0 ? value.id : null;
    var key = 'om:' + (id === null ? 'coordinates' : id) + ':' + lat.toFixed(6) + ',' + lon.toFixed(6);
    if (value.key !== undefined && value.key !== key) fail('CITY', '城市标识与坐标不匹配，请重新搜索。');
    var admin1 = text(value.admin1, 120) || '', country = text(value.country, 120) || '';
    var countryCode = text(value.countryCode || value.country_code, 3) || '';
    var timezone = validZone(value.timezone) ? value.timezone : null;
    var parts = [name];
    if (admin1 && admin1 !== name) parts.push(admin1);
    if (country && country !== name && country !== admin1) parts.push(country);
    return { key: key, id: id, name: name, admin1: admin1, country: country, countryCode: countryCode,
      latitude: lat, longitude: lon, timezone: timezone, label: parts.join(' · ') };
  }
  function normalizeGeocoding(payload) {
    if (!object(payload)) fail('FORMAT', '城市搜索返回了无效数据。');
    if (payload.error === true) fail('API', text(payload.reason, 220) || '城市搜索服务拒绝了请求。');
    if (payload.results == null) return [];
    if (!Array.isArray(payload.results)) fail('FORMAT', '城市搜索结果格式无效。');
    var seen = new Set(), cities = [];
    payload.results.slice(0, 8).forEach(function (value) {
      try {
        var city = normalizeCity(value);
        if (!seen.has(city.key)) { seen.add(city.key); cities.push(city); }
      } catch (_) { /* An invalid candidate never becomes an automatic selection. */ }
    });
    return cities;
  }
  function normalizeLocation(value, now) {
    if (!object(value) || value.coarse !== true || finite(value.accuracyMeters, 0, 1000000) === null ||
      epochMS(value.timestamp) === null || value.timestamp > now + FUTURE_ALLOWANCE_MS ||
      now - value.timestamp > 10 * 60 * 1000) fail('LOCATION', '定位结果无效或过期，请重新定位或搜索城市。');
    return normalizeCity({ name: text(value.city, 120) || '当前位置', admin1: value.region,
      country: value.country, countryCode: value.countryCode, timezone: value.timezone,
      latitude: value.latitude, longitude: value.longitude });
  }
  function buildSearchURL(query) {
    var name = text(query, 80);
    if (!name || Array.from(name).length < 2) fail('QUERY', '请输入至少两个字，最多 80 个字符。');
    var url = new URL('https://geocoding-api.open-meteo.com/v1/search');
    url.searchParams.set('name', name); url.searchParams.set('count', '8');
    url.searchParams.set('language', 'zh'); url.searchParams.set('format', 'json');
    return url.href;
  }
  function buildWeatherURL(value) {
    var city = normalizeCity(value);
    var url = new URL('https://api.open-meteo.com/v1/forecast');
    url.searchParams.set('latitude', String(city.latitude)); url.searchParams.set('longitude', String(city.longitude));
    url.searchParams.set('current', 'temperature_2m,apparent_temperature,relative_humidity_2m,is_day,weather_code,wind_speed_10m,wind_direction_10m,precipitation,cloud_cover,surface_pressure');
    url.searchParams.set('daily', 'temperature_2m_max,temperature_2m_min,sunrise,sunset');
    url.searchParams.set('temperature_unit', 'celsius'); url.searchParams.set('wind_speed_unit', 'kmh');
    url.searchParams.set('precipitation_unit', 'mm'); url.searchParams.set('timezone', 'auto');
    url.searchParams.set('timeformat', 'unixtime'); url.searchParams.set('forecast_days', '1');
    url.searchParams.set('hourly', 'precipitation_probability,rain,showers'); url.searchParams.set('forecast_hours', '3');
    return url.href;
  }
  function dateKey(timestamp, zone) {
    if (epochMS(timestamp) === null || !validZone(zone)) return null;
    var parts = new Intl.DateTimeFormat('en', { timeZone: zone, year: 'numeric', month: '2-digit', day: '2-digit' }).formatToParts(timestamp);
    function part(type) { return parts.find(function (value) { return value.type === type; }).value; }
    return part('year') + '-' + part('month') + '-' + part('day');
  }
  function formatLocalTime(timestamp, weather) {
    var zone = typeof weather === 'string' ? weather : weather && weather.timezone;
    if (epochMS(timestamp) === null || !validZone(zone)) return '--';
    return new Intl.DateTimeFormat('en-GB', { timeZone: zone, hour: '2-digit', minute: '2-digit', hourCycle: 'h23' }).format(timestamp);
  }
  function field(source, units, key, unit, minimum, maximum, warnings) {
    if (source[key] == null) { warnings.push(key); return null; }
    if (!units || units[key] !== unit) fail('UNITS', '天气数据单位不受支持（' + key + '），未按预期单位展示。');
    var result = finite(source[key], minimum, maximum);
    if (result === null) warnings.push(key);
    return result;
  }
  function normalizeForecast(payload, value, fetchedAt) {
    var city = normalizeCity(value);
    if (epochMS(fetchedAt) === null) fail('TIME', '本机时间无效，无法标记天气时效。');
    if (!object(payload)) fail('FORMAT', '天气服务返回了无效数据。');
    if (payload.error === true) fail('API', text(payload.reason, 220) || '天气服务拒绝了请求。');
    if (!object(payload.current)) fail('FORMAT', '天气服务没有返回当前天气。');
    if (!validZone(payload.timezone) || !Number.isInteger(payload.utc_offset_seconds) || finite(payload.utc_offset_seconds, -50400, 50400) === null) {
      fail('TIMEZONE', '天气返回的城市时区无效，未使用电脑时区替代。');
    }
    var current = payload.current, units = payload.current_units, warnings = [];
    if (!object(units) || units.time !== 'unixtime') fail('UNITS', '天气时间不是 Unix 秒，无法确认更新时间。');
    var observedAt = unixMS(current.time);
    if (observedAt === null || observedAt > fetchedAt + FUTURE_ALLOWANCE_MS) fail('TIME', '天气观测时间无效，无法确认数据时效。');
    if (fetchedAt - observedAt > MAX_CACHE_AGE_MS) fail('STALE', '天气服务返回了超过 6 小时的数据，请稍后重试。');
    var condition = mapCondition(current.weather_code, current.is_day);
    if (current.weather_code != null && units.weather_code !== 'wmo code') fail('UNITS', '天气代码单位无效。');
    var weather = {
      cityKey: city.key, temperature: field(current, units, 'temperature_2m', '°C', -150, 100, warnings),
      feelsLike: field(current, units, 'apparent_temperature', '°C', -180, 150, warnings),
      humidity: field(current, units, 'relative_humidity_2m', '%', 0, 100, warnings),
      windSpeed: field(current, units, 'wind_speed_10m', 'km/h', 0, 600, warnings),
      windDirection: field(current, units, 'wind_direction_10m', '°', 0, 360, warnings),
      precipitation: field(current, units, 'precipitation', 'mm', 0, 10000, warnings),
      cloudCover: field(current, units, 'cloud_cover', '%', 0, 100, warnings),
      pressure: field(current, units, 'surface_pressure', 'hPa', 0, 1500, warnings),
      code: condition.code, isDay: condition.isDay, condition: condition,
      high: null, low: null, sunrise: null, sunset: null,
      observedAt: observedAt, fetchedAt: fetchedAt, timezone: payload.timezone,
      utcOffsetSeconds: payload.utc_offset_seconds, dailyDate: dateKey(fetchedAt, payload.timezone),
      units: { temperature: '°C', windSpeed: 'km/h', humidity: '%', precipitation: 'mm', pressure: 'hPa' }, missing: warnings
    };
    var daily = payload.daily, dailyUnits = payload.daily_units;
    if (object(daily) && Array.isArray(daily.time)) {
      if (!object(dailyUnits) || dailyUnits.time !== 'unixtime') fail('UNITS', '今日预报时间单位无效。');
      var index = daily.time.findIndex(function (time) { return dateKey(unixMS(time), payload.timezone) === weather.dailyDate; });
      if (index >= 0) {
        var day = {};
        ['temperature_2m_max', 'temperature_2m_min', 'sunrise', 'sunset'].forEach(function (key) {
          day[key] = Array.isArray(daily[key]) ? daily[key][index] : null;
        });
        weather.high = field(day, dailyUnits, 'temperature_2m_max', '°C', -150, 100, warnings);
        weather.low = field(day, dailyUnits, 'temperature_2m_min', '°C', -150, 100, warnings);
        ['sunrise', 'sunset'].forEach(function (key) {
          if (day[key] != null && dailyUnits[key] !== 'unixtime') fail('UNITS', '日出日落时间单位无效。');
          var instant = unixMS(day[key]);
          weather[key] = instant !== null && dateKey(instant, payload.timezone) === weather.dailyDate ? instant : null;
          if (weather[key] === null) warnings.push(key);
        });
        if (weather.high !== null && weather.low !== null && weather.high < weather.low) {
          weather.high = null; weather.low = null; warnings.push('daily_range');
        }
      } else warnings.push('daily_date');
    } else warnings.push('daily');
    weather.rainForecast = normalizeRainForecast(payload, city.key, fetchedAt);
    if (!condition.known) warnings.push('weather_code');
    if (condition.isDay === null) warnings.push('is_day');
    return weather;
  }
  function parseResponse(response) {
    if (!object(response) || !Number.isInteger(response.status) || typeof response.body !== 'string') fail('RESPONSE', '宿主没有返回有效的 HTTP 状态和正文。');
    var payload;
    try { payload = JSON.parse(response.body); } catch (_) {
      if (response.status < 200 || response.status >= 300) fail('HTTP', '天气服务请求失败（HTTP ' + response.status + '）。', response.status);
      fail('FORMAT', '天气服务返回的正文不是有效 JSON。');
    }
    if (response.status < 200 || response.status >= 300) {
      fail('HTTP', '天气服务请求失败（HTTP ' + response.status + '）' + (object(payload) && text(payload.reason, 180) ? '：' + text(payload.reason, 180) : '。'), response.status);
    }
    if (!object(payload)) fail('FORMAT', '天气服务返回的数据格式无效。');
    if (payload.error === true) fail('API', text(payload.reason, 220) || '天气服务拒绝了请求。');
    return payload;
  }
  async function searchCities(query, request, options) {
    if (typeof request !== 'function') fail('HOST', '宿主网络能力不可用。');
    return normalizeGeocoding(parseResponse(await request(buildSearchURL(query), options || {})));
  }
  async function fetchWeather(city, request, options) {
    options = options || {};
    if (typeof request !== 'function') fail('HOST', '宿主网络能力不可用。');
    var payload = parseResponse(await request(buildWeatherURL(city), { requestID: options.requestID }));
    return normalizeForecast(payload, city, typeof options.now === 'function' ? options.now() : Date.now());
  }
  function makeCache(city, weather) {
    city = normalizeCity(city);
    if (!object(weather) || weather.cityKey !== city.key || epochMS(weather.fetchedAt) === null || epochMS(weather.observedAt) === null) fail('CACHE', '天气与所选城市不一致，未保存。');
    return { version: 1, city: city, current: clone(weather), fetchedAt: weather.fetchedAt,
      observedAt: weather.observedAt, expiresAt: weather.fetchedAt + TTL_MS };
  }
  function readCache(value, now) {
    var empty = { city: null, weather: null, stale: true, fetchedAt: null, expiresAt: null, error: null };
    if (epochMS(now) === null) return Object.assign(empty, { error: '本机时间无效，无法确认天气缓存时效。' });
    if (value == null) return empty;
    if (!object(value) || value.version !== 1) return Object.assign(empty, { error: '已保存的天气格式无效，请重新搜索城市。' });
    var city;
    try { city = normalizeCity(value.city); } catch (_) { return Object.assign(empty, { error: '已保存的城市无效，请重新搜索。' }); }
    var base = Object.assign(empty, { city: city }), current = value.current;
    if (!object(current) || current.cityKey !== city.key || epochMS(value.fetchedAt) === null || epochMS(value.observedAt) === null ||
      current.fetchedAt !== value.fetchedAt || current.observedAt !== value.observedAt ||
      value.fetchedAt > now + FUTURE_ALLOWANCE_MS || value.observedAt > now + FUTURE_ALLOWANCE_MS ||
      !validZone(current.timezone) || !Number.isInteger(current.utcOffsetSeconds) || finite(current.utcOffsetSeconds, -50400, 50400) === null ||
      !object(current.units) || current.units.temperature !== '°C' || current.units.windSpeed !== 'km/h' ||
      current.units.humidity !== '%' || current.units.precipitation !== 'mm' || current.units.pressure !== 'hPa') {
      return Object.assign(base, { error: '天气缓存的城市、时间或单位不一致，请重新更新。' });
    }
    var age = now - Math.min(value.fetchedAt, value.observedAt);
    base.fetchedAt = value.fetchedAt; base.expiresAt = value.fetchedAt + TTL_MS; base.stale = age >= TTL_MS;
    if (age > MAX_CACHE_AGE_MS) return base;
    var weather = clone(current), condition = mapCondition(current.code, current.isDay);
    weather.rainForecast = validateRainForecast(current.rainForecast, current);
    weather.code = condition.code; weather.isDay = condition.isDay; weather.condition = condition;
    var bounds = { temperature: [-150, 100], feelsLike: [-180, 150], humidity: [0, 100], windSpeed: [0, 600],
      windDirection: [0, 360], precipitation: [0, 10000], cloudCover: [0, 100], pressure: [0, 1500], high: [-150, 100], low: [-150, 100] };
    Object.keys(bounds).forEach(function (key) { weather[key] = finite(current[key], bounds[key][0], bounds[key][1]); });
    ['sunrise', 'sunset'].forEach(function (key) {
      var instant = epochMS(current[key]);
      weather[key] = instant !== null && dateKey(instant, current.timezone) === current.dailyDate ? instant : null;
    });
    if (weather.high !== null && weather.low !== null && weather.high < weather.low) { weather.high = null; weather.low = null; }
    if (current.dailyDate !== dateKey(now, current.timezone)) {
      weather.high = null; weather.low = null; weather.sunrise = null; weather.sunset = null;
    }
    base.weather = weather;
    return base;
  }

  function normalizePreferences(value) {
    value = object(value) ? value : {};
    return { version: 1, summaryEnabled: value.summaryEnabled === true,
      rainChannel: value.rainChannel === 'system' || value.rainChannel === 'island' ? value.rainChannel : 'off' };
  }
  function validateRainForecast(value, weather) {
    if (!object(value) || value.cityKey !== weather.cityKey || value.fetchedAt !== weather.fetchedAt ||
        value.timezone !== weather.timezone || !Array.isArray(value.slots) || value.slots.length > 6) return null;
    var slots = [], previous = 0;
    for (var i = 0; i < value.slots.length; i++) {
      var slot = value.slots[i];
      if (!object(slot) || epochMS(slot.at) === null || slot.at <= previous ||
          slot.at < weather.fetchedAt - 3600000 || slot.at > weather.fetchedAt + 21600000 ||
          finite(slot.probability, 0, 100) === null || finite(slot.rainMm, 0, 1000) === null || finite(slot.showersMm, 0, 1000) === null) return null;
      previous = slot.at;
      slots.push({ at: slot.at, probability: slot.probability, rainMm: slot.rainMm, showersMm: slot.showersMm });
    }
    return { cityKey: value.cityKey, fetchedAt: value.fetchedAt, timezone: value.timezone, slots: slots };
  }
  function normalizeRainForecast(payload, cityKey, fetchedAt) {
    var hourly = payload.hourly, units = payload.hourly_units;
    if (!object(hourly) || !object(units) || units.time !== 'unixtime' || units.precipitation_probability !== '%' ||
        units.rain !== 'mm' || units.showers !== 'mm' || !Array.isArray(hourly.time) || hourly.time.length > 72 ||
        !['precipitation_probability', 'rain', 'showers'].every(function (key) { return Array.isArray(hourly[key]) && hourly[key].length === hourly.time.length; })) return null;
    var slots = [], previous = 0;
    for (var i = 0; i < hourly.time.length; i++) {
      var at = unixMS(hourly.time[i]);
      if (at === null || at <= previous) return null;
      previous = at;
      if (at < fetchedAt - 3600000 || at > fetchedAt + 21600000) continue;
      var probability = finite(hourly.precipitation_probability[i], 0, 100), rain = finite(hourly.rain[i], 0, 1000), showers = finite(hourly.showers[i], 0, 1000);
      if (probability === null || rain === null || showers === null) return null;
      if (slots.length < 6) slots.push({ at: at, probability: probability, rainMm: rain, showersMm: showers });
    }
    return { cityKey: cityKey, fetchedAt: fetchedAt, timezone: payload.timezone, slots: slots };
  }
  function selectWeatherSource(appState, background, now) {
    appState = object(appState) ? appState : {};
    var selected = readCache(appState.weather, now); selected.origin = 'cache';
    var job = background && background.jobs && background.jobs.weather;
    if (!selected.city || !object(job) || job.key !== selected.city.key || epochMS(job.fetchedAt) === null ||
        job.fetchedAt > now + FUTURE_ALLOWANCE_MS || now - job.fetchedAt >= TTL_MS || !object(job.response)) return selected;
    try {
      var payload = parseResponse(job.response), current = normalizeForecast(payload, selected.city, job.fetchedAt);
      var candidate = readCache(makeCache(selected.city, current), now);
      if (candidate.weather && !candidate.stale && (!selected.weather ||
          candidate.fetchedAt >= selected.fetchedAt && candidate.weather.observedAt >= selected.weather.observedAt)) {
        candidate.origin = 'background'; return candidate;
      }
    } catch (_) { /* Failed or malformed background data never erase a valid cache. */ }
    return selected;
  }
  function rainCandidate(weather, now) {
    if (!object(weather) || epochMS(now) === null || epochMS(weather.fetchedAt) === null || epochMS(weather.observedAt) === null ||
        now - Math.min(weather.fetchedAt, weather.observedAt) >= TTL_MS ||
        weather.fetchedAt > now || weather.observedAt > now) return null;
    var rain = validateRainForecast(weather.rainForecast, weather);
    if (!rain) return null;
    var slot = rain.slots.find(function (value) { return value.at > now && value.at <= now + 3600000 && value.probability >= 50 && value.rainMm + value.showersMm >= 0.1; });
    return slot ? { at: slot.at, probability: slot.probability } : null;
  }
  function planRainReminder(city, weather, preferences, ledger, now, authorization) {
    preferences = normalizePreferences(preferences);
    var empty = { reminder: null, reason: 'off' };
    if (preferences.rainChannel === 'off') return empty;
    if (!city || !weather || weather.cityKey !== city.key) return { reminder: null, reason: 'city' };
    var candidate = rainCandidate(weather, now);
    if (!candidate) return { reminder: null, reason: 'forecast' };
    var local = formatLocalTime(now, weather), hour = Number(local.slice(0, 2));
    if (local === '--' || !Number.isFinite(hour) || hour >= 22 || hour < 8) return { reminder: null, reason: 'quiet' };
    if (preferences.rainChannel === 'system' && authorization !== 'authorized') return { reminder: null, reason: 'authorization' };
    var eventId = 'weather-rain-' + city.key.replace(/[^A-Za-z0-9_.-]/g, '_') + '-' + candidate.at;
    if (eventId.length > 120) return { reminder: null, reason: 'identity' };
    var records = object(ledger) && ledger.version === 1 && Array.isArray(ledger.records) ? ledger.records : [];
    records = records.filter(function (item) { return object(item) && text(item.cityKey, 160) && text(item.eventId, 120) &&
      epochMS(item.at) !== null && item.at <= now + FUTURE_ALLOWANCE_MS && now - item.at <= 7 * 86400000; }).slice(0, 64);
    if (records.some(function (item) { return item.eventId === eventId; })) return { reminder: null, reason: 'seen' };
    if (records.some(function (item) { return item.cityKey === city.key && now - item.at < 3 * 3600000; })) return { reminder: null, reason: 'cooldown' };
    if (records.length >= 64) return { reminder: null, reason: 'ledger-full' };
    records.push({ cityKey: city.key, eventId: eventId, at: now, channel: preferences.rainChannel });
    return { reminder: { id: eventId, channel: preferences.rainChannel, city: city.name, body: '未来一小时可能降雨' },
      ledger: { version: 1, records: records }, reason: 'eligible' };
  }

  function createWeatherController(client, options) {
    options = options || {};
    var onChange = typeof options.onChange === 'function' ? options.onChange : function () {};
    var now = typeof options.now === 'function' ? options.now : Date.now;
    var later = options.setTimeout || setTimeout, clearLater = options.clearTimeout || clearTimeout;
    var request = options.request || (client && client.network && typeof client.network.fetch === 'function' ? function (url, meta) {
      return client.network.fetch({ url: url, requestID: meta.requestID, timeoutSeconds: 20 });
    } : null);
    var cancel = options.cancel || (client && client.network && typeof client.network.cancel === 'function' ? function (id) { return client.network.cancel({ id: id }); } : null);
    var readState = options.readState || (client && client.state && typeof client.state.get === 'function' ? function () { return client.state.get(); } : null);
    var writeState = options.writeState || (client && client.state && typeof client.state.set === 'function' ? function (value) { return client.state.set(value); } : null);
    var locate = options.locate || (client && client.location && typeof client.location.current === 'function' ? function () { return client.location.current(); } : null);
    var state = { ready: false, city: null, weather: null, loading: false, pendingCity: null, error: null, storageError: null,
      preferences: normalizePreferences(), settingsLoading: false, settingsError: null, backgroundError: null, backgroundJob: null, notificationAuthorization: 'notDetermined', draftError: null,
      locationLoading: false, search: { query: '', loading: false, results: [], error: null },
      stale: true, fetchedAt: null, expiresAt: null, visible: true };
    var disposed = false, initTask = null, nextID = 0, weatherIntent = 0, searchIntent = 0;
    var weatherRequest = null, searchRequest = null, searchTimer = null, searchResolve = null, refreshTimer = null;
    var settingsIntent = 0, settingsCommitCount = 0, draftIntent = 0, backgroundTask = Promise.resolve(), savedEnvelope = null;
    var saveQueue = Promise.resolve(), weatherTask = Promise.resolve(null), nextRefreshAt = null, refreshFailed = false, commitCount = 0;
    function snapshot() { return clone(state); }
    function publish() {
      if (!disposed) {
        try { onChange(snapshot()); } catch (error) {
          if (typeof console === 'object' && typeof console.error === 'function') console.error('Weather view update failed', error);
        }
      }
    }
    function cancelID(id) { if (id && cancel) { try { Promise.resolve(cancel(id)).catch(function () {}); } catch (_) {} } }
    function clearSearchTimer() {
      if (searchTimer !== null) clearLater(searchTimer);
      searchTimer = null;
      if (searchResolve) searchResolve([]);
      searchResolve = null;
    }
    function clearRefreshTimer() { if (refreshTimer !== null) clearLater(refreshTimer); refreshTimer = null; }
    function updateFreshness() {
      if (state.fetchedAt !== null && state.weather) {
        var age = now() - Math.min(state.fetchedAt, state.weather.observedAt);
        state.stale = age >= TTL_MS || refreshFailed;
        if (age > MAX_CACHE_AGE_MS) state.weather = null;
        else if (state.weather.dailyDate !== dateKey(now(), state.weather.timezone)) {
          state.weather.high = null; state.weather.low = null; state.weather.sunrise = null; state.weather.sunset = null;
        }
      } else state.stale = true;
    }
    function scheduleRefresh() {
      clearRefreshTimer();
      if (disposed || !state.visible || !state.ready || !state.city || state.loading) return;
      var due = nextRefreshAt || (state.expiresAt === null ? now() + TTL_MS : state.expiresAt);
      refreshTimer = later(function () { refreshTimer = null; updateFreshness(); publish(); refresh(); }, Math.max(1000, due - now()));
    }
    function applyCache(envelope) {
      savedEnvelope = envelope;
      var decoded = readCache(envelope, now());
      state.city = decoded.city; state.weather = decoded.weather; state.fetchedAt = decoded.fetchedAt;
      state.expiresAt = decoded.expiresAt; state.stale = decoded.stale;
    }
    function active(intent) { return !disposed && state.visible && intent === weatherIntent; }
    function save(envelope, intent) {
      var task = saveQueue.then(async function () {
        if (!active(intent)) return false;
        if (!readState || !writeState) fail('STORAGE', '宿主保存能力不可用，城市尚未保存。');
        var existing = await readState();
        if (!active(intent)) return false;
        if (!object(existing)) fail('STORAGE', '已保存的数据格式无效，未覆盖原数据。');
        var previous = object(existing.weather) ? existing.weather : {};
        await writeState(Object.assign({}, existing, { weather: Object.assign({}, previous, envelope) }));
        ++commitCount;
        // A committed write is authoritative. A newer selection waits for this barrier.
        if (!disposed) { refreshFailed = false; applyCache(envelope); state.storageError = null; publish(); }
        return true;
      });
      saveQueue = task.catch(function () {});
      return task;
    }
    function beginWeather(target) {
      if (disposed || !state.visible) return Promise.resolve(snapshot());
      var city;
      try { city = normalizeCity(target); } catch (error) { state.error = errorText(error); publish(); return Promise.resolve(snapshot()); }
      var intent = ++weatherIntent;
      cancelID(weatherRequest); weatherRequest = null; clearRefreshTimer();
      state.loading = true; state.locationLoading = false; state.pendingCity = city;
      state.error = null; state.storageError = null; publish();
      var task = (async function () {
        await saveQueue;
        if (!active(intent)) return snapshot();
        var requestID = 'weather_current_' + (++nextID), saving = false;
        weatherRequest = requestID;
        try {
          var weather = await fetchWeather(city, request, { requestID: requestID, now: now });
          if (!active(intent)) return snapshot();
          weatherRequest = null; saving = true;
          var committed = await save(makeCache(city, weather), intent);
          if (!active(intent)) return snapshot();
          state.loading = false; state.pendingCity = null; nextRefreshAt = null;
          if (committed) state.error = null;
          updateFreshness(); publish(); scheduleRefresh(); reconcileBackground();
        } catch (error) {
          if (!active(intent)) return snapshot();
          weatherRequest = null; state.loading = false; state.pendingCity = null;
          if (saving) state.storageError = '保存失败，城市尚未切换：' + errorText(error);
          else state.error = errorText(error);
          if (state.city && state.city.key === city.key) refreshFailed = true;
          updateFreshness(); nextRefreshAt = now() + TTL_MS; publish(); scheduleRefresh();
        }
        return snapshot();
      })();
      weatherTask = task;
      return task;
    }
    function reconcileBackground() {
      var task = backgroundTask.catch(function () {}).then(async function () {
        if (disposed) return snapshot();
        var api = client && client.background, preferences = state.preferences;
        var needed = preferences.summaryEnabled || preferences.rainChannel !== 'off';
        if (!api || typeof api.configure !== 'function' || typeof api.remove !== 'function') {
          if (needed) { state.backgroundError = '当前宿主不支持后台天气检查，请更新宿主后重试。'; publish(); }
          else { state.backgroundError = null; state.backgroundJob = null; }
          return snapshot();
        }
        try {
          if (needed && state.city) {
            var key = state.city.key;
            var job = await api.configure({ id: 'weather', key: key, intervalSeconds: 1800, request: { url: buildWeatherURL(state.city), method: 'GET' } });
            if (!disposed && state.city && state.city.key === key) state.backgroundJob = job;
          } else {
            await api.remove({ id: 'weather' });
            if (!disposed) state.backgroundJob = null;
          }
          if (!disposed) { state.backgroundError = null; publish(); }
        } catch (error) { if (!disposed) { state.backgroundError = '后台检查未配置成功：' + errorText(error); publish(); } }
        return snapshot();
      });
      backgroundTask = task;
      return task;
    }
    function updatePreferences(patch) {
      if (disposed || !object(patch) || Object.keys(patch).some(function (key) { return key !== 'summaryEnabled' && key !== 'rainChannel'; }) ||
          patch.summaryEnabled !== undefined && typeof patch.summaryEnabled !== 'boolean' ||
          patch.rainChannel !== undefined && ['off', 'system', 'island'].indexOf(patch.rainChannel) < 0) return Promise.reject(new WeatherError('SETTINGS', '显示与提醒设置无效。'));
      var intent = ++settingsIntent;
      state.settingsLoading = true; state.settingsError = null; publish();
      var task = saveQueue.then(async function () {
        if (disposed) return snapshot();
        if (!readState || !writeState) fail('STORAGE', '宿主保存能力不可用，设置未保存。');
        var existing = await readState();
        if (!object(existing)) fail('STORAGE', '已保存的数据格式无效，未覆盖原数据。');
        if (disposed) return snapshot();
        var next = normalizePreferences(Object.assign({}, normalizePreferences(existing.weatherPreferences), patch));
        await writeState(Object.assign({}, existing, { weatherPreferences: Object.assign({}, object(existing.weatherPreferences) ? existing.weatherPreferences : {}, next) }));
        ++settingsCommitCount;
        if (!disposed) { state.preferences = next; state.settingsError = null; publish(); }
        return snapshot();
      });
      saveQueue = task.catch(function () {});
      return task.then(async function () { if (!disposed) await reconcileBackground(); return snapshot(); }).catch(function (error) {
        if (!disposed) { state.settingsError = '设置未保存：' + errorText(error); publish(); } return snapshot();
      }).finally(function () { if (!disposed && intent === settingsIntent) { state.settingsLoading = false; publish(); } });
    }
    async function notificationStatus(authorize) {
      if (disposed) return snapshot();
      var api = client && client.notifications;
      try {
        if (!api || typeof api[authorize ? 'authorize' : 'status'] !== 'function') fail('NOTIFICATIONS', '当前宿主不支持天气通知。');
        var result = await api[authorize ? 'authorize' : 'status']();
        if (!result || ['authorized', 'denied', 'notDetermined'].indexOf(result.authorization) < 0) fail('NOTIFICATIONS', '系统通知状态无法确认。');
        if (!disposed) { state.notificationAuthorization = result.authorization; state.settingsError = null; publish(); }
      } catch (error) { if (!disposed) { state.settingsError = errorText(error); publish(); } }
      return snapshot();
    }
    async function loadBackground() {
      var api = client && client.background;
      if (disposed || !api || typeof api.status !== 'function') return snapshot();
      var key = state.city && state.city.key;
      try {
        var job = await api.status({ id: 'weather' });
        if (disposed || !key || !state.city || state.city.key !== key || !object(job) || job.key !== key) return snapshot();
        state.backgroundJob = job;
        var current = state.weather && state.weather.cityKey === key ? makeCache(state.city, state.weather) : savedEnvelope;
        var selected = selectWeatherSource({ weather: current }, { jobs: { weather: job } }, now());
        if (selected.origin === 'background' && selected.weather) {
          state.weather = selected.weather; state.fetchedAt = selected.fetchedAt; state.expiresAt = selected.expiresAt; state.stale = selected.stale;
          refreshFailed = false; nextRefreshAt = null; publish(); scheduleRefresh();
        }
      } catch (_) { /* Status is a cached read. Failure must not erase foreground data. */ }
      return snapshot();
    }
    function persistDraft(query) {
      var intent = ++draftIntent;
      var task = saveQueue.then(async function () {
        if (disposed || intent !== draftIntent || !readState || !writeState) return;
        var existing = await readState();
        if (disposed || intent !== draftIntent) return;
        if (!object(existing)) fail('STORAGE', '已保存的数据格式无效，搜索草稿未保存。');
        await writeState(Object.assign({}, existing, { weatherSearchDraft: query.slice(0, 80) }));
        if (!disposed && intent === draftIntent) { state.draftError = null; publish(); }
      });
      saveQueue = task.catch(function (error) {
        if (!disposed && intent === draftIntent) { state.draftError = '搜索内容未保存：' + errorText(error); publish(); }
      });
    }
    function cancelLocation() {
      if (!state.locationLoading && !state.pendingCity) return;
      ++weatherIntent; cancelID(weatherRequest); weatherRequest = null;
      state.loading = false; state.locationLoading = false; state.pendingCity = null; publish(); scheduleRefresh();
    }
    function useCurrentLocation() {
      if (disposed || !state.visible) return Promise.resolve(snapshot());
      var intent = ++weatherIntent;
      cancelID(weatherRequest); weatherRequest = null; clearRefreshTimer();
      state.loading = true; state.locationLoading = true; state.pendingCity = null;
      state.error = null; state.storageError = null; publish();
      var task = (async function () {
        await saveQueue;
        if (!active(intent)) return snapshot();
        try {
          if (!locate) fail('LOCATION', '此宿主没有定位能力，请搜索城市。');
          var location = await locate();
          if (!active(intent)) return snapshot();
          var city = normalizeLocation(location, now());
          state.locationLoading = false;
          return beginWeather(city);
        } catch (error) {
          if (!active(intent)) return snapshot();
          state.loading = false; state.locationLoading = false; state.error = errorText(error);
          updateFreshness(); publish(); scheduleRefresh();
          return snapshot();
        }
      })();
      weatherTask = task;
      return task;
    }
    async function init() {
      if (initTask) return initTask;
      initTask = (async function () {
        try {
          if (!readState) fail('STORAGE', '宿主保存能力不可用。');
          var existing = await readState();
          if (disposed) return snapshot();
          if (!object(existing)) fail('STORAGE', '已保存的数据格式无效。');
          if (settingsCommitCount === 0) state.preferences = normalizePreferences(existing.weatherPreferences);
          if (searchIntent === 0 && typeof existing.weatherSearchDraft === 'string') state.search.query = existing.weatherSearchDraft.slice(0, 80);
          if (commitCount === 0) {
            var cached = readCache(existing.weather, now());
            applyCache(existing.weather); if (!state.error) state.error = cached.error;
          }
        } catch (error) { if (!disposed) state.storageError = '读取已保存天气失败：' + errorText(error); }
        if (disposed) return snapshot();
        state.ready = true; publish();
        await loadBackground();
        if (disposed) return snapshot();
        reconcileBackground();
        if (state.visible && state.city && (state.stale || !state.weather)) return refresh();
        scheduleRefresh();
        return snapshot();
      })();
      return initTask;
    }
    function search(query, searchOptions) {
      searchOptions = searchOptions || {};
      if (disposed) return Promise.resolve([]);
      clearSearchTimer(); cancelID(searchRequest); searchRequest = null;
      var intent = ++searchIntent, name = typeof query === 'string' ? query : '';
      state.search = { query: name, loading: false, results: [], error: null };
      persistDraft(name);
      if (!name.trim()) { publish(); return Promise.resolve([]); }
      try { buildSearchURL(name); } catch (error) { state.search.error = errorText(error); publish(); return Promise.resolve([]); }
      if (!state.visible) { publish(); return Promise.resolve([]); }
      state.search.loading = true; publish();
      function run() {
        var id = 'weather_search_' + (++nextID); searchRequest = id;
        return searchCities(name, request, { requestID: id }).then(function (cities) {
          if (!disposed && state.visible && intent === searchIntent) {
            searchRequest = null; state.search.loading = false; state.search.results = cities; publish();
          }
          return !disposed && state.visible && intent === searchIntent ? cities : [];
        }).catch(function (error) {
          if (!disposed && state.visible && intent === searchIntent) {
            searchRequest = null; state.search.loading = false; state.search.error = errorText(error); publish();
          }
          return [];
        });
      }
      if (searchOptions.immediate) return run();
      return new Promise(function (resolve) {
        searchResolve = resolve;
        searchTimer = later(function () { searchTimer = null; searchResolve = null; run().then(resolve); }, 300);
      });
    }
    function refresh() {
      if (disposed || !state.visible || !state.city) return Promise.resolve(snapshot());
      if (state.loading) return weatherTask;
      return beginWeather(state.city);
    }
    function setVisible(visible) {
      if (disposed || state.visible === Boolean(visible)) return;
      state.visible = Boolean(visible);
      if (!state.visible) {
        ++weatherIntent; ++searchIntent; clearSearchTimer(); clearRefreshTimer();
        cancelID(weatherRequest); cancelID(searchRequest); weatherRequest = null; searchRequest = null;
        state.loading = false; state.locationLoading = false; state.pendingCity = null; state.search.loading = false;
      }
      updateFreshness(); publish();
      if (state.visible && state.ready && state.city) {
        if (state.stale || !state.weather) refresh(); else scheduleRefresh();
      }
    }
    function dispose() {
      if (disposed) return;
      disposed = true; ++weatherIntent; ++searchIntent;
      clearSearchTimer(); clearRefreshTimer(); cancelID(weatherRequest); cancelID(searchRequest);
      weatherRequest = null; searchRequest = null;
    }
    return Object.freeze({ init: init, search: search, selectCity: beginWeather, useCurrentLocation: useCurrentLocation, refresh: refresh,
      updatePreferences: updatePreferences, reconcileBackground: reconcileBackground, notificationStatus: function () { return notificationStatus(false); },
      authorizeNotifications: function () { return notificationStatus(true); }, loadBackground: loadBackground, cancelLocation: cancelLocation,
      setVisible: setVisible, dispose: dispose, getSnapshot: snapshot });
  }
  return Object.freeze({ TTL_MS: TTL_MS, MAX_CACHE_AGE_MS: MAX_CACHE_AGE_MS, ATTRIBUTION: ATTRIBUTION,
    weatherCodes: CODES, WeatherError: WeatherError, mapCondition: mapCondition, normalizeCity: normalizeCity,
    normalizeGeocoding: normalizeGeocoding, normalizeLocation: normalizeLocation, normalizeForecast: normalizeForecast, buildSearchURL: buildSearchURL,
    buildWeatherURL: buildWeatherURL, parseResponse: parseResponse, searchCities: searchCities, fetchWeather: fetchWeather,
    makeCache: makeCache, readCache: readCache, normalizePreferences: normalizePreferences, normalizeRainForecast: normalizeRainForecast,
    selectWeatherSource: selectWeatherSource, rainCandidate: rainCandidate, planRainReminder: planRainReminder, formatLocalTime: formatLocalTime, formatLocalDate: dateKey,
    createWeatherController: createWeatherController });
});
