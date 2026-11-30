(function installCliperxApplication(global) {
  'use strict';
  if (global.cliperx && global.cliperx.apiVersion === 18) return;
  const maximumBytes = 1048576;
  const maximumPending = 64;
  const methods = new Set([
    'state.get', 'state.set', 'location.current',
    'background.configure', 'background.remove', 'background.status', 'notifications.status', 'notifications.authorize',
    'records.list', 'records.get', 'records.create', 'records.update', 'records.remove',
    'attachments.list', 'attachments.choose', 'attachments.read', 'attachments.write', 'attachments.remove', 'attachments.export',
    'network.fetch', 'network.openStream', 'network.closeStream', 'network.sendStream', 'network.cancel',
    'timers.set', 'timers.clear', 'events.subscribe', 'events.unsubscribe', 'events.emit',
    'navigation.push', 'navigation.replace', 'navigation.back', 'navigation.get', 'navigation.openExternal',
    'resources.usage', 'resources.suspend'
  ]);
  const pending = new Map();
  const listeners = new Map();
  const bytes = value => new TextEncoder().encode(JSON.stringify(value)).byteLength;
  const failure = (code, message) => Object.assign(new Error(message), { code });
  const random = new Uint32Array(3);
  if (global.crypto && global.crypto.getRandomValues) global.crypto.getRandomValues(random);
  else for (let index = 0; index < random.length; index++) random[index] = Math.floor(Math.random() * 4294967296);
  const prefix = 'app_' + Array.from(random, value => value.toString(16)).join('') + '_';
  let sequence = 0;
  function invoke(method, params = {}) {
    return new Promise((resolve, reject) => {
      if (!methods.has(method)) { reject(failure('unsupported-method', 'Unknown application bridge method')); return; }
      if (!params || typeof params !== 'object' || Array.isArray(params)) { reject(failure('invalid-params', 'Bridge params must be a JSON object')); return; }
      if (pending.size >= maximumPending) { reject(failure('busy', 'Too many pending application requests')); return; }
      const bridge = global.webkit && global.webkit.messageHandlers && global.webkit.messageHandlers.cliperx;
      if (!bridge || typeof bridge.postMessage !== 'function') { reject(failure('unavailable', 'Open this application in a supporting CliperX host')); return; }
      const id = prefix + (++sequence).toString(36);
      const message = { id, method, params };
      const host = global.__cliperxHost;
      if (host) {
        message.sessionID = host.sessionID;
        message.epoch = host.epoch;
      }
      try {
        if (bytes(message) > maximumBytes) throw failure('too-large', 'Application bridge request exceeds 1 MiB');
        // Snapshot JSON before posting; caller mutation cannot change the request.
        const snapshot = JSON.parse(JSON.stringify(message));
        const timeout = global.setTimeout(() => {
          pending.delete(id);
          reject(failure('timeout', 'The host did not complete this request'));
        }, 120000);
        pending.set(id, { resolve, reject, timeout });
        try { bridge.postMessage(snapshot); }
        catch { global.clearTimeout(timeout); pending.delete(id); reject(failure('unavailable', 'Cannot reach the application host')); }
      } catch (error) { reject(error.code ? error : failure('invalid-json', 'Bridge params must be serializable JSON')); }
    });
  }
  function on(type, handler) {
    if (typeof type !== 'string' || !/^[A-Za-z][A-Za-z0-9_.-]{0,119}$/.test(type) || typeof handler !== 'function') throw failure('invalid-listener', 'Pass an event type and handler');
    let handlers = listeners.get(type);
    if (!handlers) { handlers = new Set(); listeners.set(type, handlers); }
    handlers.add(handler);
    return () => { handlers.delete(handler); if (handlers.size === 0) listeners.delete(type); };
  }
  function receive(message) {
    if (!message || typeof message.id !== 'string') return;
    const request = pending.get(message.id);
    if (!request) return;
    pending.delete(message.id);
    global.clearTimeout(request.timeout);
    try {
      if (bytes(message) > maximumBytes) throw failure('too-large', 'Application bridge response exceeds 1 MiB; use streaming or bounded reads');
      const hasResult = Object.prototype.hasOwnProperty.call(message, 'result');
      const hasError = Object.prototype.hasOwnProperty.call(message, 'error');
      if (hasResult === hasError) throw failure('invalid-response', 'The host response must contain result or error');
      if (hasError) {
        if (!message.error || typeof message.error !== 'object') throw failure('invalid-response', 'The host returned an invalid error');
        request.reject(failure(typeof message.error.code === 'string' ? message.error.code : 'failed',
          typeof message.error.message === 'string' ? message.error.message : 'The application request failed'));
      } else if (hasResult) request.resolve(message.result);
      else request.reject(failure('invalid-response', 'The host returned an invalid response'));
    } catch (error) { request.reject(error.code ? error : failure('invalid-response', 'The host returned invalid JSON')); }
  }
  function event(message) {
    if (!message || typeof message.type !== 'string' || !/^[A-Za-z][A-Za-z0-9_.-]{0,119}$/.test(message.type)
      || !Object.prototype.hasOwnProperty.call(message, 'data')) return;
    try { if (bytes(message) > maximumBytes) return; } catch { return; }
    for (const handler of Array.from(listeners.get(message.type) || [])) {
      try { handler(message.data); } catch (error) { if (global.console) global.console.error('CliperX application event handler failed', error); }
    }
  }
  const group = (name, names) => Object.freeze(Object.fromEntries(names.map(method => [method, (params = {}) => invoke(name + '.' + method, params)])));
  const api = Object.freeze({
    apiVersion: 18, invoke, on,
    state: Object.freeze({ get: () => invoke('state.get'), set: value => invoke('state.set', { value }) }),
    location: Object.freeze({ current: () => invoke('location.current') }),
    background: Object.freeze({ configure: params => invoke('background.configure', params), remove: params => invoke('background.remove', params), status: (params = {}) => invoke('background.status', params) }),
    notifications: Object.freeze({ status: () => invoke('notifications.status'), authorize: () => invoke('notifications.authorize') }),
    records: group('records', ['list', 'get', 'create', 'update', 'remove']),
    attachments: group('attachments', ['list', 'choose', 'read', 'write', 'remove', 'export']),
    network: group('network', ['fetch', 'openStream', 'closeStream', 'sendStream', 'cancel']),
    timers: group('timers', ['set', 'clear']),
    events: Object.freeze({ subscribe: name => invoke('events.subscribe', { name }), unsubscribe: name => invoke('events.unsubscribe', { name }), emit: (name, data = null) => invoke('events.emit', { name, data }) }),
    navigation: Object.freeze({ push: path => invoke('navigation.push', { path }), replace: path => invoke('navigation.replace', { path }), back: () => invoke('navigation.back'), get: () => invoke('navigation.get'), openExternal: params => invoke('navigation.openExternal', params) }),
    resources: Object.freeze({ usage: () => invoke('resources.usage'), suspend: () => invoke('resources.suspend') })
  });
  Object.defineProperty(global, '__cliperxReceive', { value: receive, configurable: false, writable: false });
  Object.defineProperty(global, '__cliperxEvent', { value: event, configurable: false, writable: false });
  Object.defineProperty(global, 'cliperx', { value: api, configurable: false, writable: false });
  if (global.addEventListener) global.addEventListener('pagehide', () => {
    for (const request of pending.values()) { global.clearTimeout(request.timeout); request.reject(failure('session-ended', 'The application page was closed')); }
    pending.clear(); listeners.clear();
  });
})(window);
