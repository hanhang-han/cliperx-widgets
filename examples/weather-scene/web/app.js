(function (global) {
  'use strict';
  const doc = global.document, core = global.WeatherCore;
  const ids = ['weather-app','weather-canvas','home-view','current-view','empty-view','change-city','city-name','temperature','weather-label','feels','range','low','high','timestamp','refresh','expired-refresh','notice','connection-retry','first-search','first-location','city-view','city-back','city-heading','search-form','query','use-location','results','location-info','cancel-location','search-note','settings-open','settings-view','settings-back','summary-toggle','rain-channel','permission-line','permission-status','request-permission','settings-feedback','source-weather','source-settings'];
  const ui = Object.fromEntries(ids.map(id => [id,doc.getElementById(id)]));
  const finite = value => typeof value === 'number' && Number.isFinite(value);
  const degrees = value => finite(value) ? String(Math.round(value))+'°' : '—';
  const message = error => typeof error === 'string' ? error : error && error.message || '暂时无法完成，请稍后重试。';
  const hide = (id,value) => { ui[id].hidden = Boolean(value); };
  const text = (id,value) => { ui[id].textContent = value || ''; };
  let controller = null, scene = null, sceneKey = '', route = 'home', pageAlive = true, hostVisible = true;
  let generation = 0, flowGeneration = 0, ageTimer = null, localError = null, sourceError = null, resultSignature = '', permissionBusy = false;
  let snapshot = {ready:false,city:null,weather:null,loading:false,locationLoading:false,pendingCity:null,stale:true,fetchedAt:null,search:{query:'',results:[],loading:false,error:null},preferences:{summaryEnabled:false,rainChannel:'off'},notificationAuthorization:'notDetermined'};
  const subscriptions = [];
  const media = global.matchMedia ? global.matchMedia('(prefers-reduced-motion: reduce)') : null;
  const active = () => pageAlive && hostVisible && doc.visibilityState !== 'hidden';
  function region(city) {
    return [city.admin1,city.country].filter((part,index,list) => part && part !== city.name && list.indexOf(part) === index).join(' · ');
  }
  function weatherNow() {
    const weather = snapshot.weather;
    return snapshot.city && weather && weather.cityKey === snapshot.city.key && finite(weather.fetchedAt) && finite(weather.observedAt) &&
      Date.now()-Math.min(weather.fetchedAt,weather.observedAt) <= core.MAX_CACHE_AGE_MS ? weather : null;
  }
  function ensureScene() {
    if (scene || !global.WeatherScene) return;
    try { scene = new global.WeatherScene(ui['weather-canvas']); scene.setReducedMotion(Boolean(media && media.matches)); }
    catch (_) { scene = null; }
  }
  function syncScene(weather) {
    ensureScene();
    if (!scene) return;
    const signature = JSON.stringify([weather && weather.cityKey,weather && weather.code,weather && weather.isDay,weather && weather.windSpeed]);
    if (signature !== sceneKey) { sceneKey = signature; scene.setWeather(weather); }
    scene.setActive(active() && route === 'home' && Boolean(weather));
  }
  function render(state) {
    if (state) snapshot = state;
    const weather = core ? weatherNow() : null, city = snapshot.city;
    const stale = Boolean(snapshot.stale || weather && Date.now()-Math.min(weather.fetchedAt,weather.observedAt) >= core.TTL_MS);
    const expired = Boolean(city && !weather), loading = Boolean(snapshot.loading);
    hide('home-view',route !== 'home'); hide('city-view',route !== 'city'); hide('settings-view',route !== 'settings');
    hide('current-view',!city); hide('empty-view',Boolean(city));
    ui['weather-app'].classList.toggle('expired',expired);
    ui['weather-app'].classList.toggle('inactive',!active());
    ui['home-view'].setAttribute('aria-busy',String(loading));
    text('city-name',city && city.name); ui['change-city'].title = city ? city.label : '选择城市';
    text('temperature',weather ? degrees(weather.temperature) : '待更新');
    text('weather-label',weather ? weather.condition.label : loading ? '正在更新天气' : '缓存已超过 6 小时');
    text('feels',weather && finite(weather.feelsLike) ? '体感 '+degrees(weather.feelsLike) : '');
    hide('range',!weather); text('low',weather && degrees(weather.low)); text('high',weather && degrees(weather.high));
    hide('expired-refresh',!expired); hide('refresh',expired);
    const dataTime = core ? core.formatLocalTime(weather ? weather.observedAt : snapshot.fetchedAt,weather || city) : '--';
    text('timestamp',loading && route === 'home' ? '正在更新…' : dataTime === '--' ? '尚未更新' : dataTime+' 数据');
    for (const id of ['refresh','expired-refresh']) ui[id].disabled = !snapshot.ready || !city || loading || !active();
    ui.refresh.classList.toggle('spinning',loading && route === 'home');
    ui.refresh.setAttribute('aria-label',loading ? '正在更新天气' : '刷新天气');
    const error = sourceError || localError || snapshot.storageError || snapshot.error;
    const notice = error || !snapshot.ready ? error || '正在连接…' : weather && stale ? '缓存待更新' : '';
    text('notice',notice); hide('notice',!notice);
    hide('connection-retry',!localError && !(snapshot.storageError && !snapshot.ready));
    for (const id of ['first-search','first-location']) ui[id].disabled = !snapshot.ready || loading || !active();
    renderSearch(); renderSettings(); syncScene(weather);
  }
  function renderSearch() {
    const search = snapshot.search || {query:'',loading:false,results:[]};
    const locating = Boolean(snapshot.locationLoading), results = Array.isArray(search.results) ? search.results : [];
    text('city-heading',locating ? '当前位置' : '选择城市');
    hide('search-form',locating); hide('results',locating); hide('location-info',!locating);
    ui.query.disabled = !snapshot.ready || locating;
    if (ui.query.value !== search.query) ui.query.value = search.query;
    ui['use-location'].disabled = !snapshot.ready || snapshot.loading || !active();
    const error = localError || snapshot.storageError || snapshot.error || snapshot.draftError;
    text('search-note',error); hide('search-note',!error);
    const status = search.loading ? '正在搜索…' : search.error || (search.query.trim() && !results.length ? '未找到城市，换个名称试试。' : '');
    const signature = JSON.stringify([results,search.query,search.loading,search.error,snapshot.loading,snapshot.pendingCity && snapshot.pendingCity.key]);
    if (signature === resultSignature) return;
    resultSignature = signature;
    const focused = doc.activeElement && doc.activeElement.dataset && doc.activeElement.dataset.cityKey;
    const fragment = doc.createDocumentFragment();
    if (status) { const p = doc.createElement('p'); p.className = 'empty-results'; p.textContent = status; fragment.append(p); }
    if (!search.loading && !search.error) for (const city of results) {
      const button = doc.createElement('button'), copy = doc.createElement('span'), title = doc.createElement('span'), detail = doc.createElement('small'), arrow = doc.createElement('em');
      button.type = 'button'; button.className = 'result'; button.dataset.cityKey = city.key; button.disabled = Boolean(snapshot.loading);
      copy.className = 'result-copy'; title.className = 'result-name'; title.textContent = city.name; detail.textContent = region(city);
      arrow.textContent = snapshot.pendingCity && snapshot.pendingCity.key === city.key ? '读取中…' : '›'; arrow.setAttribute('aria-hidden','true');
      button.title = city.label; copy.append(title,detail); button.append(copy,arrow); button.addEventListener('click',() => selectCity(city)); fragment.append(button);
    }
    ui.results.replaceChildren(fragment);
    if (focused && route === 'city' && !snapshot.loading) {
      const replacement = Array.from(ui.results.querySelectorAll('button')).find(button => button.dataset.cityKey === focused);
      if (replacement) replacement.focus();
    }
  }
  function renderSettings() {
    const preferences = snapshot.preferences || {summaryEnabled:false,rainChannel:'off'};
    ui['summary-toggle'].checked = preferences.summaryEnabled; ui['rain-channel'].value = preferences.rainChannel;
    ui['summary-toggle'].disabled = ui['rain-channel'].disabled = !snapshot.ready || snapshot.settingsLoading;
    hide('permission-line',preferences.rainChannel !== 'system');
    const authorization = snapshot.notificationAuthorization;
    text('permission-status',authorization === 'authorized' ? '已允许系统通知' : authorization === 'denied' ? '请在系统设置中允许通知' : '尚未允许通知');
    text('request-permission',authorization === 'denied' ? '重新检查' : '开启系统通知');
    hide('request-permission',authorization === 'authorized'); ui['request-permission'].disabled = permissionBusy || !snapshot.ready;
    const feedback = sourceError || snapshot.settingsError || snapshot.backgroundError || (snapshot.settingsLoading ? '正在保存…' : '');
    text('settings-feedback',feedback); hide('settings-feedback',!feedback);
  }
  function run(method,...args) {
    if (!controller || typeof controller[method] !== 'function') { localError = '请在支持天气组件的灵剪中打开，并启用本实例应用能力。'; render(); return Promise.resolve(null); }
    const token = generation; localError = null;
    try { return Promise.resolve(controller[method](...args)).catch(error => { if (token === generation && pageAlive) { localError = message(error); render(); } return null; }); }
    catch (error) { localError = message(error); render(); return Promise.resolve(null); }
  }
  function navigate(next,focusID) {
    sourceError = null; route = next; render();
    if (focusID && global.requestAnimationFrame) global.requestAnimationFrame(() => { if (route === next && active()) ui[focusID].focus(); });
  }
  async function openSource(url) {
    const token = generation, openedRoute = route;
    sourceError = null; render();
    try {
      const navigation = global.cliperx && global.cliperx.navigation;
      if (!navigation || typeof navigation.openExternal !== 'function') throw new Error('当前宿主尚不支持打开来源，请更新后重试。');
      await navigation.openExternal({url});
    } catch (error) {
      if (token === generation && pageAlive && route === openedRoute) { sourceError = '无法打开来源：'+message(error); render(); }
    }
  }
  function home() { ++flowGeneration; run('cancelLocation'); navigate('home','change-city'); }
  function openCity() { navigate('city','query'); }
  async function selectCity(city) {
    const flow = ++flowGeneration;
    await run('selectCity',city);
    if (flow !== flowGeneration || !controller || !active()) return;
    const state = controller.getSnapshot();
    if (state.city && state.city.key === city.key && !state.loading && !state.error && !state.storageError) navigate('home','change-city');
  }
  async function useLocation() {
    navigate('city'); const flow = ++flowGeneration;
    await run('useCurrentLocation');
    if (flow !== flowGeneration || !controller || !active()) return;
    const state = controller.getSnapshot();
    if (state.city && state.weather && !state.loading && !state.error && !state.storageError) navigate('home','change-city');
  }
  function clearAgeTimer() { if (ageTimer !== null) global.clearTimeout(ageTimer); ageTimer = null; }
  function scheduleAge() {
    clearAgeTimer(); if (!active()) return;
    ageTimer = global.setTimeout(() => { ageTimer = null; if (active()) { render(); scheduleAge(); } },60000);
  }
  function syncActivity() { if (controller) controller.setVisible(active()); if (active()) scheduleAge(); else clearAgeTimer(); render(); }
  function dispose() { ++generation; ++flowGeneration; clearAgeTimer(); if (controller) controller.dispose(); controller = null; if (scene) scene.destroy(); scene = null; sceneKey = ''; }
  function bindHostEvents() {
    if (subscriptions.length || !global.cliperx || typeof global.cliperx.on !== 'function') return;
    subscriptions.push(global.cliperx.on('lifecycle',event => {
      if (event && event.phase === 'hidden') { hostVisible = false; syncActivity(); }
      else if (event && event.phase === 'disposed') { hostVisible = false; dispose(); }
      else if (event && (event.phase === 'shown' || event.phase === 'reload')) { hostVisible = true; if (controller) syncActivity(); else boot(); }
    }));
    subscriptions.push(global.cliperx.on('notifications.opened',() => { if (controller) home(); else route = 'home'; }));
    subscriptions.push(global.cliperx.on('background.updated',() => { if (controller && active()) run('loadBackground'); }));
  }
  async function boot(force) {
    if (!pageAlive) return;
    if (force) dispose();
    if (controller) { syncActivity(); return; }
    bindHostEvents(); ensureScene();
    if (!core || !global.cliperx) { localError = '请在支持 Web 天气组件的灵剪中打开，并启用本实例应用能力。'; render(); return; }
    localError = null; const token = ++generation;
    controller = core.createWeatherController(global.cliperx,{onChange:state => { if (token === generation && pageAlive) render(state); }});
    controller.setVisible(active()); await run('init'); if (token === generation) syncActivity();
  }
  ui['change-city'].addEventListener('click',openCity); ui['first-search'].addEventListener('click',openCity);
  ui['city-back'].addEventListener('click',home);
  ui['first-location'].addEventListener('click',useLocation); ui['use-location'].addEventListener('click',useLocation);
  ui['cancel-location'].addEventListener('click',() => { ++flowGeneration; run('cancelLocation'); if (active()) ui.query.focus(); });
  ui.query.addEventListener('input',() => run('search',ui.query.value));
  ui['search-form'].addEventListener('submit',event => { event.preventDefault(); run('search',ui.query.value,{immediate:true}); });
  ui.refresh.addEventListener('click',() => run('refresh')); ui['expired-refresh'].addEventListener('click',() => run('refresh'));
  ui['connection-retry'].addEventListener('click',() => boot(true));
  ui['settings-open'].addEventListener('click',() => { ++flowGeneration; run('cancelLocation'); navigate('settings','summary-toggle'); if (snapshot.preferences.rainChannel === 'system') run('notificationStatus'); });
  ui['settings-back'].addEventListener('click',() => navigate('city','query'));
  ui['summary-toggle'].addEventListener('change',() => run('updatePreferences',{summaryEnabled:ui['summary-toggle'].checked}));
  ui['rain-channel'].addEventListener('change',async () => { await run('updatePreferences',{rainChannel:ui['rain-channel'].value}); if (snapshot.preferences.rainChannel === 'system') run('notificationStatus'); });
  ui['request-permission'].addEventListener('click',async () => { permissionBusy = true; renderSettings(); await run(snapshot.notificationAuthorization === 'denied' ? 'notificationStatus' : 'authorizeNotifications'); permissionBusy = false; renderSettings(); });
  for (const id of ['source-weather','source-settings']) ui[id].addEventListener('click',event => { event.preventDefault(); return openSource(ui[id].href); });
  doc.addEventListener('keydown',event => {
    // Escape is owned by the host container. Keep search navigation within content.
    if (route !== 'city' || !['ArrowDown','ArrowUp'].includes(event.key)) return;
    const buttons = Array.from(ui.results.querySelectorAll('button:not(:disabled)'));
    if (doc.activeElement === ui.query && event.key === 'ArrowDown' && buttons.length) { event.preventDefault(); buttons[0].focus(); }
    else { const index = buttons.indexOf(doc.activeElement); if (index >= 0) { const next = index+(event.key === 'ArrowDown' ? 1 : -1); event.preventDefault(); if (next < 0) ui.query.focus(); else if (buttons[next]) buttons[next].focus(); } }
  });
  doc.addEventListener('visibilitychange',() => { if (active() && !controller) boot(); else syncActivity(); });
  global.addEventListener('pagehide',() => { pageAlive = false; dispose(); subscriptions.splice(0).forEach(unsubscribe => { if (typeof unsubscribe === 'function') unsubscribe(); }); });
  global.addEventListener('pageshow',() => { if (!pageAlive) { pageAlive = true; hostVisible = true; route = 'home'; boot(); } });
  const motionChanged = event => { if (scene) scene.setReducedMotion(event.matches); };
  if (media && media.addEventListener) media.addEventListener('change',motionChanged);
  render(); boot();
})(window);
