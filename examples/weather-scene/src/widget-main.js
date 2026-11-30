// Native card, summary and background reminders share the exact Web domain parser.
const WEATHER_WIDGET = (() => {
  const core = WeatherCore;
  const icons = {
    'clear-day':'sun.max.fill', 'clear-night':'moon.stars.fill',
    'mostly-clear-day':'sun.max.fill', 'mostly-clear-night':'moon.stars.fill',
    'partly-cloudy-day':'cloud.sun.fill', 'partly-cloudy-night':'cloud.moon.fill',
    'overcast-day':'cloud.fill', 'overcast-night':'cloud.fill',
    drizzle:'cloud.drizzle.fill', rain:'cloud.rain.fill', snow:'cloud.snow.fill', snowflake:'snowflake',
    thunderstorms:'cloud.bolt.rain.fill', 'thunderstorms-hail':'cloud.bolt.rain.fill',
    'fog-day':'cloud.fog.fill', 'fog-night':'cloud.fog.fill'
  };
  const finite = value => typeof value === 'number' && Number.isFinite(value);
  const text = (value, limit) => Array.from(typeof value === 'string' ? value.replace(/[\u0000-\u001f\u007f]/g,' ').trim() : '').slice(0,limit).join('');
  const number = (value, suffix = '') => finite(value) ? String(Math.round(value)) + suffix : '—';
  const actions = [{id:'open',title:'打开天气',usesCachedData:true},{id:'source',title:'Open-Meteo 数据来源',usesCachedData:true}];
  function selection(c) {
    return core.selectWeatherSource(c.application && c.application.state, c.application && c.application.background, Date.parse(c.now));
  }
  function render(c) {
    const appState = c.application && c.application.state;
    const now = Date.parse(c.now), selected = selection(c), city = selected.city, weather = selected.weather;
    const base = {title:'天色',value:appState ? '选择城市' : '打开天气',subtitle:'选择一座城市，查看当地天气。',symbol:'cloud',primaryAction:'open',actions};
    if (!city) return base;
    const condition = weather && weather.condition;
    const symbol = weather ? icons[condition.key] || 'questionmark.circle' : 'arrow.clockwise';
    const view = {...base,title:text(city.name,60),compactTitle:text(city.name,20),
      value:weather ? number(weather.temperature,'°') : '待更新',symbol,
      subtitle:weather ? condition.label + (selected.stale ? ' · 缓存待更新' : ' · 当地天气') : '缓存已过期 · 打开刷新',
      details:[
        {label:'城市',value:text(city.label || city.name,500)},
        {label:'天气',value:weather ? condition.label : '待更新'},
        {label:'温度',value:weather ? number(weather.temperature,' ℃') : '—'},
        {label:'今日范围',value:weather && (finite(weather.low) || finite(weather.high)) ? number(weather.low,'°')+' / '+number(weather.high,'°') : '—'},
        {label:'体感',value:weather ? number(weather.feelsLike,' ℃') : '—'},
        {label:'湿度',value:weather ? number(weather.humidity,'%') : '—'},
        {label:'风速',value:weather ? number(weather.windSpeed,' km/h') : '—'},
        {label:'来源',value:'Open-Meteo · CC BY 4.0；地名来自 GeoNames。'}
      ]};
    if (!weather || selected.stale || !finite(now) || weather.fetchedAt > now || weather.observedAt > now) return view;
    const validUntil = Math.min(weather.fetchedAt,weather.observedAt) + core.TTL_MS;
    if (!finite(validUntil) || validUntil <= now) return view;
    const preferences = core.normalizePreferences(appState && appState.weatherPreferences);
    const marker = c.state && c.state.weatherRainAttention;
    const attention = preferences.rainChannel === 'island' && marker && marker.cityKey === city.key &&
      finite(marker.createdAt) && marker.createdAt <= now && now-marker.createdAt < 6000 &&
      typeof marker.id === 'string' && /^weather-rain-[A-Za-z0-9_.-]+$/.test(marker.id) ? {
        key:marker.id,reason:'information',title:text(city.name,20),value:'未来一小时可能降雨',icon:'umbrella.fill'
      } : null;
    if (preferences.summaryEnabled && finite(weather.temperature) || attention) {
      view.activity = {id:'weather-summary',runId:'city-'+city.key.replace(/[^A-Za-z0-9_.-]/g,'_'),template:'summary',state:'active',
        title:finite(weather.temperature) ? number(weather.temperature,'°') : text(condition.label,40),value:text(city.name,20),icon:symbol,
        summaryVisible:preferences.summaryEnabled && finite(weather.temperature),validUntil:new Date(validUntil).toISOString(),open:{container:'popover'}};
      if (attention) view.activity.attention = attention;
    }
    return view;
  }
  function onEvent(event,c) {
    if (!event || event.origin !== 'applicationBackground' || event.id !== 'background.updated' || event.source !== 'weather') return {};
    let value; try { value = JSON.parse(event.value); } catch (_) { return {}; }
    const selected = selection(c), job = c.application && c.application.background && c.application.background.jobs && c.application.background.jobs.weather;
    if (!selected.city || !selected.weather || selected.origin !== 'background' || !job || job.id !== 'weather' || job.lastError ||
      !value || value.id !== 'weather' || value.key !== selected.city.key || job.key !== selected.city.key) return {};
    const preferences = core.normalizePreferences(c.application.state.weatherPreferences);
    const previous = c.state || {};
    const planned = core.planRainReminder(selected.city,selected.weather,preferences,previous.weatherRainLedger,Date.parse(c.now),c.notifications && c.notifications.authorization);
    if (!planned.reminder) return {};
    const state = {...previous,weatherRainLedger:planned.ledger};
    if (planned.reminder.channel === 'system') {
      return {state,effects:[{type:'notification.post',value:JSON.stringify({id:planned.reminder.id,title:text(selected.city.name,20),body:planned.reminder.body})}]};
    }
    state.weatherRainAttention = {id:planned.reminder.id,cityKey:selected.city.key,createdAt:Date.parse(c.now)};
    return {state};
  }
  return {render,onEvent};
})();
defineWidget({
  render:WEATHER_WIDGET.render,
  onEvent:WEATHER_WIDGET.onEvent,
  onAction(action) {
    if (action === 'open') return {effects:[{type:'surface.open',value:'popover'}]};
    if (action === 'source') return {effects:[{type:'openURL',value:'https://open-meteo.com/'}]};
    return {};
  }
});
