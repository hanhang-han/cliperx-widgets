// Shared Widget contract. Sync this file to clipnote/workshop-contract/protocol.mjs.
export function assert(condition, message) {
  if (!condition) throw new Error(message);
}
const validKey = value => typeof value === 'string' && /^[a-zA-Z][a-zA-Z0-9_]{0,39}$/.test(value);
const validModelID = value => typeof value === 'string' && /^[A-Za-z][A-Za-z0-9_.-]{0,119}$/.test(value);
const validModelFingerprint = value => typeof value === 'string' && /^[A-Za-z0-9_.:-]{1,128}$/.test(value);
export const categories = ['clipboard', 'ai', 'productivity', 'system', 'monitor', 'developer', 'content', 'lifestyle', 'other'];
const textSegments = new Intl.Segmenter('en', { granularity: 'grapheme' });
const bounded = (value, maximum, minimum = 0) => {
  if (typeof value !== 'string') return false;
  let count = 0;
  for (const _ of textSegments.segment(value)) if (++count > maximum) return false;
  return count >= minimum;
};
export const validHost = value => typeof value === 'string' && value.length <= 253 && !value.endsWith('.local')
  && /^(?:[a-z0-9](?:[a-z0-9-]*[a-z0-9])?\.)+[a-z]{2,63}$/.test(value);

export function sourceURL(manifest, source, settings) {
  let value = source.url;
  for (const field of manifest.settings ?? []) {
    if ((field.type ?? 'text') === 'secret') continue;
    const setting = settings[field.key] ?? field.default;
    assert(bounded(setting, 500), `Invalid setting ${field.key}`);
    const encoded = encodeURIComponent(setting).replace(/[!'()*]/g, char => `%${char.charCodeAt(0).toString(16).toUpperCase()}`);
    value = value.replaceAll(`{{${field.key}}}`, encoded);
  }
  for (const name of manifest.permissions.http?.secrets ?? []) value = value.replaceAll(`{{secret.${name}}}`, 'x');
  assert(!value.includes('{{'), 'Unresolved source setting');
  const url = new URL(value);
  assert(url.protocol === 'https:' && !url.username && !url.password && (!url.port || url.port === '443')
    && validHost(url.hostname) && manifest.permissions.network.includes(url.hostname), 'Source exceeds network permissions');
  return url;
}

export function validateTask(task) {
  assert(task && typeof task === 'object' && !Array.isArray(task), 'Invalid AI task');
  assert(task.execution == null || ['codex', 'model'].includes(task.execution), 'Invalid task execution');
  const input = task.input;
  assert(input && Array.isArray(input.types) && input.types.length >= 1 && input.types.length <= 2
    && new Set(input.types).size === input.types.length && input.types.every(type => ['text', 'image'].includes(type)), 'Invalid AI task input types');
  assert(Number.isInteger(input.minItems) && Number.isInteger(input.maxItems) && input.minItems >= 0
    && input.maxItems >= input.minItems && input.maxItems <= 20, 'Invalid AI task input count');
  assert(task.execution !== 'model' || input.types.every(type => type === 'text'), 'Model tasks currently accept text; image tasks use Codex');
  assert(Array.isArray(task.parameters) && task.parameters.length <= 8, 'Invalid AI task parameters');
  const names = new Set(['question']);
  for (const parameter of task.parameters) {
    assert(parameter && validKey(parameter.key) && !names.has(`parameters.${parameter.key}`)
      && bounded(parameter.title, 60, 1) && bounded(parameter.default, 500)
      && (parameter.type ?? 'text') !== 'secret'
      && (parameter.required == null || typeof parameter.required === 'boolean'), 'Invalid or duplicate AI task parameter');
    names.add(`parameters.${parameter.key}`);
  }
  assert(bounded(task.prompt, 12000, 1) && task.output?.format === 'markdown', 'Invalid AI prompt or output format');
  assert([...task.prompt.matchAll(/\{\{([^{}]+)\}\}/g)].every(match => names.has(match[1]))
    && !task.prompt.replace(/\{\{([^{}]+)\}\}/g, '').includes('{{'), 'Unknown AI task template variable');
  return task;
}

export function renderTask(task, parameters = {}, question = '') {
  validateTask(task);
  assert(typeof question === 'string', 'Question must be text');
  assert(parameters && typeof parameters === 'object' && !Array.isArray(parameters), 'Task parameters must be an object');
  const values = new Map([['question', question]]);
  for (const parameter of task.parameters) {
    const value = parameters[parameter.key] ?? parameter.default;
    assert(bounded(value, 500), `${parameter.title} exceeds 500 characters`);
    assert(!parameter.required || value.trim().length > 0, `Please fill ${parameter.title}`);
    validateFieldValue(parameter, value);
    values.set(`parameters.${parameter.key}`, value);
  }
  let rendered = task.prompt.replace(/\{\{([^{}]+)\}\}/g, (_, name) => values.get(name));
  if (!task.prompt.includes('{{question}}') && question.trim()) rendered += `\n\n用户补充\n${question}`;
  return rendered;
}

const platformOrigins = ['user', 'schedule', 'agent', 'ingress'];
const platformEventOrigins = ['schedule', 'agent', 'ingress', 'job'];
const platformEffects = ['model.request','exec.request','openURL','clipboard.write','file.save','file.open','image.open','keyboard.authorize','keyboard.setPaused','keyboard.retry','surface.close','surface.open','notification.authorize','notification.post','tool.open','context.prepare','text.process','aiUsage.refresh','basket.open','music.playPause','music.previous','music.next','agent.open','power.setMode','power.toggleLid','system.volume','system.brightness','system.mute','system.darkMode','system.openApp','shortcut.run','settings.open','files.engine','files.authorize','files.revoke','files.scan','files.cancel','files.query','files.apply','files.restore','files.reveal','files.inspect','files.system','files.terminate'];
const closed = (value, keys) => assert(value && typeof value === 'object' && !Array.isArray(value)
  && Object.keys(value).every(key => keys.includes(key)), 'Unsupported platform fields; programs, secrets and grants belong to the installer');
export function validatePlatformRecordSchema(schema) {
  closed(schema, ['type','properties','required','additionalProperties']);
  assert(schema.type === 'object' && schema.additionalProperties === false, 'Records require a closed object schema');
  const properties = schema.properties;
  assert(properties && typeof properties === 'object' && !Array.isArray(properties)
    && Object.keys(properties).length >= 1 && Object.keys(properties).length <= 32
    && Object.keys(properties).every(validKey), 'Invalid record properties');
  const required = schema.required ?? [];
  assert(Array.isArray(required) && required.length <= 32 && new Set(required).size === required.length
    && required.every(key => Object.hasOwn(properties, key)), 'Invalid required record fields');
  for (const field of Object.values(properties)) {
    closed(field, ['type','maxLength','minimum','maximum']);
    assert(['string','number','integer','boolean'].includes(field.type), 'Only primitive record fields are supported');
    assert(field.maxLength == null || field.type === 'string' && Number.isInteger(field.maxLength)
      && field.maxLength >= 1 && field.maxLength <= 32768, 'Invalid string maxLength');
    for (const key of ['minimum','maximum']) assert(field[key] == null || ['number','integer'].includes(field.type) && Number.isFinite(field[key]), 'Invalid numeric record bound');
    assert(field.minimum == null || field.maximum == null || field.minimum <= field.maximum, 'Invalid numeric record range');
  }
  return schema;
}
export function validatePlatformRecord(schema, record) {
  validatePlatformRecordSchema(schema);
  assert(record && typeof record === 'object' && !Array.isArray(record) && Buffer.byteLength(JSON.stringify(record)) <= 65536, 'Record must be an object under 64 KiB');
  assert(Object.keys(record).every(key => Object.hasOwn(schema.properties, key))
    && (schema.required ?? []).every(key => Object.hasOwn(record, key)), 'Missing or undeclared record fields');
  for (const [key, value] of Object.entries(record)) {
    const field = schema.properties[key];
    if (field.type === 'string') assert(typeof value === 'string' && Array.from(value).length <= (field.maxLength ?? 32768), 'Invalid string record value');
    else if (field.type === 'boolean') assert(typeof value === 'boolean', 'Invalid boolean record value');
    else assert(typeof value === 'number' && Number.isFinite(value) && (field.type !== 'integer' || Number.isSafeInteger(value))
      && (field.minimum == null || value >= field.minimum) && (field.maximum == null || value <= field.maximum), 'Invalid numeric record value');
  }
  return record;
}
export function validatePlatform(platform, manifest) {
  closed(platform, ['datasets','operations','schedules','localExecution']);
  assert(manifest.apiVersion >= 17 && (manifest.presentation?.card ?? 'standard') === 'standard' && manifest.presentation?.workspace === 'app', 'Platform declarations require API17 app workspace');
  assert(Buffer.byteLength(JSON.stringify(platform)) <= 65536, 'Platform declaration exceeds 64 KiB');
  const list = (key, maximum, required = false) => {
    const values = platform[key] ?? [];
    assert(Array.isArray(values) && values.length <= maximum && (!required || values.length > 0)
      && new Set(values.map(item => item?.id)).size === values.length, 'Invalid platform ' + key);
    for (const item of values) assert(validModelID(item.id) && (item.title == null || bounded(item.title, 80, 1)), 'Invalid platform ID/title');
    return values;
  };
  const datasets = list('datasets', 8), operations = list('operations', 32, true), schedules = list('schedules', 16), tasks = list('localExecution', 8);
  for (const dataset of datasets) {
    closed(dataset, ['id','title','recordSchema','maxRecords']);
    assert(Number.isInteger(dataset.maxRecords) && dataset.maxRecords >= 1 && dataset.maxRecords <= 10000, 'Invalid dataset maxRecords');
    validatePlatformRecordSchema(dataset.recordSchema);
  }
  for (const task of tasks) {
    closed(task, ['id','title','arguments','stdin','timeoutSeconds','maxOutputBytes']);
    assert(Array.isArray(task.arguments) && task.arguments.length <= 32 && task.arguments.every(arg => typeof arg === 'string' && Buffer.byteLength(arg) <= 1024 && !arg.includes('\0'))
      && (task.stdin == null || typeof task.stdin === 'string' && Buffer.byteLength(task.stdin) <= 65536 && !task.stdin.includes('\0'))
      && Number.isInteger(task.timeoutSeconds) && task.timeoutSeconds >= 1 && task.timeoutSeconds <= 60
      && Number.isInteger(task.maxOutputBytes) && task.maxOutputBytes >= 1024 && task.maxOutputBytes <= 1048576, 'Invalid fixed local execution task');
  }
  for (const operation of operations) {
    closed(operation, ['id','title','eventID','origins','effects','localExecutionTaskID']);
    assert(validKey(operation.eventID) && Array.isArray(operation.origins) && operation.origins.length >= 1 && operation.origins.length <= 4
      && new Set(operation.origins).size === operation.origins.length && operation.origins.every(origin => platformOrigins.includes(origin)), 'Invalid operation origins');
    assert(Array.isArray(operation.effects) && operation.effects.length <= 4 && new Set(operation.effects).size === operation.effects.length
      && operation.effects.every(effect => platformEffects.includes(effect)), 'Invalid operation effects');
    assert(!operation.effects.includes('model.request') || manifest.permissions.modelGeneration, 'Model operation requires modelGeneration');
    assert(operation.effects.includes('exec.request') === (operation.localExecutionTaskID != null)
      && (operation.localExecutionTaskID == null || tasks.some(task => task.id === operation.localExecutionTaskID)), 'Execution operation requires a fixed task');
  }
  for (const schedule of schedules) {
    closed(schedule, ['id','title','operationID','hour','minute','timeZone']);
    assert(Number.isInteger(schedule.hour) && schedule.hour >= 0 && schedule.hour <= 23
      && Number.isInteger(schedule.minute) && schedule.minute >= 0 && schedule.minute <= 59
      && typeof schedule.timeZone === 'string' && Buffer.byteLength(schedule.timeZone) <= 80, 'Invalid daily schedule');
    try { new Intl.DateTimeFormat('en', { timeZone: schedule.timeZone }); } catch { throw new Error('Invalid schedule timeZone'); }
    assert(operations.some(operation => operation.id === schedule.operationID && operation.origins.includes('schedule')), 'Schedule requires a declared schedule operation');
  }
  return platform;
}
export function validateExecRequest(value) {
  assert(typeof value === 'string' && Buffer.byteLength(value) <= 4096, 'Invalid execution request size');
  const request = JSON.parse(value);
  closed(request, ['requestID','taskID']);
  assert(validModelID(request.requestID) && validModelID(request.taskID), 'Invalid execution request identity');
  return request;
}
export function validatePlatformEvent(event, manifest) {
  if (event && (event.operationID != null || platformEventOrigins.includes(event.origin))) {
    const operation = manifest.platform?.operations.find(operation => operation.id === event.operationID);
    assert(manifest.apiVersion >= 17 && operation && event.id === operation.eventID
      && (event.origin === 'job' || operation.origins.includes(event.origin === 'action' ? 'user' : event.origin)), 'Platform event requires a matching API17 operation');
    return operation;
  }
  return null;
}

export const applicationCapabilities = ['state','records','attachments','network','timers','events','navigation','resources','location','background','notifications'];
export const applicationMethodCapabilities = Object.freeze(Object.fromEntries([
  ['state', ['get','set']], ['location', ['current']], ['background', ['configure','remove','status']], ['notifications', ['status','authorize']], ['records', ['list','get','create','update','remove']],
  ['attachments', ['list','choose','read','write','remove','export']],
  ['network', ['fetch','openStream','closeStream','sendStream','cancel']],
  ['timers', ['set','clear']], ['events', ['subscribe','unsubscribe','emit']],
  ['navigation', ['push','replace','back','get','openExternal']], ['resources', ['usage','suspend']]
].flatMap(([capability, methods]) => methods.map(method => [capability + '.' + method, capability]))));
export const applicationMethodParameters = Object.freeze({
  'state.get': [], 'state.set': ['value'],
  'location.current': [],
  'background.configure': ['id','key','intervalSeconds','request'], 'background.remove': ['id'], 'background.status': ['id'],
  'notifications.status': [], 'notifications.authorize': [],
  'records.list': ['collection','offset','limit','where','sort'], 'records.get': ['collection','id'],
  'records.create': ['collection','id','value'], 'records.update': ['collection','id','value','patch'], 'records.remove': ['collection','id'],
  'attachments.list': ['offset','limit'], 'attachments.choose': [], 'attachments.read': ['ref','offset','length'],
  'attachments.write': ['name','mimeType','base64','ref'], 'attachments.remove': ['ref'], 'attachments.export': ['ref'],
  'network.fetch': ['url','method','headers','body','timeoutSeconds','requestID'],
  'network.openStream': ['id','url','format','method','headers','body','timeoutSeconds'],
  'network.closeStream': ['id'], 'network.sendStream': ['id','data'], 'network.cancel': ['id'],
  'timers.set': ['id','milliseconds','repeats'], 'timers.clear': ['id'],
  'events.subscribe': ['name'], 'events.unsubscribe': ['name'], 'events.emit': ['name','data'],
  'navigation.push': ['path'], 'navigation.replace': ['path'], 'navigation.back': [], 'navigation.get': [], 'navigation.openExternal': ['url'],
  'resources.usage': [], 'resources.suspend': ['suspended']
});
export function validWebFilePath(value) {
  return typeof value === 'string' && value.length > 0 && Buffer.byteLength(value) <= 240 && !value.startsWith('/')
    && !/[\\%?#:\x00-\x1f\x7f]/.test(value) && value.split('/').every(part => part && part !== '.' && part !== '..')
    && /\.(html|js|css|svg|json)$/i.test(value);
}
export function validateApplication(application, manifest) {
  closed(application, ['runtime','entry','capabilities']);
  assert(manifest.apiVersion >= 18 && (manifest.presentation?.card ?? 'standard') === 'standard' && manifest.presentation?.workspace === 'app', 'Applications require API18 standard app workspace');
  assert(['native','web'].includes(application.runtime) && Array.isArray(application.capabilities) && application.capabilities.length <= 11
    && new Set(application.capabilities).size === application.capabilities.length
    && application.capabilities.every(capability => applicationCapabilities.includes(capability)), 'Invalid application runtime or capabilities');
  assert(application.entry == null || validWebFilePath(application.entry), 'Invalid application entry path');
  assert(application.runtime !== 'web' || typeof application.entry === 'string' && /\.html$/i.test(application.entry), 'Web applications need an HTML entry');
  return application;
}
export function validateWebFiles(manifest, files) {
  if (files !== undefined) {
    assert(manifest.apiVersion >= 18 && files && typeof files === 'object' && !Array.isArray(files), 'webFiles requires API18 and a text map');
    const entries = Object.entries(files);
    assert(entries.length <= 64, 'At most 64 web files');
    let total = 0;
    for (const [file, source] of entries) {
      assert(validWebFilePath(file) && typeof source === 'string' && !source.includes('\0'), 'Invalid web file path or UTF-8 text');
      for (const character of source) assert(character.codePointAt(0) < 0xd800 || character.codePointAt(0) > 0xdfff, 'Web files must be well-formed UTF-8 text');
      const bytes = Buffer.byteLength(source);
      assert(bytes <= 524288, 'Web file exceeds 512 KiB'); total += bytes;
    }
    assert(total <= 2097152, 'Web files exceed 2 MiB');
  }
  assert(manifest.application?.runtime !== 'web' || files && Object.hasOwn(files, manifest.application.entry), 'Missing Web application entry');
  return files;
}
export function validateApplicationRequest(value, manifest = null) {
  assert(Buffer.byteLength(typeof value === 'string' ? value : JSON.stringify(value)) <= 1048576, 'Application bridge request exceeds 1 MiB');
  const request = typeof value === 'string' ? JSON.parse(value) : value;
  closed(request, ['id','method','params','sessionID','epoch']);
  assert(validModelID(request.id) && Object.hasOwn(applicationMethodCapabilities, request.method), 'Invalid application bridge ID or method');
  const params = request.params === undefined ? {} : request.params;
  closed(params, applicationMethodParameters[request.method]);
  for (const key of ['sessionID','epoch']) assert(request[key] == null || typeof request[key] === 'string' && request[key].length > 0 && Buffer.byteLength(request[key]) <= 120, 'Invalid application session identity');
  if (request.method === 'resources.suspend') assert(params.suspended === undefined || params.suspended === true, 'Only the host can resume a suspended application');
  if (request.method.startsWith('network.') && Object.hasOwn(params, 'headers')) {
    assert(params.headers && typeof params.headers === 'object' && !Array.isArray(params.headers), 'Invalid dynamic network headers');
    for (const [name, content] of Object.entries(params.headers)) assert(typeof content === 'string' && !/[\x00-\x1f\x7f]/.test(content)
      && !/^(cookie|set-cookie|host|origin|referer|referrer|forwarded|content-length|connection|upgrade|transfer-encoding|user-agent)$/i.test(name) && !/^(proxy-|sec-|x-forwarded-)/i.test(name), 'Dynamic network requests cannot carry host credentials or sensitive headers');
  }
  if (manifest) assert(manifest.apiVersion >= 18 && manifest.application?.capabilities.includes(applicationMethodCapabilities[request.method]), 'Application capability is not declared');
  return request;
}
export function validatePackage(pkg) {
  const manifest = validateManifest(pkg.manifest);
  assert(pkg.formatVersion === 1 && typeof pkg.script === 'string' && Buffer.byteLength(pkg.script) <= 131072
    && ((manifest.presentation?.card ?? 'standard') === 'standard' ? pkg.script.length > 0 : pkg.script.length === 0), 'Invalid package format or card script');
  validateAssets(manifest, pkg.assets);
  validateWebFiles(manifest, pkg.webFiles);
  assert(Buffer.byteLength(JSON.stringify(pkg)) <= (manifest.apiVersion >= 18 ? 6291456 : 2097152), 'Package exceeds the API size limit');
  return pkg;
}

export function validateManifest(input) {
  const manifest = structuredClone(input);
  assert([1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18].includes(manifest.apiVersion), 'apiVersion must be 1...18');
  assert(!Object.hasOwn(manifest, 'platform') || manifest.apiVersion >= 17, 'platform requires API17');
  assert(!Object.hasOwn(manifest, 'application') || manifest.apiVersion >= 18, 'application requires API18');
  if (manifest.appearance != null) {
    assert(manifest.apiVersion >= 6 && (manifest.presentation?.card ?? 'standard') === 'standard', 'Appearance requires API 6 and a standard card');
    validateAppearance(manifest.appearance);
    for (const key of ['iconImage','backgroundImage']) if (manifest.appearance[key] != null) assert(manifest.appearance[key].startsWith('asset:'), 'Author images must reference packaged assets');
  }
  assert(typeof manifest.id === 'string' && manifest.id.length <= 100 && /^[a-z][a-z0-9-]*(\.[a-z][a-z0-9-]*)+$/.test(manifest.id), 'Use a reverse-domain component id');
  assert(typeof manifest.version === 'string' && /^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$/.test(manifest.version), 'version must be x.y.z');
  for (const [field, limit] of Object.entries({ name: 60, author: 80, description: 300, license: 80, symbol: 80 })) {
    assert(bounded(manifest[field], limit, 1), `Invalid ${field}`);
  }
  assert(Array.isArray(manifest.sizes) && manifest.sizes.length >= 1 && manifest.sizes.length <= 2
    && new Set(manifest.sizes).size === manifest.sizes.length && manifest.sizes.every(size => ['small', 'wide'].includes(size)), 'Invalid sizes');
  assert(Number.isInteger(manifest.refreshSeconds) && manifest.refreshSeconds >= 10 && manifest.refreshSeconds <= 86400, 'refreshSeconds must be 10...86400');
  assert(manifest.permissions != null, 'A permissions object is required');
  const permission = manifest.permissions;
  assert(permission && typeof permission === 'object' && !Array.isArray(permission), 'Invalid permissions');
  const flags = ['network', 'openURL', 'clipboardWrite', 'systemMetrics', 'contextPreparation', 'textProcessing', 'aiUsage', 'collectionBasket', 'musicControl', 'agentConversations', 'providerConfiguration', 'powerManagement', 'fileRead', 'fileWrite', 'keyboardUsage', 'imageImport', 'notifications', 'fileAccess', 'fileManagement', 'filePermanentDelete', 'processControl', 'nativeEngines', 'metrics', 'calendar', 'reminders', 'clipboardRead', 'localData', 'actions', 'shortcuts', 'networkInfo', 'processSummary', 'deviceInfo', 'frontmostApp', 'http', 'modelGeneration'];
  assert(Object.keys(permission).every(key => flags.includes(key)), 'Unknown permission');
  manifest.permissions = { network: permission.network ?? [], openURL: permission.openURL ?? false,
    clipboardWrite: permission.clipboardWrite ?? false, systemMetrics: permission.systemMetrics ?? false };
  if (manifest.apiVersion >= 2) {
    for (const flag of ['contextPreparation', 'textProcessing', 'aiUsage', 'collectionBasket']) manifest.permissions[flag] = permission[flag] ?? false;
  } else {
    assert(!permission.contextPreparation && !permission.textProcessing && !permission.aiUsage && !permission.collectionBasket, 'Native capabilities require API 2');
  }
  for (const flag of ['contextPreparation', 'textProcessing', 'aiUsage', 'collectionBasket']) {
    if (manifest.permissions[flag] !== undefined) assert(typeof manifest.permissions[flag] === 'boolean', `Invalid permission ${flag}`);
  }
  const nativeFlags = ['musicControl', 'agentConversations', 'providerConfiguration', 'powerManagement'];
  if (manifest.apiVersion >= 3) {
    for (const flag of nativeFlags) {
      manifest.permissions[flag] = permission[flag] ?? false;
      assert(typeof manifest.permissions[flag] === 'boolean', `Invalid permission ${flag}`);
    }
  } else {
    assert(manifest.presentation == null && manifest.subscriptions == null && nativeFlags.every(flag => !permission[flag]), 'Native presentation and subscriptions require API 3');
  }
  for (const flag of ['fileRead', 'fileWrite']) {
    assert(manifest.apiVersion >= 7 || !permission[flag], `${flag} requires API 7`);
    if (manifest.apiVersion >= 7) { manifest.permissions[flag] = permission[flag] ?? false; assert(typeof manifest.permissions[flag] === 'boolean', `Invalid ${flag}`); }
  }
  assert(manifest.apiVersion >= 8 || !permission.keyboardUsage, 'keyboardUsage requires API 8');
  assert(manifest.apiVersion >= 9 || !permission.imageImport, 'imageImport requires API 9');
  assert(manifest.apiVersion >= 10 || !permission.notifications, 'notifications requires API 10');
  if (manifest.apiVersion >= 10) { manifest.permissions.notifications = permission.notifications ?? false; assert(typeof manifest.permissions.notifications === 'boolean', 'Invalid notifications'); }
  if (manifest.apiVersion >= 9) { manifest.permissions.imageImport = permission.imageImport ?? false; assert(typeof manifest.permissions.imageImport === 'boolean', 'Invalid imageImport'); }
  assert(manifest.apiVersion >= 15 || !permission.modelGeneration, 'modelGeneration requires API 15');
  if (manifest.apiVersion >= 15) {
    manifest.permissions.modelGeneration = permission.modelGeneration ?? false;
    assert(typeof manifest.permissions.modelGeneration === 'boolean', 'Invalid modelGeneration');
    assert(!manifest.permissions.modelGeneration || manifest.presentation?.card === 'standard'
      && manifest.presentation?.workspace === 'app', 'modelGeneration requires a standard app workspace');
  }
  if (manifest.apiVersion >= 8) {
    manifest.permissions.keyboardUsage = permission.keyboardUsage ?? false;
    assert(typeof manifest.permissions.keyboardUsage === 'boolean', 'Invalid keyboardUsage');
  }
  for (const flag of ['fileAccess','fileManagement','filePermanentDelete','processControl']) {
    assert(manifest.apiVersion >= 12 || !permission[flag], `${flag} requires API 12`);
    if (manifest.apiVersion >= 12) { manifest.permissions[flag] = permission[flag] ?? false; assert(typeof manifest.permissions[flag] === 'boolean', `Invalid ${flag}`); }
  }
  manifest.permissions.nativeEngines = permission.nativeEngines ?? [];
  assert(Array.isArray(manifest.permissions.nativeEngines) && manifest.permissions.nativeEngines.length <= 4 && manifest.permissions.nativeEngines.every(id => /^[a-z][a-z0-9-]{0,39}$/.test(id)) && (!manifest.permissions.nativeEngines.length || manifest.apiVersion >= 12 && permission.fileAccess), 'Invalid nativeEngines permission');
  assert(permission.fileAccess || !permission.fileManagement && !permission.filePermanentDelete && !permission.processControl, 'File operations require fileAccess');

  const extendedPermissions = ['metrics','calendar','reminders','clipboardRead','localData','actions','shortcuts','networkInfo','processSummary','deviceInfo','frontmostApp','http'];
  const hasExtended = extendedPermissions.some(key => permission[key] != null && permission[key] !== false
    && !(Array.isArray(permission[key]) && permission[key].length === 0));
  assert(manifest.apiVersion >= 13 || !hasExtended, 'Extended capabilities require API 13');
  if (manifest.apiVersion >= 13) {
    const arrays = {
      metrics: ['cpu','memory','network','disk','battery','thermal','temperature','gpuTemperature','fan','power','batteryHealth','load','gpu'],
      calendar: ['nextEvent','todayEvents'],
      reminders: ['due'],
      clipboardRead: ['summary','lastItem'],
      actions: ['volume','mute','darkMode','brightness','openApp']
    };
    for (const [key, allowed] of Object.entries(arrays)) {
      const value = permission[key] ?? [];
      assert(Array.isArray(value) && value.length <= allowed.length && new Set(value).size === value.length
        && value.every(item => allowed.includes(item)), `Invalid ${key}`);
      manifest.permissions[key] = value;
    }
    for (const key of ['localData','shortcuts','networkInfo','processSummary','deviceInfo','frontmostApp']) {
      const value = permission[key] ?? false;
      assert(typeof value === 'boolean', `Invalid ${key}`);
      manifest.permissions[key] = value;
    }
    const http = permission.http ?? null;
    if (http != null) {
      const methods = http.methods ?? ['GET'];
      const secrets = http.secrets ?? [];
      assert(http && typeof http === 'object' && !Array.isArray(http)
        && Array.isArray(methods) && methods.length >= 1 && methods.length <= 2
        && new Set(methods).size === methods.length && methods.every(method => ['GET','POST'].includes(method))
        && Array.isArray(secrets) && secrets.length <= 8
        && new Set(secrets).size === secrets.length && secrets.every(secret => validKey(secret)), 'Invalid http permissions');
      assert(manifest.permissions.network.length > 0, 'http requires network hosts');
      manifest.permissions.http = { methods, secrets };
    } else manifest.permissions.http = null;
    const localSources = manifest.localSources ?? [];
    assert(Array.isArray(localSources) && localSources.length <= 8, 'Invalid localSources');
    const sourceIds = new Set();
    for (const source of localSources) {
      assert(source && validKey(source.id) && !sourceIds.has(source.id)
        && bounded(source.label, 60, 1) && Array.isArray(source.types)
        && source.types.length >= 1 && source.types.length <= 3
        && new Set(source.types).size === source.types.length
        && source.types.every(type => ['text','json','csv'].includes(type))
        && (source.maxBytes == null || Number.isInteger(source.maxBytes) && source.maxBytes >= 1024 && source.maxBytes <= 1048576),
        'Invalid local source');
      sourceIds.add(source.id);
    }
    assert(manifest.permissions.localData === (localSources.length > 0), 'localData and localSources must be declared together');
    manifest.localSources = localSources;
  } else {
    assert((manifest.localSources ?? []).length === 0, 'localSources require API 13');
  }
  if (manifest.presentation != null) {
    const p = manifest.presentation;
    assert(p.islandActivity == null || typeof p.islandActivity === 'boolean' && manifest.apiVersion >= 11 && p.workspace === 'app' && p.card === 'standard', 'Island activity requires API 11 app');
    assert(p.islandActivity !== true || p.compactCountdown !== true, 'Use one compact activity registration');
    if (p.workspaceHeight != null) assert(manifest.apiVersion >= 9 && p.workspace === 'app' && Number.isFinite(p.workspaceHeight) && p.workspaceHeight >= 300 && p.workspaceHeight <= 600, 'Invalid app workspace height');
    assert(manifest.apiVersion >= 8 || p.popover == null && p.popoverWidth == null && p.popoverHeight == null, 'Package popovers require API 8');
    assert(p.popover == null || typeof p.popover === 'boolean', 'Invalid popover');
    if (p.popover === true) {
      assert(p.workspace === 'app' && p.card === 'standard', 'Popover needs an app surface');
      for (const [key,min,max] of [['popoverWidth',380,1200],['popoverHeight',240,800]])
        assert(p[key] == null || Number.isFinite(p[key]) && p[key] >= min && p[key] <= max, 'Invalid popover size');
    } else assert(p.popoverWidth == null && p.popoverHeight == null, 'Sizes require popover');
    assert(p && typeof p === 'object' && !Array.isArray(p), 'Invalid presentation');
    assert(['standard', 'metric', 'music', 'basket', 'agent', 'ccswitch'].includes(p.card), 'Unsupported card renderer');
    assert(p.multipleInstances == null || typeof p.multipleInstances === 'boolean', 'Invalid multipleInstances');
    if (p.card === 'metric') {
      assert(['cpu', 'memory', 'network', 'battery', 'disk', 'clock'].includes(p.metric)
        && (p.metric === 'clock' || manifest.permissions.systemMetrics), 'Metric card requires a valid metric and permission');
    }
    if (p.card === 'ccswitch') assert(manifest.permissions.providerConfiguration && p.workspace == null, 'CC Switch requires providerConfiguration and no workspace');
    if (p.card === 'music') assert(manifest.permissions.musicControl, 'Music card requires musicControl');
    if (p.card === 'agent') assert(manifest.permissions.agentConversations && p.workspace === 'agent', 'Agent card requires its workspace and permission');
    if (p.card === 'basket') assert(manifest.permissions.collectionBasket && p.workspace === 'basket', 'Basket card requires its workspace and permission');
    if (p.workspace != null) {
      const permissions = { app: null, tool: null, context: 'contextPreparation', text: 'textProcessing', basket: 'collectionBasket', agent: 'agentConversations' };
      assert(Object.hasOwn(permissions, p.workspace) && (p.workspace === 'app' ? manifest.apiVersion >= 7 && p.card === 'standard' : p.workspace === 'tool' ? manifest.apiVersion >= 5 && p.card === 'standard' : manifest.permissions[permissions[p.workspace]]), 'Workspace requires its capability permission');
    }
  }
  assert(manifest.apiVersion >= 5 || !manifest.presentation?.compactCountdown, 'Compact countdown requires API 5');
  assert(manifest.presentation?.compactCountdown == null || typeof manifest.presentation.compactCountdown === 'boolean', 'Invalid compactCountdown');
  if (manifest.task != null) {
    assert(manifest.apiVersion >= 4 && manifest.permissions.contextPreparation
      && manifest.presentation?.card === 'standard' && manifest.presentation?.workspace === 'context',
    'Custom AI tasks require API 4, a standard card and the context workspace');
    assert(manifest.apiVersion >= 5 || manifest.task.execution == null, 'Task execution selection requires API 5');
    validateTask(manifest.task);
    for (const field of manifest.task.parameters) validateField(field, manifest.apiVersion);
  }
  const eventPermissions = { metrics: 'systemMetrics', music: 'musicControl', agent: 'agentConversations',
    context: 'contextPreparation', text: 'textProcessing', basket: 'collectionBasket', power: 'powerManagement', keyboard: 'keyboardUsage', files: 'fileAccess' };
  const subscriptions = manifest.subscriptions ?? [];
  assert(Array.isArray(subscriptions) && subscriptions.length <= 8 && new Set(subscriptions).size === subscriptions.length
    && subscriptions.every(event => Object.hasOwn(eventPermissions, event) && (manifest.permissions[eventPermissions[event]] || (event === 'metrics' && (manifest.permissions.metrics ?? []).length > 0))), 'Subscriptions require capability permissions');
  assert(Array.isArray(manifest.permissions.network) && manifest.permissions.network.length <= 8
    && manifest.permissions.network.every(validHost), 'Invalid network domains');
  for (const flag of ['openURL', 'clipboardWrite', 'systemMetrics']) assert(typeof manifest.permissions[flag] === 'boolean', `Invalid permission ${flag}`);
  assert(Array.isArray(manifest.settings ?? []) && (manifest.settings ?? []).length <= 12, 'Invalid settings');
  const keys = new Set();
  for (const setting of manifest.settings ?? []) {
    assert(validKey(setting.key) && !keys.has(setting.key) && bounded(setting.title, 60, 1) && bounded(setting.default, 500), 'Invalid or duplicate setting');
    validateField(setting, manifest.apiVersion);
    if ((setting.type ?? 'text') === 'secret') assert((manifest.permissions.http?.secrets ?? []).includes(setting.key), 'Secret fields must be declared in http.secrets');
    keys.add(setting.key);
  }
  assert(manifest.sources == null || typeof manifest.sources === 'object' && !Array.isArray(manifest.sources), 'Sources must be a named object');
  const sources = Object.entries(manifest.sources ?? {});
  assert(sources.length <= 4, 'At most four HTTP sources');
  const defaults = Object.fromEntries((manifest.settings ?? []).map(field => [field.key, field.default]));
  for (const [key, source] of sources) {
    assert(validKey(key) && bounded(source.url, 2048), 'Invalid source');
    if (source.method != null || source.headers != null || source.body != null) {
      assert(manifest.apiVersion >= 13 && manifest.permissions.http && (manifest.permissions.http.methods.includes(source.method ?? 'GET')), 'Custom source methods require API 13 http permissions');
      if (source.headers != null) {
        assert(typeof source.headers === 'object' && !Array.isArray(source.headers) && Object.keys(source.headers).length <= 8, 'Invalid source headers');
        for (const [name, header] of Object.entries(source.headers)) {
          assert(/^[A-Za-z][A-Za-z0-9-]{0,63}$/.test(name) && typeof header === 'string' && !header.includes('\n') && bounded(header, 1024), 'Invalid source header');
        }
      }
      assert(source.body == null || bounded(source.body, 2048), 'Invalid source body');
    }
    sourceURL(manifest, source, defaults);
  }
  if (Object.hasOwn(manifest, 'platform')) validatePlatform(manifest.platform, manifest);
  if (Object.hasOwn(manifest, 'application')) validateApplication(manifest.application, manifest);
  return manifest;
}

export function validateActivity(a, view, manifest) {
  const id = value => typeof value === 'string' && /^[A-Za-z][A-Za-z0-9_.-]{0,119}$/.test(value);
  assert(manifest.apiVersion >= 11 && manifest.presentation?.islandActivity === true, 'Island activity permission required');
  assert(a && id(a.id) && id(a.runId) && ['timer','progress','summary'].includes(a.template) && (a.template !== 'progress' || manifest.apiVersion >= 12)
    && ['running','paused','waiting','completed','failed','active'].includes(a.state)
    && bounded(a.title,20,1) && (a.value == null || bounded(a.value,20))
    && (a.icon == null || bounded(a.icon,80,1) && (a.icon.startsWith('asset:') ? validResourceReference(a.icon) : /^[A-Za-z0-9.-]+$/.test(a.icon))), 'Invalid island activity');
  assert(a.open && ['popover','workspace'].includes(a.open.container)
    && (a.open.event == null || validKey(a.open.event))
    && (a.open.container !== 'popover' || manifest.presentation.popover === true), 'Invalid activity route');
  assert((a.template === 'summary') === (a.state === 'active') && (a.template !== 'summary' || manifest.apiVersion >= 18), 'Summary requires API18 active state');
  assert(a.summaryVisible == null || a.template === 'summary' && typeof a.summaryVisible === 'boolean', 'Summary visibility is only for summaries');
  assert(a.validUntil == null || a.template === 'summary' && typeof a.validUntil === 'string' && /T.*Z$/.test(a.validUntil) && Number.isFinite(Date.parse(a.validUntil)), 'Summary expiry must be an ISO time');
  if (a.template === 'summary') {
    assert(a.clock == null && a.progress == null && view.deadline == null && (a.actions?.length ?? 0) === 0, 'Summary cannot have clock, progress or inline controls');
  } else if (a.template === 'progress') {
    assert(a.clock == null && view.deadline == null && (a.progress == null || Number.isFinite(a.progress) && a.progress >= 0 && a.progress <= 1), 'Invalid progress activity');
  } else if (['running','paused'].includes(a.state)) {
    const clock = a.clock;
    assert(clock && Number.isFinite(clock.durationSeconds) && clock.durationSeconds >= 1 && clock.durationSeconds <= 31536000, 'Invalid activity clock');
    if (a.state === 'running') assert(view.deadline && clock.deadlineId === view.deadline.id && clock.remainingSeconds == null, 'Use the shared deadline');
    else assert(view.deadline == null && clock.deadlineId == null && Number.isFinite(clock.remainingSeconds) && clock.remainingSeconds >= 0 && clock.remainingSeconds <= clock.durationSeconds, 'Invalid paused clock');
  } else assert(a.clock == null && view.deadline == null, 'Only running or paused activities have a clock');
  assert(a.actions == null || Array.isArray(a.actions) && a.actions.length <= 1, 'At most one inline action');
  for (const action of a.actions ?? []) assert(validKey(action.id) && bounded(action.label,40,1) && action.placement === 'inline'
    && (a.template === 'progress' && a.state === 'running' && action.symbol === 'stop.fill' || a.template === 'timer' && (a.state === 'running' && action.symbol === 'pause.fill' || a.state === 'paused' && action.symbol === 'play.fill'))
    && (view.actions ?? []).some(item=>item.id === action.id), 'Invalid activity action');
  if (a.attention != null) {
    assert(id(a.attention.key)
    && (a.attention.reason === 'needsInput' && a.state === 'waiting' || a.attention.reason === 'failed' && a.state === 'failed'
      || a.attention.reason === 'completed' && ['waiting','completed'].includes(a.state)
      || a.attention.reason === 'information' && a.template === 'summary' && a.state === 'active'), 'Attention must match the actual state');
    const n = a.attention;
    assert(n.title == null && n.value == null && n.icon == null || n.reason === 'information' && a.template === 'summary', 'Only information attention can override content');
    assert((n.title == null || bounded(n.title,20,1)) && (n.value == null || bounded(n.value,40))
      && (n.icon == null || bounded(n.icon,80,1) && (n.icon.startsWith('asset:') ? validResourceReference(n.icon) : /^[A-Za-z0-9.-]+$/.test(n.icon))), 'Invalid information content');
  }
}

export function validateResult(result, manifest, action, event = null) {
  const applicationBackground = event?.origin === 'applicationBackground';
  if (applicationBackground) assert(manifest.apiVersion >= 18 && manifest.application?.capabilities.includes('background')
    && event.id === 'background.updated' && (result.effects ?? []).every(effect => effect.type === 'notification.post'), 'Background callbacks may only post declared notifications');
  const applicationCallback = event?.origin === 'application';
  if (applicationCallback) assert(manifest.apiVersion >= 18 && manifest.application?.runtime === 'native'
    && ['applicationResult','applicationEvent'].includes(event.id) && Array.isArray(result.effects)
    && result.effects.every(effect => effect.type === 'application.request'), 'Native application callbacks may only continue application bridge requests');
  const operation = validatePlatformEvent(event, manifest);
  assert(!['job','ingress'].includes(event?.origin) || result.effects?.length === 0, 'Job and ingress events cannot trigger effects');
  const view = result.view;
  assert(view && bounded(view.title, 60) && bounded(view.value, 120), 'render must return title and value');
  if (view.compactTitle != null) assert(bounded(view.compactTitle, 20), 'Compact title too long');
  if (view.subtitle != null) assert(bounded(view.subtitle, 180), 'Subtitle too long');
  if (view.symbol != null) assert(bounded(view.symbol, 80), 'Symbol too long');
  if (view.coverText != null) assert(manifest.apiVersion >= 9 && view.coverText && bounded(view.coverText.caption,16) && bounded(view.coverText.value,16), 'Invalid text cover');
  if (view.image != null) assert(manifest.apiVersion >= 9 && validResourceReference(view.image) && (!view.image.startsWith('media:') || manifest.permissions.imageImport || manifest.permissions.fileAccess), 'Card images require API 9 imageImport resources');
  if (view.progress != null) assert(Number.isFinite(view.progress) && view.progress >= 0 && view.progress <= 1, 'Invalid progress');
  if (view.series != null) assert(Array.isArray(view.series) && view.series.length <= 60 && view.series.every(Number.isFinite), 'Invalid series');
  if (view.countdownTo != null) assert(typeof view.countdownTo === 'string' && /T.*Z$/.test(view.countdownTo) && Number.isFinite(Date.parse(view.countdownTo)), 'Invalid countdownTo');
  if (view.deadline != null) {
    const d = view.deadline;
    assert(manifest.apiVersion >= 10 && manifest.presentation?.workspace === 'app' && d && typeof d === 'object' && /^[A-Za-z][A-Za-z0-9_.-]{0,119}$/.test(d.id) && validKey(d.event) && typeof d.at === 'string' && /T.*Z$/.test(d.at) && Number.isFinite(Date.parse(d.at)), 'Invalid deadline');
  }
  if (view.activity != null) validateActivity(view.activity, view, manifest);
  if (view.readings != null) assert(manifest.apiVersion >= 12 && Array.isArray(view.readings) && view.readings.length===2
    && new Set(view.readings.map(r=>r.label)).size===2 && view.readings.every(r=>bounded(r.label,16,1)&&bounded(r.value,24)), 'Invalid card readings');
  const rows = view.details ?? [], actions = view.actions ?? [];
  assert(Array.isArray(rows) && rows.length <= 20 && new Set(rows.map(row => row.label)).size === rows.length
    && rows.every(row => bounded(row.label, 80) && bounded(row.value, 500)), 'Invalid detail rows');
  assert(Array.isArray(actions) && actions.length <= 4 && new Set(actions.map(item => item.id)).size === actions.length
    && actions.every(item => validKey(item.id) && bounded(item.title, 40, 1)
      && (item.usesCachedData == null || typeof item.usesCachedData === 'boolean')
      && (item.group == null || bounded(item.group, 40, 1))), 'Invalid actions');
  assert(manifest.apiVersion >= 5 || !actions.some(item => item.group != null) && view.blocks == null, 'Blocks and action groups require API 5');
  if (view.blocks != null) validateBlocks(view.blocks);
  if (view.surface != null) { assert(manifest.apiVersion >= 7 && manifest.presentation?.workspace === 'app', 'Surface requires API 7 app workspace'); validateSurface(view.surface,manifest.apiVersion); const hasImage = n => n.image?.startsWith('media:') || n.background?.image?.startsWith('media:') || (n.items ?? []).some(row=>row.image?.startsWith('media:')) || (n.children ?? []).some(hasImage); assert(!hasImage(view.surface) || manifest.permissions.imageImport || manifest.permissions.fileAccess, 'imageImport permission required'); }
  if (view.primaryAction != null) assert(actions.some(item => item.id === view.primaryAction), 'primaryAction must reference an action');
  assert(result.state && typeof result.state === 'object' && !Array.isArray(result.state)
    && Buffer.byteLength(JSON.stringify(result.state)) <= (manifest.apiVersion >= 7 ? 1048576 : 16384), manifest.apiVersion >= 7 ? 'State exceeds the API 7 limit' : 'State must be an object under 16 KB');
  if (event?.origin === 'model') {
    assert(manifest.apiVersion >= 15 && manifest.permissions.modelGeneration
      && manifest.presentation?.card === 'standard' && manifest.presentation?.workspace === 'app', 'Model callbacks require API 15 modelGeneration');
    const response = validateModelResponse(event.value);
    assert(validKey(event.id) && event.source === 'model.' + response.requestID, 'Invalid model callback event');
    assert(Array.isArray(result.effects) && result.effects.length === 0, 'Model callbacks cannot trigger effects');
  }
  const timerEvent = manifest.apiVersion >= 10 && event?.origin === 'timer' && event?.source === 'deadline';
  const fileQueryEvent = manifest.apiVersion >= 12 && event?.origin === 'input' && result.effects.every(e=>e.type==='files.query');
  const platformAction = operation && ['schedule','agent'].includes(event?.origin);
  assert(Array.isArray(result.effects) && result.effects.length <= 4 && (action || applicationCallback || applicationBackground || platformAction || fileQueryEvent || result.effects.length === 0 || timerEvent && result.effects.every(e=>e.type === 'notification.post')), 'Effects require a user action or declared platform operation');
  if (operation) assert(result.effects.every(effect => operation.effects.includes(effect.type)), 'Effect exceeds operation declaration');
  for (const effect of result.effects) {
    assert(typeof effect.value === 'string' && Buffer.byteLength(effect.value) <= (manifest.apiVersion >= 7 ? 2097152 : 8192), 'Invalid effect value');
    if (effect.type === 'application.request') {
      assert(manifest.apiVersion >= 18 && manifest.application?.runtime === 'native' && (action && (event == null || event.origin === 'action') || applicationCallback), 'Application requests require API18 native user actions or application callbacks');
      validateApplicationRequest(effect.value, manifest);
    } else if (effect.type === 'model.request') {
      assert((action && (event == null || event.origin === 'action') || platformAction && operation.effects.includes('model.request')) && manifest.apiVersion >= 15
        && manifest.permissions.modelGeneration && manifest.presentation?.card === 'standard'
        && manifest.presentation?.workspace === 'app', 'model.request requires API 15 modelGeneration and an explicit action');
      validateModelRequest(effect.value);
    } else if (effect.type === 'exec.request') {
      const request = validateExecRequest(effect.value);
      assert(manifest.apiVersion >= 17 && operation && (event?.origin === 'action' || platformAction)
        && operation.localExecutionTaskID === request.taskID, 'Execution requests require a declared fixed operation task');
    } else if (effect.type.startsWith('files.')) {
      assert(manifest.apiVersion >= 12 && manifest.permissions.fileAccess && ['files.authorize','files.revoke','files.scan','files.cancel','files.query','files.apply','files.restore','files.reveal','files.inspect','files.system','files.terminate','files.engine'].includes(effect.type), 'File access capability required');
      assert(Buffer.byteLength(effect.value)<=131072, 'File request exceeds limit');
      const request=JSON.parse(effect.value); assert(request && typeof request==='object' && !Array.isArray(request),'Invalid file access request');
      if (['files.apply','files.restore'].includes(effect.type)) assert(manifest.permissions.fileManagement,'File management required');
      if (effect.type==='files.apply' && (request.mode==='remove' || request.plan?.some(item=>item.mode==='remove'))) assert(manifest.permissions.filePermanentDelete,'Permanent deletion required');
      if (request.notify===true) assert(manifest.permissions.notifications,'Notifications required');
      if (effect.type==='files.engine') {
        assert(manifest.permissions.nativeEngines.includes(request.engine) && typeof request.method === 'string', 'Native engine declaration required');
        if (['cleanPaths','uninstall','cleanAI','trashSkills','linkSkill','restore','cleanJunk'].includes(request.method)) assert(manifest.permissions.fileManagement, 'File management required');
        if (request.method === 'cleanJunk') assert(manifest.permissions.filePermanentDelete, 'Permanent deletion required');
        if (request.method === 'quit') assert(manifest.permissions.processControl, 'Process control required');
      }
      if (effect.type==='files.terminate') assert(manifest.permissions.processControl,'Process control required');
    } else if (effect.type === 'surface.open') {
      assert(action && manifest.apiVersion >= 10 && manifest.presentation?.workspace === 'app' && manifest.presentation.popover === true && ['popover','workspace'].includes(effect.value), 'Invalid surface route');
    } else if (effect.type === 'notification.authorize') {
      assert(action && manifest.apiVersion >= 10 && manifest.permissions.notifications && effect.value === '', 'Notification authorization requires an action and permission');
    } else if (effect.type === 'notification.post') {
      const n = validateNotificationRequest(effect.value);
      assert(manifest.permissions.notifications && (timerEvent && n.id === event.value || applicationBackground && manifest.application.capabilities.includes('notifications')), 'Notification requires a trusted deadline or declared background event');
    } else if (effect.type === 'clipboard.write') assert(manifest.permissions.clipboardWrite, 'clipboardWrite permission required');
    else if (effect.type === 'openURL') {
      const url = new URL(effect.value);
      assert(manifest.permissions.openURL && url.protocol === 'https:' && !url.username && !url.password && validHost(url.hostname), 'Invalid openURL effect');
    } else if (effect.type === 'tool.open') {
      assert(manifest.apiVersion >= 5 && manifest.presentation?.workspace === 'tool' && effect.value === '', 'tool.open requires the tool workspace');
    } else if (['context.prepare', 'text.process', 'aiUsage.refresh', 'basket.open'].includes(effect.type)) {
      const permission = { 'context.prepare': 'contextPreparation', 'text.process': 'textProcessing', 'aiUsage.refresh': 'aiUsage', 'basket.open': 'collectionBasket' }[effect.type];
      assert(manifest.apiVersion >= 2 && manifest.permissions[permission], `${permission} permission required`);
      assert(effect.value === '', 'Native capability effects use an empty value');
      const workspace = { 'context.prepare': 'context', 'text.process': 'text', 'basket.open': 'basket' }[effect.type];
      if (workspace && manifest.presentation?.workspace) assert(manifest.presentation.workspace === workspace, 'Effect exceeds the declared workspace');
    } else if (['music.playPause', 'music.previous', 'music.next', 'agent.open'].includes(effect.type)) {
      const permission = effect.type === 'agent.open' ? 'agentConversations' : 'musicControl';
      assert(manifest.apiVersion >= 3 && manifest.permissions[permission] && effect.value === '', `${permission} permission required`);
      if (effect.type === 'agent.open' && manifest.presentation?.workspace) assert(manifest.presentation.workspace === 'agent', 'Effect exceeds the declared workspace');
    } else if (['power.setMode', 'power.toggleLid'].includes(effect.type)) {
      assert(manifest.apiVersion >= 3 && manifest.permissions.powerManagement, 'powerManagement permission required');
      assert(effect.type === 'power.setMode' ? ['automatic', 'manual', 'off'].includes(effect.value) : effect.value === '', 'Invalid power effect value');
    } else if (['keyboard.authorize','keyboard.setPaused','keyboard.retry'].includes(effect.type)) {
      assert(manifest.apiVersion >= 8 && manifest.permissions.keyboardUsage, 'keyboardUsage permission required');
      assert(effect.type === 'keyboard.setPaused' ? ['true','false'].includes(effect.value) : effect.value === '', 'Invalid keyboard effect');
    } else if (effect.type === 'surface.close') {
      assert(manifest.apiVersion >= 8 && manifest.presentation?.workspace === 'app' && effect.value === '', 'Invalid surface close');
    } else if (effect.type === 'settings.open') {
      assert(Array.isArray(manifest.settings) && manifest.settings.length > 0 && effect.value === '', 'settings.open requires declared settings');
    } else if (effect.type === 'image.open') {
      assert(manifest.apiVersion >= 9 && manifest.permissions.imageImport, 'imageImport permission required');
      validateImageRequest(effect.value);
    } else if (['file.save', 'file.open'].includes(effect.type)) {
      assert(manifest.apiVersion >= 7 && manifest.permissions[effect.type === 'file.save' ? 'fileWrite' : 'fileRead'], 'File permission required');
      validateFileRequest(effect.value, effect.type === 'file.save');
    } else if (['system.volume', 'system.mute', 'system.darkMode', 'system.brightness', 'system.openApp', 'shortcut.run'].includes(effect.type)) {
      assert(action && manifest.apiVersion >= 13, 'System actions require API 13 and a user action');
      if (effect.type === 'shortcut.run') assert(manifest.permissions.shortcuts && bounded(effect.value, 120, 1) && !effect.value.includes('\n'), 'shortcuts permission required');
      else {
        const action = effect.type.slice(7);
        assert(manifest.permissions.actions.includes(action), `${action} permission required`);
        if (action === 'volume' || action === 'brightness') assert(/^\d{1,3}$/.test(effect.value) && Number(effect.value) <= 100, 'Invalid system action value');
        else if (action === 'mute' || action === 'darkMode') assert(['on', 'off', 'toggle'].includes(effect.value), 'Invalid system action value');
        else assert(bounded(effect.value, 120, 1) && !effect.value.includes('\n'), 'Invalid system action value');
      }
    } else throw new Error(`Unsupported effect ${effect.type}`);
  }
  assert(Buffer.byteLength(JSON.stringify(result)) <= (manifest.apiVersion >= 7 ? 4194304 : 65536), 'Result exceeds 64 KB');
  return result;
}

export function validateMetadata(metadata, { assetOrigin } = {}) {
  assert(metadata && typeof metadata === 'object' && !Array.isArray(metadata), 'Invalid catalog metadata');
  const result = { category: 'other', tags: [], screenshots: [], readme: '', changelog: '', ...structuredClone(metadata) };
  assert(categories.includes(result.category), 'Invalid category');
  assert(Array.isArray(result.tags) && result.tags.length <= 8 && result.tags.every(tag => bounded(tag, 40, 1)), 'Invalid tags');
  const safeHTTPS = value => {
    try {
      const url = new URL(value);
      const local = assetOrigin && ['localhost', '127.0.0.1', '[::1]'].includes(new URL(assetOrigin).hostname)
        && url.origin === new URL(assetOrigin).origin;
      return (url.protocol === 'https:' || local) && !url.username && !url.password;
    }
    catch { return false; }
  };
  assert(Array.isArray(result.screenshots) && result.screenshots.length <= 4 && result.screenshots.every(safeHTTPS), 'Invalid screenshots');
  assert(bounded(result.readme, 20000) && bounded(result.changelog, 5000), 'Catalog description too long');
  assert(result.feedbackURL == null || safeHTTPS(result.feedbackURL) && new URL(result.feedbackURL).protocol === 'https:', 'Feedback URL must use HTTPS');
  assert(result.minAppVersion == null || /^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$/.test(result.minAppVersion), 'Invalid minimum app version');
  return result;
}

export function validateEntry(entry, { packageOrigin } = {}) {
  entry.manifest = validateManifest(entry.manifest);
  const url = new URL(entry.packageURL);
  let localOrigin = false;
  if (packageOrigin) {
    const allowed = new URL(packageOrigin);
    localOrigin = ['localhost', '127.0.0.1', '[::1]'].includes(allowed.hostname)
      && ['http:', 'https:'].includes(allowed.protocol) && url.origin === allowed.origin;
  }
  assert((url.protocol === 'https:' && ['github.com', 'raw.githubusercontent.com', 'api.cliperx.com'].includes(url.hostname) && (!url.port || url.port === '443') || localOrigin)
    && !url.username && !url.password, 'Package must use an approved HTTPS origin');
  assert(/^[0-9a-f]{64}$/.test(entry.sha256), 'Invalid SHA256');
  const source = new URL(entry.sourceURL);
  const localSource = packageOrigin && ['localhost', '127.0.0.1', '[::1]'].includes(new URL(packageOrigin).hostname)
    && source.origin === new URL(packageOrigin).origin;
  assert((source.protocol === 'https:' || localSource) && !source.username && !source.password, 'Source URL must use HTTPS');
  if (entry.metadata != null) entry.metadata = validateMetadata(entry.metadata, { assetOrigin: packageOrigin });
  return entry;
}

/** API 5 keeps setting values as strings for compatibility with existing scripts. */
export function validateFieldValue(field, value) {
  const type = field.type ?? 'text';
  assert(bounded(value, type === 'secret' ? 4096 : 500), `Invalid value for ${field.key}`);
  if (type === 'secret') return value;
  if (field.required) assert(value.trim().length > 0, `Please fill ${field.title}`);
  if (!value && !field.required) return value;
  if (type === 'toggle') assert(['true', 'false'].includes(value), `Invalid toggle ${field.key}`);
  if (type === 'select') assert(field.options.some(option => option.value === value), `Invalid option ${field.key}`);
  if (type === 'number') {
    const number = Number(value);
    assert(/^[+-]?(?:\d+(?:\.\d*)?|\.\d+)(?:[eE][+-]?\d+)?$/.test(value.trim()) && Number.isFinite(number)
      && (field.min == null || number >= field.min) && (field.max == null || number <= field.max), `Invalid number ${field.key}`);
  }
  return value;
}
export function validateField(field, apiVersion = 5) {
  const type = field.type ?? 'text';
  assert(['text', 'multiline', 'number', 'select', 'toggle', 'secret'].includes(type), 'Unsupported field type');
  assert(apiVersion >= 5 || [field.type, field.options, field.min, field.max].every(value => value == null), 'Typed fields require API 5');
  assert(type !== 'secret' || apiVersion >= 13 && field.default === '' && field.required !== true, 'Secret fields require API 13 and no default');
  assert(field.required == null || typeof field.required === 'boolean', 'Invalid required field');
  assert(field.placeholder == null || bounded(field.placeholder, 120), 'Invalid placeholder');
  for (const name of ['min', 'max']) assert(field[name] == null || type === 'number' && Number.isFinite(field[name]), 'Invalid numeric bounds');
  assert(field.min == null || field.max == null || field.min <= field.max, 'Invalid numeric range');
  if (type === 'select') {
    assert(Array.isArray(field.options) && field.options.length > 0 && field.options.length <= 20
      && new Set(field.options.map(option => option.value)).size === field.options.length
      && field.options.every(option => bounded(option.value, 500, 1) && bounded(option.title, 60, 1)), 'Invalid select options');
  } else assert(field.options == null, 'Options require a select field');
  // Empty required defaults are allowed so users can fill the form after installation.
  validateFieldValue({ ...field, required: false }, field.default);
  return field;
}
export function validateBlocks(blocks) {
  assert(Array.isArray(blocks) && blocks.length <= 12, 'At most 12 content blocks');
  for (const block of blocks) {
    assert(block && ['text', 'list', 'table'].includes(block.type), 'Unsupported content block');
    assert(block.title == null || bounded(block.title, 80), 'Invalid block title');
    if (block.type === 'text') assert(bounded(block.text, 8000), 'Invalid text block');
    if (block.type === 'list') assert(Array.isArray(block.items) && block.items.length <= 50 && block.items.every(item => bounded(item, 500)), 'Invalid list block');
    if (block.type === 'table') assert(Array.isArray(block.columns) && block.columns.length >= 1 && block.columns.length <= 6
      && block.columns.every(value => bounded(value, 80)) && Array.isArray(block.rows) && block.rows.length <= 50
      && block.rows.every(row => Array.isArray(row) && row.length === block.columns.length && row.every(value => bounded(value, 500))), 'Invalid table block');
  }
}

/** API 6. Author defaults and instance overrides use the same bounded vocabulary. */
export function validateImage(value) {
  assert(typeof value === 'string' && value.length <= 699100, 'Image exceeds 512 KB');
  const match = /^data:image\/(png|jpeg);base64,([A-Za-z0-9+/]+={0,2})$/.exec(value);
  assert(match, 'Use an embedded PNG or JPEG image');
  const bytes = Buffer.from(match[2], 'base64');
  assert(bytes.length > 0 && bytes.length <= 524288 && bytes.toString('base64') === match[2], 'Invalid image encoding or size');
  const valid = match[1] === 'png' ? bytes.length >= 24 && bytes.subarray(0, 8).equals(Buffer.from([137,80,78,71,13,10,26,10]))
    : bytes.length >= 4 && bytes[0] === 255 && bytes[1] === 216 && bytes[2] === 255;
  assert(valid, 'Image contents do not match PNG/JPEG');
  return bytes;
}
export function validateAppearance(value) {
  assert(value && typeof value === 'object' && !Array.isArray(value), 'Invalid appearance');
  const choices = { iconSource: ['symbol','image'], background: ['theme','solid','gradient','image'], foreground: ['automatic','light','dark'],
    font: ['system','rounded','serif','monospaced'], textSize: ['small','medium','large'],
    weight: ['regular','medium','semibold','bold'], layout: ['standard','centered','value'], animation: ['none','numeric','pulse'] };
  const keys = [...Object.keys(choices), 'icon', 'iconImage', 'backgroundImage', 'color', 'secondaryColor', 'backgroundOpacity'];
  assert(Object.keys(value).every(key => keys.includes(key) && typeof value[key] === 'string'), 'Unknown appearance field or invalid value');
  for (const [key, options] of Object.entries(choices)) if (value[key] != null) assert(options.includes(value[key]), `Invalid appearance ${key}`);
  if (value.backgroundOpacity != null) assert(/^(?:0(?:\.[0-9]+)?|1(?:\.0+)?)$/.test(value.backgroundOpacity), 'Background opacity must be 0...1');
  if (value.icon != null) assert(bounded(value.icon, 80, 1), 'Invalid appearance icon');
  for (const key of ['color','secondaryColor']) if (value[key] != null) assert(/^#[0-9a-fA-F]{6}$/.test(value[key]), 'Use #RRGGBB colors');
  for (const key of ['iconImage','backgroundImage']) if (value[key] != null) {
    if (value[key].startsWith('asset:')) assert(validKey(value[key].slice(6)), 'Invalid asset reference');
    else validateImage(value[key]);
  }
  assert(value.background !== 'image' || value.backgroundImage, 'Image backgrounds need backgroundImage');
  return value;
}
export function validateAssets(manifest, assets) {
  if (assets == null) assets = {};
  assert(assets && typeof assets === 'object' && !Array.isArray(assets) && Object.keys(assets).length <= 8, 'Invalid assets');
  assert(Object.keys(assets).length === 0 || manifest.apiVersion >= 6, 'Assets require API 6');
  let total = 0;
  for (const [key, value] of Object.entries(assets)) { assert(validKey(key), 'Invalid asset name'); total += validateImage(value).length; }
  assert(total <= 1048576, 'Combined assets exceed 1 MB');
  for (const key of ['iconImage','backgroundImage']) {
    const reference = manifest.appearance?.[key];
    if (reference?.startsWith('asset:')) assert(Object.hasOwn(assets, reference.slice(6)), 'Missing appearance asset');
  }
  return assets;
}

/** API 7 native layout nodes. All business rules stay in the package. */
export function validateSurface(root, apiVersion = 8) {
  const ids = new Set(); let count = 0;
  const validID = id => typeof id === 'string' && id.length <= 120 && /^[A-Za-z][A-Za-z0-9_.-]*$/.test(id);
  function visit(n, depth) {
    assert(n && typeof n === 'object' && !Array.isArray(n) && depth <= 10 && ++count <= 80
      && validID(n.id) && !ids.has(n.id), 'Invalid or duplicate surface node: '+n?.id+' ('+count+')'); ids.add(n.id);
    assert(['column','row','split','text','icon','input','editor','list','button','menu','spacer','divider','heatmap','segmented','toggle','ranking','scroll','image','flow','countdown','progress','checklist','imageGrid'].includes(n.kind), 'Unsupported surface node');
    assert(apiVersion >= 16 || n.background == null && n.fontDesign == null && n.submitEvent == null, 'Surface appearance and submit events require API 16');
    assert(n.fontDesign == null || ['system','rounded','serif','monospaced'].includes(n.fontDesign), 'Invalid surface font design');
    assert(n.submitEvent == null || n.kind === 'input' && validKey(n.submitEvent), 'Submit events require a single-line input and valid event key');
    if (n.background != null) {
      const b = n.background;
      const validColor = value => typeof value === 'string' && /^#[0-9a-fA-F]{6}$/.test(value);
      assert(b && typeof b === 'object' && !Array.isArray(b)
        && Object.keys(b).every(key => ['kind','color','secondaryColor','image','opacity','imageFit','foreground'].includes(key)), 'Invalid surface background fields');
      assert(b.opacity == null || Number.isFinite(b.opacity) && b.opacity >= 0 && b.opacity <= 1, 'Invalid surface background opacity');
      assert(b.foreground == null || ['automatic','light','dark'].includes(b.foreground), 'Invalid surface background foreground');
      if (b.kind === 'solid') assert(validColor(b.color) && b.secondaryColor == null && b.image == null && b.imageFit == null, 'Solid backgrounds require one color');
      else if (b.kind === 'gradient') assert(validColor(b.color) && validColor(b.secondaryColor) && b.image == null && b.imageFit == null, 'Gradient backgrounds require two colors');
      else if (b.kind === 'image') assert(validResourceReference(b.image) && b.color == null && b.secondaryColor == null
        && (b.imageFit == null || ['cover','contain'].includes(b.imageFit)), 'Image backgrounds require a resource');
      else assert(false, 'Unsupported surface background kind');
    }
    assert(apiVersion >= 14 || n.imageSequence == null && n.pixelated == null, 'Image sequences require API 14');
    assert(n.pixelated == null || n.kind === 'image' && typeof n.pixelated === 'boolean', 'Invalid pixelated image');
    if (n.imageSequence != null) {
      const s = n.imageSequence;
      assert(n.kind === 'image' && typeof n.image === 'string' && n.image.startsWith('asset:')
        && s && typeof s === 'object' && !Array.isArray(s)
        && Number.isInteger(s.columns) && s.columns >= 1 && s.columns <= 16
        && Number.isInteger(s.rows) && s.rows >= 1 && s.rows <= 16
        && Array.isArray(s.frames) && s.frames.length >= 1 && s.frames.length <= 12
        && s.frames.every(i => Number.isInteger(i) && i >= 0 && i < s.columns * s.rows)
        && Number.isInteger(s.frameMilliseconds) && s.frameMilliseconds >= 100 && s.frameMilliseconds <= 2000
        && (s.loop == null || typeof s.loop === 'boolean'), 'Invalid image sequence');
    }
    assert(apiVersion >= 12 || !['checklist','imageGrid'].includes(n.kind) && n.secondaryEvent==null && !(n.items??[]).some(r=>r.disabled!=null||r.badge!=null||r.group!=null),'File surfaces require API 12');
    assert(apiVersion >= 10 || !['countdown','progress'].includes(n.kind) && n.progress == null && n.segments == null && n.countdownTo == null && n.transitionKey == null && !(n.items ?? []).some(r=>r.image != null), 'Timer surfaces require API 10');
    assert(n.countdownTo == null || n.kind === 'countdown' && typeof n.countdownTo === 'string' && /T.*Z$/.test(n.countdownTo) && Number.isFinite(Date.parse(n.countdownTo)), 'Invalid surface deadline');
    assert(n.kind !== 'countdown' || n.countdownTo != null, 'Countdown requires a deadline');
    assert(n.transitionKey == null || bounded(n.transitionKey,120), 'Invalid transition key');
    assert(n.progress == null || n.kind==='progress' && Number.isFinite(n.progress) && n.progress>=0 && n.progress<=1, 'Invalid surface progress');
    assert(n.segments == null || n.kind==='progress' && Number.isInteger(n.segments) && n.segments>=1 && n.segments<=12, 'Invalid progress segments');
    assert(n.kind!=='progress' || n.progress!=null, 'Progress requires a value');
    assert(apiVersion >= 9 || !['image','flow'].includes(n.kind) && n.collapseWidth == null && n.image == null && n.imageFit == null && n.rowAlignment == null && n.metaPlacement == null, 'Images require API 9');
    assert(n.collapseWidth == null || n.kind === 'flow' && Number.isFinite(n.collapseWidth) && n.collapseWidth >= 240 && n.collapseWidth <= 1200, 'Invalid collapse width');
    assert(n.metaPlacement == null || ['list','checklist'].includes(n.kind) && ['trailing','below'].includes(n.metaPlacement), 'Invalid list meta placement');
    assert(n.rowAlignment == null || ['row','flow'].includes(n.kind) && ['top','center','bottom'].includes(n.rowAlignment), 'Invalid row alignment');
    assert(n.image == null || n.kind === 'image' && validResourceReference(n.image), 'Invalid image reference');
    assert(n.kind !== 'image' || validResourceReference(n.image) || n.event && bounded(n.label,100,1), 'Images need a resource or explicit action');
    assert(n.imageFit == null || n.kind === 'image' && ['cover','contain'].includes(n.imageFit), 'Invalid image fit');
    for (const [key, max] of Object.entries({ text:200000, value:200000, label:100, symbol:80, placeholder:200, confirmation:300 }))
      assert(n[key] == null || bounded(n[key], max), `Invalid surface ${key}`);
    assert(n.event == null || validKey(n.event), 'Invalid surface event');
    assert(n.style == null || ['title','heading','body','caption','secondary','sidebar','surface','badge','chrome','field','warning','error','keycap'].includes(n.style), 'Invalid surface style');
    assert(n.variant == null || ['primary','quiet','icon','destructive'].includes(n.variant), 'Invalid surface button');
    assert(n.alignment == null || ['leading','center','trailing'].includes(n.alignment), 'Invalid surface alignment');
    assert(n.weight == null || ['regular','medium','semibold','bold'].includes(n.weight), 'Invalid surface weight');
    for (const [key, min, max] of [['width',24,1200],['maxWidth',24,1200],['fontSize',9,40],['height',1,800],['padding',0,32],['spacing',0,32],['maxLength',1,200000]])
      assert(n[key] == null || Number.isFinite(n[key]) && n[key] >= min && n[key] <= max && (key !== 'maxLength' || Number.isInteger(n[key])), `Invalid surface ${key}`);
    for (const key of ['selected','disabled','focus','grow','showValues']) assert(n[key] == null || typeof n[key] === 'boolean', `Invalid surface ${key}`);
    if (['input','editor','button','list','heatmap','segmented','ranking','toggle','checklist','imageGrid'].includes(n.kind)) assert(n.event && n.label, 'Interactive nodes need label and event');
    if (['input','editor'].includes(n.kind)) assert((n.value ?? '').length <= (n.maxLength ?? (n.kind === 'input' ? 300 : 200000)), 'Input exceeds maxLength');
    assert(n.children == null || ['column','row','split','menu','scroll','flow'].includes(n.kind) && Array.isArray(n.children), 'Invalid surface children');
    assert(!['split','flow'].includes(n.kind) || n.children?.length === 2, 'Split needs two children');
    if (n.kind === 'icon') assert(n.symbol, 'Icon needs symbol');
    if (n.kind === 'menu') assert(n.label && n.children?.length && n.children.every(x=>['button','divider'].includes(x.kind)), 'Menu needs label and action items');
    assert(n.items == null || ['list','segmented','ranking','checklist','imageGrid'].includes(n.kind) && Array.isArray(n.items), 'Invalid surface items');
    assert(apiVersion >= 8 || !['heatmap','segmented','ranking','toggle','scroll'].includes(n.kind)
      && n.tint == null && n.foreground == null && n.cornerRadius == null && n.cells == null
      && !['chrome','field','warning','error','keycap'].includes(n.style), 'Extended surface requires API 8');
    assert(n.tint == null || ['green','blue','orange'].includes(n.tint), 'Invalid surface tint');
    assert(n.foreground == null || ['primary','secondary','accent','warning','error'].includes(n.foreground), 'Invalid surface foreground');
    assert(n.cornerRadius == null || Number.isFinite(n.cornerRadius) && n.cornerRadius >= 0 && n.cornerRadius <= 24,'Invalid cornerRadius');
    if(n.kind === 'heatmap') {
      assert([n.canvasWidth,n.canvasHeight].every(v=>Number.isFinite(v)&&v>=.1&&v<=1000),'Invalid map extent');
      assert(Array.isArray(n.cells)&&n.cells.length<=256&&new Set(n.cells.map(c=>c.id)).size===n.cells.length,'Invalid map cells');
      for(const c of n.cells) assert(validID(c.id)&&bounded(c.label,40,1)&&(c.detail==null||bounded(c.detail,200))
        &&[c.x,c.y,c.width,c.height].every(Number.isFinite)&&c.x>=0&&c.y>=0&&c.width>0&&c.height>0
        &&c.x+c.width<=n.canvasWidth+.001&&c.y+c.height<=n.canvasHeight+.001
        &&(c.value==null||Number.isFinite(c.value)&&c.value>=0&&c.value<=Number.MAX_SAFE_INTEGER)
        &&(c.selected==null||typeof c.selected==='boolean'),'Invalid map cell');
    } else assert(n.cells==null&&n.canvasWidth==null&&n.canvasHeight==null&&n.showValues==null,'Map fields require heatmap');
    if(n.kind==='scroll') assert(n.children?.length===1,'Scroll needs one child');
    if(n.kind==='segmented') assert((n.items?.length??0)<=12,'Too many segments');
    assert(n.secondaryEvent==null || ['checklist','imageGrid'].includes(n.kind) && validKey(n.secondaryEvent),'Invalid secondary event');
    const rows=n.items ?? []; assert(rows.length <= 1000 && new Set(rows.map(x=>x.id)).size === rows.length, 'Invalid surface row count');
    for (const row of rows) assert(validID(row.id) && bounded(row.title,160) && (row.subtitle == null || bounded(row.subtitle,300))
      && (row.meta == null || bounded(row.meta,80)) && (row.symbol == null || bounded(row.symbol,80))
      && (row.disabled == null || typeof row.disabled==='boolean') && (row.badge == null || bounded(row.badge,40)) && (row.group == null || bounded(row.group,80))
      && (row.selected == null || typeof row.selected === 'boolean') && (row.progress == null || Number.isFinite(row.progress) && row.progress>=0 && row.progress<=1), 'Invalid surface row');
    assert((n.items ?? []).every(row=>row.image == null || apiVersion >= 10 && validResourceReference(row.image)), 'Invalid list image');
    for (const child of n.children ?? []) visit(child, depth+1);
  }
  visit(root,0); return root;
}
export function validateModelRequest(value) {
  assert(typeof value === 'string' && Buffer.byteLength(value) <= 131072, 'Model request exceeds 128 KiB');
  const request = JSON.parse(value);
  const required = ['requestID', 'sourceID', 'sourceFingerprint', 'input', 'instruction', 'event'];
  assert(request && typeof request === 'object' && !Array.isArray(request)
    && required.every(key => Object.hasOwn(request, key))
    && Object.keys(request).every(key => required.includes(key) || key === 'metadata'), 'Invalid model request fields');
  assert(validModelID(request.requestID) && validModelID(request.sourceID) && validKey(request.event), 'Invalid model request identity');
  assert(validModelFingerprint(request.sourceFingerprint), 'Invalid model input fingerprint');
  for (const [key, maximum] of [['input', 32768], ['instruction', 4096]]) {
    assert(typeof request[key] === 'string' && request[key].trim().length > 0
      && Buffer.byteLength(request[key]) <= maximum, `Invalid model ${key}`);
  }
  assert(!Object.hasOwn(request, 'metadata') || typeof request.metadata === 'string'
    && Buffer.byteLength(request.metadata) <= 1024, 'Invalid model metadata');
  return request;
}

export function validateModelResponse(value) {
  assert(typeof value === 'string' && Buffer.byteLength(value) <= 524288, 'Model callback exceeds 512 KiB');
  const response = JSON.parse(value);
  const required = ['requestID', 'sourceID', 'sourceFingerprint', 'status', 'completedAt'];
  assert(response && typeof response === 'object' && !Array.isArray(response)
    && required.every(key => Object.hasOwn(response, key))
    && Object.keys(response).every(key => [...required, 'metadata', 'text', 'error'].includes(key)), 'Invalid model callback fields');
  assert(validModelID(response.requestID) && validModelID(response.sourceID)
    && validModelFingerprint(response.sourceFingerprint), 'Invalid model callback identity');
  assert(typeof response.completedAt === 'string'
    && /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d+)?Z$/.test(response.completedAt)
    && Number.isFinite(Date.parse(response.completedAt))
    && new Date(response.completedAt).toISOString().slice(0, 19) === response.completedAt.slice(0, 19), 'Invalid model completion time');
  assert(!Object.hasOwn(response, 'metadata') || typeof response.metadata === 'string'
    && Buffer.byteLength(response.metadata) <= 1024, 'Invalid model callback metadata');
  if (response.status === 'success') {
    assert(!Object.hasOwn(response, 'error') && typeof response.text === 'string'
      && response.text.trim().length > 0 && Buffer.byteLength(response.text) <= 65536, 'Invalid model result text');
  } else {
    const error = response.error;
    assert(response.status === 'error' && !Object.hasOwn(response, 'text')
      && error && typeof error === 'object' && !Array.isArray(error)
      && Object.keys(error).length === 2 && Object.keys(error).every(key => ['code', 'message'].includes(key))
      && ['unavailable', 'sourceChanged', 'outputTooLarge', 'interrupted', 'failed'].includes(error.code)
      && typeof error.message === 'string' && error.message.trim().length > 0
      && Buffer.byteLength(error.message) <= 500, 'Invalid model result error');
  }
  return response;
}

export function validateFileRequest(value, writing) {
  const request=JSON.parse(value);
  assert(request && typeof request==='object' && !Array.isArray(request), 'Invalid file request');
  if (writing) assert(bounded(request.name,100,1) && !/[\\/]/.test(request.name) && !request.name.startsWith('.')
    && typeof request.content==='string' && Buffer.byteLength(request.content)<=1048576,'Invalid export');
  else assert(validKey(request.event) && Array.isArray(request.types) && request.types.length>0 && request.types.length<=3
    && request.types.every(x=>['json','txt','md'].includes(x)),'Invalid import');
  assert(request.context == null || bounded(request.context,120), 'Invalid photo context');
  return request;
}

export const validMediaReference = value => typeof value === 'string' && /^media:[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(value);
export function validateImageRequest(value) {
  assert(typeof value === 'string' && Buffer.byteLength(value) <= 2048, 'Invalid image request');
  const request = JSON.parse(value);
  assert(request && typeof request === 'object' && !Array.isArray(request) && validKey(request.event), 'Invalid image callback');
  assert(request.context == null || bounded(request.context,120), 'Invalid photo context');
  return request;
}

export const validResourceReference = value => validMediaReference(value) || typeof value === 'string' && value.startsWith('asset:') && validKey(value.slice(6));

export function validateNotificationRequest(value) {
  const n=JSON.parse(value);
  assert(n && typeof n==='object' && !Array.isArray(n) && /^[A-Za-z][A-Za-z0-9_.-]{0,119}$/.test(n.id) && bounded(n.title,80,1) && bounded(n.body,240) && Buffer.byteLength(value)<=4096,'Invalid notification');
  return n;
}
