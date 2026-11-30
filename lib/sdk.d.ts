/** CliperX Widget API 1 through 18. Compile to a standalone widget.js before packing. */
interface WidgetContext {
  /** API18: committed state of this authorized application instance. Optional on older hosts or without state consent. */
  application?: { route: string; active: boolean; suspended: boolean; state?: WidgetApplicationObject; background?: WidgetApplicationBackgroundStatus };
  now: string;
  /** Host-created invocation metadata; does not grant permission. */
  invocation?: { requestID: string; origin: string; operationID: string };
  files?: WidgetFilesContext;
  surface?: { container: 'popover' | 'workspace' };
  timeZoneOffsetMinutes?: number;
  timeZone?: string;
  notifications?: { authorization: 'notDetermined' | 'authorized' | 'denied' };
  /** API 15, modelGeneration only. Host-managed choices; no endpoints or credentials. */
  model?: { sources: WidgetModelSource[] };
  viewport?: { width: number; height: number };
  keyboard?: { status: 'off'|'permission'|'running'|'paused'|'limited'|'unavailable'|'error';
    days: Record<string,Record<string,number>>; today: string; startedAt: string; error: string; enabled: boolean; paused: boolean };

  settings: Record<string, string>;
  state: Record<string, unknown>;
  /** API17. Host-owned dataset snapshots, at most 100 recent records each and 256 KiB combined. */
  datasets?: Record<string, { records: { messageID: string; receivedAt: string; record: Record<string, string | number | boolean> }[]; totalCount: number; truncated: boolean }>;
  data: Record<string, any>;
  errors: Record<string, string>;
  dataUpdatedAt?: Record<string, string>;
  /** API 3 capability snapshots and subscriptions. */
  power?: { mode: 'automatic' | 'manual' | 'off'; active: boolean; running: number;
    lidEnabled: boolean; lidActive: boolean; authorizing: boolean; error: string; helperAvailable: boolean };
  music?: { title: string; artist: string; isPlaying: boolean };
  agent?: { count: number; running: number; unread: number };
  metrics?: {
    cpuPercent?: number; memoryUsedBytes?: number; memoryTotalBytes?: number; downloadMBps?: number; uploadMBps?: number;
    diskReadMBps?: number; diskWriteMBps?: number; diskTotal?: number; diskAvailable?: number; batteryPercent?: number|null; batteryCharging?: boolean;
    thermalPressure?: 'nominal'|'fair'|'serious'|'critical'|'unknown';
    loadAverage1?: number; loadAverage5?: number; loadAverage15?: number;
    batteryHealthPercent?: number; batteryCycleCount?: number; gpuUsagePercent?: number;
    temperatureC?: number; gpuTemperatureC?: number; fanRPM?: number; fanMaxRPM?: number; powerW?: number;
    available?: string[]; unavailable?: string[];
  };
  capabilities?: string[];
  processSummary?: { cpu: { pid: number; name: string; cpuPercent: number; memoryBytes: number }[];
    memory: { pid: number; name: string; cpuPercent: number; memoryBytes: number }[] };
  networkInfo?: { localIP: string; vpnActive: boolean; interfaces: { name: string; address: string }[]; wifiSSID?: string };
  deviceInfo?: { screens: { name: string; width: number; height: number; scale: number }[];
    audioOutputs: { name: string; default: boolean }[] };
  frontmostApp?: { name: string; bundleID: string };
  clipboard?: { total: number; byType: Record<string, number>; todayCount: number; sampled: number;
    lastUpdated?: string; lastItem?: { type: string; text: string; timestamp: string }; error?: string };
  calendar?: { authorized: boolean; error?: string;
    nextEvent?: { title: string; start: string; end: string; calendar: string; allDay: boolean };
    todayEvents?: { title: string; start: string; end: string; calendar: string; allDay: boolean }[] };
  localData?: Record<string, { name: string; bytes: number; modifiedAt: string;
    type?: 'json'|'csv'|'text'; json?: any; rows?: string[][]; text?: string; error?: string }>;
  reminders?: { authorized: boolean; error?: string; due: { title: string; due: string; list: string }[]; count?: number };
  /** API 2. Only metadata crosses into scripts. Material text stays in native UI. */
  contextPack?: { count: number; imageCount: number; hasConversation: boolean; estimatedTokens: number; shortened: number; unavailable: number };
  textProcessing?: { appleAvailable: boolean; actionTitle?: string; busy?: boolean };
  aiUsage?: {
    status: 'ready' | 'stale' | 'unavailable';
    provider?: 'codex' | 'claude';
    updatedAt?: string;
    refreshing?: boolean;
    refreshNote?: string;
    error?: string;
    windows?: { label: string; usedPercent: number; resetsAt?: string; windowMinutes?: number }[];
  };
  /** API 2. The shared native basket owns its content and paste actions. */
  collectionBasket?: { count: number; autoCollect: boolean; isOpen: boolean; isPasting: boolean };
}
interface WidgetView {
  title: string;
  value: string;
  /** API 9 instance-owned photo reference. */
  image?: string;
  coverText?: { caption: string; value: string };
  compactTitle?: string;
  subtitle?: string;
  symbol?: string;
  progress?: number;
  series?: number[];
  countdownTo?: string;
  deadline?: { id: string; at: string; event: string };
  activity?: WidgetIslandActivity;
  details?: { label: string; value: string }[];
  readings?: { label: string; value: string }[];
  actions?: { id: string; title: string; usesCachedData?: boolean; group?: string }[];
  primaryAction?: string;
  surface?: WidgetSurfaceNode;
  blocks?: ({ type: 'text'; title?: string; text: string }
    | { type: 'list'; title?: string; items: string[] }
    | { type: 'table'; title?: string; columns: string[]; rows: string[][] })[];
}
type WidgetEffect = { type: 'files.engine' | 'files.authorize' | 'files.revoke' | 'files.scan' | 'files.cancel' | 'files.query' | 'files.apply' | 'files.restore' | 'files.reveal' | 'files.inspect' | 'files.system' | 'files.terminate'; value: string }
  | { type: 'power.setMode'; value: 'automatic' | 'manual' | 'off' }
  | { type: 'power.toggleLid'; value: '' }
  | { type: 'openURL' | 'clipboard.write' | 'file.save' | 'file.open' | 'image.open' | 'keyboard.authorize' | 'keyboard.setPaused' | 'keyboard.retry' | 'surface.close' | 'surface.open' | 'notification.authorize' | 'notification.post'; value: string }
  | { type: 'tool.open' | 'context.prepare' | 'text.process' | 'aiUsage.refresh' | 'basket.open' | 'music.playPause' | 'music.previous' | 'music.next' | 'agent.open'; value: '' }
  | { type: 'system.volume' | 'system.brightness'; value: string }
  | { type: 'system.mute' | 'system.darkMode'; value: 'on' | 'off' | 'toggle' }
  | { type: 'system.openApp' | 'shortcut.run'; value: string }
  /** API 15. JSON.stringify(WidgetModelRequest), only from an explicit user action. */
  | { type: 'model.request' | 'exec.request' | 'application.request'; value: string };
/** API17. Only a declared fixed task ID crosses into the host; programs and grants stay private. */
interface WidgetExecRequest { requestID: string; taskID: string }
declare function defineWidget(definition: {
  render(context: WidgetContext): WidgetView;
  onEvent?(event: WidgetSurfaceEvent, context: WidgetContext): { state?: Record<string, unknown>; effects?: WidgetEffect[] };
  onAction?(action: string, context: WidgetContext): { state?: Record<string, unknown>; effects?: WidgetEffect[] };
}): void;

/** API 11. The host chooses presentation, priority, lifecycle and the native clock. */
interface WidgetIslandActivity {
  id: string;
  runId: string;
  template: 'timer' | 'progress' | 'summary';
  /** Summary-only. false allows a notice without a persistent automatic summary. */
  summaryVisible?: boolean;
  /** Summary-only expiry; host withdraws it without a visible document or polling script. */
  validUntil?: string;
  progress?: number;
  /** waiting is pending input; a finished segment uses completed even if the next segment is manual.
   * Completed/failed results leave automatic rotation after their notice, but remain accessible. */
  state: 'running' | 'paused' | 'waiting' | 'completed' | 'failed' | 'active';
  title: string;
  value?: string;
  icon?: string;
  clock?: { deadlineId?: string; durationSeconds: number; remainingSeconds?: number };
  open: { container: 'popover' | 'workspace'; event?: string };
  actions?: { id: string; label: string; symbol: 'pause.fill' | 'play.fill' | 'stop.fill'; placement: 'inline' }[];
  attention?: { key: string; reason: 'needsInput' | 'failed' | 'completed' | 'information'; title?: string; value?: string; icon?: string };
}

interface WidgetPresentation {
  card: 'standard' | 'metric' | 'music' | 'basket' | 'agent' | 'ccswitch';
  workspace?: 'app' | 'tool' | 'context' | 'text' | 'basket' | 'agent';
  metric?: 'cpu' | 'memory' | 'network' | 'battery' | 'disk' | 'clock';
  multipleInstances?: boolean;
  workspaceHeight?: number;
  islandActivity?: boolean;
  compactCountdown?: boolean; popover?: boolean; popoverWidth?: number; popoverHeight?: number;
}

interface WidgetPermissions {
  network?: string[];
  openURL?: boolean;
  clipboardWrite?: boolean;
  systemMetrics?: boolean;
  keyboardUsage?: boolean;
  contextPreparation?: boolean;
  textProcessing?: boolean;
  aiUsage?: boolean;
  collectionBasket?: boolean;
  musicControl?: boolean;
  agentConversations?: boolean;
  providerConfiguration?: boolean;
  powerManagement?: boolean;
  fileRead?: boolean;
  fileWrite?: boolean;
  imageImport?: boolean;
  notifications?: boolean;
  /** API 15 standard app workspace. Allows explicit requests through host-managed model sources. */
  modelGeneration?: boolean;
  nativeEngines?: string[]; fileAccess?: boolean; fileManagement?: boolean; filePermanentDelete?: boolean; processControl?: boolean;
  metrics?: ('cpu'|'memory'|'network'|'disk'|'battery'|'thermal'|'temperature'|'gpuTemperature'|'fan'|'power'|'batteryHealth'|'load'|'gpu')[];
  calendar?: ('nextEvent'|'todayEvents')[];
  reminders?: 'due'[];
  clipboardRead?: ('summary'|'lastItem')[];
  localData?: boolean;
  actions?: ('volume'|'mute'|'darkMode'|'brightness'|'openApp')[];
  shortcuts?: boolean;
  networkInfo?: boolean;
  processSummary?: boolean;
  deviceInfo?: boolean;
  frontmostApp?: boolean;
  http?: { methods?: ('GET'|'POST')[]; secrets?: string[] };
}
interface WidgetCatalogMetadata {
  category?: 'clipboard' | 'ai' | 'productivity' | 'system' | 'monitor' | 'developer' | 'content' | 'lifestyle' | 'other';
  tags?: string[];
  screenshots?: string[];
  readme?: string;
  changelog?: string;
  minAppVersion?: string;
  feedbackURL?: string;
}

/** API 4. The native host owns input selection, task parameters and execution. */
interface WidgetTaskDefinition {
  /** API 5: model uses the installer’s native provider settings; currently text only. */
  execution?: 'codex' | 'model';
  input: { types: ('text' | 'image')[]; minItems: number; maxItems: number };
  parameters: WidgetField[];
  prompt: string;
  output: { format: 'markdown' };
}
interface WidgetPlatformRecordProperty { type: 'string' | 'number' | 'integer' | 'boolean'; maxLength?: number; minimum?: number; maximum?: number }
interface WidgetPlatformRecordSchema { type: 'object'; properties: Record<string, WidgetPlatformRecordProperty>; required?: string[]; additionalProperties: false }
interface WidgetPlatformDataset { id: string; title?: string; recordSchema: WidgetPlatformRecordSchema; maxRecords: number }
interface WidgetPlatformOperation {
  id: string; title?: string; eventID: string; origins: ('user' | 'schedule' | 'agent' | 'ingress')[];
  effects: (WidgetEffect['type'] | 'exec.request')[]; localExecutionTaskID?: string;
}
/** A default daily schedule. This never enables a job without the installer's choice. */
interface WidgetPlatformSchedule { id: string; title?: string; operationID: string; hour: number; minute: number; timeZone: string }
interface WidgetLocalExecutionTask { id: string; title?: string; arguments: string[]; stdin?: string; timeoutSeconds: number; maxOutputBytes: number }
interface WidgetPlatformDefinition {
  datasets?: WidgetPlatformDataset[]; operations: WidgetPlatformOperation[];
  schedules?: WidgetPlatformSchedule[]; localExecution?: WidgetLocalExecutionTask[];
}
interface WidgetManifest {
  localSources?: { id: string; label: string; types: ('text'|'json'|'csv')[]; maxBytes?: number }[];
  id: string;
  name: string;
  version: string;
  apiVersion: 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 | 9 | 10 | 11 | 12 | 13 | 14 | 15 | 16 | 17 | 18;
  author: string;
  description: string;
  license: string;
  symbol: string;
  sizes: ('small' | 'wide')[];
  refreshSeconds: number;
  permissions: WidgetPermissions;
  settings?: WidgetField[];
  sources?: Record<string, { url: string; method?: 'GET' | 'POST'; headers?: Record<string, string>; body?: string }>;
  appearance?: WidgetAppearance;
  presentation?: WidgetPresentation;
  subscriptions?: ('metrics' | 'music' | 'agent' | 'context' | 'text' | 'basket' | 'power' | 'keyboard' | 'files')[];
  task?: WidgetTaskDefinition;
  platform?: WidgetPlatformDefinition;
  application?: WidgetApplicationDefinition;
}

/** API18 package text resources; card rendering still uses the standalone script. */
interface WidgetPackage { formatVersion: 1; manifest: WidgetManifest; script: string; assets?: Record<string, string>; webFiles?: Record<string, string> }
type WidgetApplicationCapability = 'state' | 'records' | 'attachments' | 'network' | 'timers' | 'events' | 'navigation' | 'resources' | 'location' | 'background' | 'notifications';
type WidgetApplicationDefinition = { runtime: 'web'; entry: string; capabilities: WidgetApplicationCapability[] }
  | { runtime: 'native'; entry?: string; capabilities: WidgetApplicationCapability[] };
type WidgetApplicationJSON = null | boolean | number | string | WidgetApplicationJSON[] | { [key: string]: WidgetApplicationJSON };
type WidgetApplicationObject = { [key: string]: WidgetApplicationJSON };
type WidgetApplicationMethod = 'state.get' | 'state.set' | 'records.list' | 'records.get' | 'records.create' | 'records.update' | 'records.remove'
  | 'attachments.list' | 'attachments.choose' | 'attachments.read' | 'attachments.write' | 'attachments.remove' | 'attachments.export'
  | 'network.fetch' | 'network.openStream' | 'network.closeStream' | 'network.sendStream' | 'network.cancel'
  | 'timers.set' | 'timers.clear' | 'events.subscribe' | 'events.unsubscribe' | 'events.emit'
  | 'location.current' | 'background.configure' | 'background.remove' | 'background.status' | 'notifications.status' | 'notifications.authorize'
  | 'navigation.push' | 'navigation.replace' | 'navigation.back' | 'navigation.get' | 'navigation.openExternal' | 'resources.usage' | 'resources.suspend';
interface WidgetApplicationBridgeRequest { id: string; method: WidgetApplicationMethod; params?: WidgetApplicationObject; sessionID?: string; epoch?: string }
type WidgetApplicationBridgeResponse = { id: string } & ({ result: WidgetApplicationJSON; error?: never } | { result?: never; error: { code: string; message: string } });
interface WidgetApplicationBridgeEvent { type: string; data: WidgetApplicationJSON }
interface WidgetApplicationRecord { id: string; value: WidgetApplicationObject; createdAt: string; updatedAt: string }
interface WidgetApplicationAttachment { ref: string; name: string; mimeType: string; size: number }
interface WidgetApplicationLocation {
  latitude: number; longitude: number; accuracyMeters: number; timestamp: number;
  city: string | null; region: string | null; country: string | null; countryCode: string | null; timezone: string | null;
  coarse: true;
}
interface WidgetApplicationNetworkRequest { url: string; method?: 'GET' | 'POST' | 'PUT' | 'PATCH' | 'DELETE'; headers?: Record<string, string>; body?: string; timeoutSeconds?: number; requestID?: string }
interface WidgetApplicationStreamRequest { id: string; url: string; format: 'sse' | 'ndjson' | 'websocket'; method?: 'GET' | 'POST'; headers?: Record<string, string>; body?: string; timeoutSeconds?: number }
interface WidgetApplicationBackgroundJob {
  id: string; key: string; intervalSeconds: number;
  response: { status: number; headers: Record<string,string>; body: string } | null;
  fetchedAt: number | null; nextRunAt: number; lastError: string | null;
}
interface WidgetApplicationBackgroundStatus { jobs: Record<string,WidgetApplicationBackgroundJob> }
interface WidgetApplicationClient {
  readonly apiVersion: 18;
  invoke(method: WidgetApplicationMethod, params?: WidgetApplicationObject): Promise<WidgetApplicationJSON>;
  /** Local listener only. Custom app.* subscriptions use events.subscribe explicitly. */
  on(type: string, handler: (data: WidgetApplicationJSON) => void): () => void;
  state: { get(): Promise<WidgetApplicationObject>; set(value: WidgetApplicationObject): Promise<WidgetApplicationObject> };
  /** One foreground request. Timestamp is epoch milliseconds; unavailable placemark fields are null. */
  location: { current(): Promise<WidgetApplicationLocation> };
  /** Host App running only; persistent, bounded GET JSON observation. Hiding Web does not stop opted-in jobs. */
  background: {
    configure(params: { id: string; key: string; intervalSeconds: number; request: { url: string; method?: 'GET' } }): Promise<WidgetApplicationBackgroundJob>;
    remove(params: { id: string }): Promise<WidgetApplicationJSON>;
    status(params: { id: string }): Promise<WidgetApplicationBackgroundJob | null>;
    status(): Promise<WidgetApplicationBackgroundStatus>;
  };
  notifications: { status(): Promise<{ authorization: 'authorized' | 'denied' | 'notDetermined' }>; authorize(): Promise<{ authorization: 'authorized' | 'denied' | 'notDetermined' }> };
  records: {
    list(params: { collection: string; offset?: number; limit?: number; where?: WidgetApplicationObject; sort?: { field: string; direction: 'asc' | 'desc' } }): Promise<{ items: WidgetApplicationRecord[]; total: number; offset: number; limit: number; nextOffset: number; hasMore: boolean }>;
    get(params: { collection: string; id: string }): Promise<WidgetApplicationRecord | null>;
    create(params: { collection: string; id?: string; value: WidgetApplicationObject }): Promise<WidgetApplicationRecord>;
    update(params: { collection: string; id: string } & ({ value: WidgetApplicationObject; patch?: never } | { value?: never; patch: WidgetApplicationObject })): Promise<WidgetApplicationRecord>;
    remove(params: { collection: string; id: string }): Promise<{ removed: boolean }>;
  };
  attachments: {
    list(params?: { offset?: number; limit?: number }): Promise<{ items: WidgetApplicationAttachment[]; total: number; offset: number; limit: number; nextOffset: number; hasMore: boolean }>;
    choose(): Promise<WidgetApplicationAttachment>;
    read(params: { ref: string; offset?: number; length?: number }): Promise<WidgetApplicationAttachment & { base64: string; offset: number; total: number; hasMore: boolean }>;
    write(params: { name?: string; mimeType?: string; base64: string; ref?: string }): Promise<WidgetApplicationAttachment>;
    remove(params: { ref: string }): Promise<{ removed: boolean }>;
    export(params: { ref: string }): Promise<WidgetApplicationJSON>;
  };
  network: {
    fetch(params: WidgetApplicationNetworkRequest): Promise<{ requestID: string; status: number; headers: Record<string, string>; body: string }>;
    openStream(params: WidgetApplicationStreamRequest): Promise<{ id: string; state: string }>;
    closeStream(params: { id: string }): Promise<WidgetApplicationJSON>;
    sendStream(params: { id: string; data: string }): Promise<WidgetApplicationJSON>;
    cancel(params: { id: string }): Promise<WidgetApplicationJSON>;
  };
  timers: { set(params: { id: string; milliseconds: number; repeats?: boolean }): Promise<WidgetApplicationJSON>; clear(params: { id: string }): Promise<WidgetApplicationJSON> };
  events: { subscribe(name: string): Promise<WidgetApplicationJSON>; unsubscribe(name: string): Promise<WidgetApplicationJSON>; emit(name: string, data?: WidgetApplicationJSON): Promise<WidgetApplicationJSON> };
  navigation: { push(path: string): Promise<{ path: string; depth: number }>; replace(path: string): Promise<{ path: string; depth: number }>; back(): Promise<{ path: string; depth: number }>; get(): Promise<{ path: string; depth: number }>; openExternal(params: { url: string }): Promise<{ opened: true }> };
  resources: { usage(): Promise<WidgetApplicationObject>; suspend(): Promise<{ suspended: true }> };
}
interface Window {
  readonly cliperx: WidgetApplicationClient;
  readonly __cliperxHost?: { sessionID: string; epoch: string };
  __cliperxReceive(response: WidgetApplicationBridgeResponse): void;
  __cliperxEvent(event: WidgetApplicationBridgeEvent): void;
}

/** API 5. Values stay strings in context.settings and prompt substitutions. */
interface WidgetField {
  key: string;
  title: string;
  default: string;
  required?: boolean;
  type?: 'text' | 'multiline' | 'number' | 'select' | 'toggle' | 'secret';
  options?: { value: string; title: string }[];
  min?: number;
  max?: number;
  placeholder?: string;
}

/** API 6. Images are asset:ID references; the package embeds assets.json. */
interface WidgetAppearance {
  icon?: string;
  iconSource?: 'symbol' | 'image';
  iconImage?: string;
  background?: 'theme' | 'solid' | 'gradient' | 'image';
  color?: string;
  secondaryColor?: string;
  backgroundImage?: string;
  /** Decimal string 0...1. */
  backgroundOpacity?: string;
  foreground?: 'automatic' | 'light' | 'dark';
  font?: 'system' | 'rounded' | 'serif' | 'monospaced';
  textSize?: 'small' | 'medium' | 'large';
  weight?: 'regular' | 'medium' | 'semibold' | 'bold';
  layout?: 'standard' | 'centered' | 'value';
  animation?: 'none' | 'numeric' | 'pulse';
}

/** API 7. Host-supplied origin distinguishes typed input from an explicit action. */
interface WidgetSurfaceEvent { id: string; value: string; source?: string; origin?: 'input' | 'action' | 'file' | 'timer' | 'navigation' | 'model' | 'schedule' | 'agent' | 'ingress' | 'job' | 'application' | 'applicationBackground'; operationID?: string; island?: { id: string; runId: string; state: WidgetIslandActivity['state']; action: string } }

/** API 15. Sources are selected explicitly from context.model.sources and may become unavailable. */
interface WidgetModelSource { id: string; name: string; execution: 'local' | 'network' }
interface WidgetModelRequest {
  requestID: string;
  sourceID: string;
  /** Fingerprint of the submitted input snapshot, supplied by the component; not provider configuration. */
  sourceFingerprint: string;
  /** Nonblank UTF-8, at most 32 KiB. */
  input: string;
  /** Nonblank UTF-8, at most 4 KiB. */
  instruction: string;
  event: string;
  /** Optional opaque UTF-8, at most 1 KiB; echoed unchanged in the callback. */
  metadata?: string;
}
/** API 15. Parse event.value only when origin === 'model'; the callback must return effects: []. */
type WidgetModelResponse = {
  requestID: string;
  sourceID: string;
  sourceFingerprint: string;
  completedAt: string;
  metadata?: string;
} & ({ status: 'success'; text: string; error?: never }
  | { status: 'error'; text?: never; error: {
    code: 'unavailable' | 'sourceChanged' | 'outputTooLarge' | 'interrupted' | 'failed'; message: string;
  } });
/** API 16: native paint only; image references use asset: or authorized media:. */
type WidgetSurfaceBackground = ({ kind: 'solid'; color: string; secondaryColor?: never; image?: never; imageFit?: never }
  | { kind: 'gradient'; color: string; secondaryColor: string; image?: never; imageFit?: never }
  | { kind: 'image'; image: string; imageFit?: 'cover' | 'contain'; color?: never; secondaryColor?: never })
  & { opacity?: number; foreground?: 'automatic' | 'light' | 'dark' };

interface WidgetSurfaceNode {
  id: string;
  kind: 'column' | 'row' | 'split' | 'text' | 'icon' | 'input' | 'editor' | 'list' | 'button' | 'menu' | 'spacer' | 'divider' | 'heatmap' | 'segmented' | 'toggle' | 'ranking' | 'scroll' | 'image' | 'flow' | 'countdown' | 'progress' | 'checklist' | 'imageGrid';
  countdownTo?: string; transitionKey?: string; progress?: number; segments?: number;
  /** API 14: packaged atlas, up to 12 frames at 0.5–10 fps; host pauses when hidden or motion is reduced. */
  imageSequence?: { columns: number; rows: number; frames: number[]; frameMilliseconds: number; loop?: boolean };
  pixelated?: boolean;
  image?: string; imageFit?: 'cover' | 'contain'; rowAlignment?: 'top' | 'center' | 'bottom'; metaPlacement?: 'trailing' | 'below'; collapseWidth?: number;
  text?: string; label?: string; symbol?: string; value?: string; event?: string; secondaryEvent?: string; placeholder?: string;
  style?: 'title' | 'heading' | 'body' | 'caption' | 'secondary' | 'sidebar' | 'surface' | 'badge' | 'chrome' | 'field' | 'warning' | 'error' | 'keycap';
  variant?: 'primary' | 'quiet' | 'icon' | 'destructive'; confirmation?: string;
  selected?: boolean; disabled?: boolean; focus?: boolean; width?: number; height?: number; padding?: number; spacing?: number; maxLength?: number;
  maxWidth?: number; alignment?: 'leading' | 'center' | 'trailing'; grow?: boolean;
  fontSize?: number; weight?: 'regular' | 'medium' | 'semibold' | 'bold';
  /** API 16. Local surface background; independent of card appearance overrides. */
  background?: WidgetSurfaceBackground;
  /** API 16. */
  fontDesign?: 'system' | 'rounded' | 'serif' | 'monospaced';
  /** API 16, input only. Enter flushes edits before emitting this action. */
  submitEvent?: string;
  tint?: 'green'|'blue'|'orange'; foreground?: 'primary'|'secondary'|'accent'|'warning'|'error'; cornerRadius?: number;
  canvasWidth?: number; canvasHeight?: number; showValues?: boolean;
  cells?: { id:string; label:string; detail?:string; x:number; y:number; width:number; height:number; value?:number|null; selected?:boolean }[];
  children?: WidgetSurfaceNode[];
  items?: { id: string; title: string; subtitle?: string; meta?: string; symbol?: string; image?: string; selected?: boolean; disabled?: boolean; badge?: string; group?: string; progress?: number }[];
}

/** API 12. No file contents are read without an explicit bounded inspection. */
interface WidgetFileEntry {
  id: string; rootID: string; path: string; parent: string; relativePath: string; name: string;
  kind: 'file'|'directory'|'application'|'link'; bytes?: number; modifiedAt: string;
  bundleID?: string; version?: string; running: boolean; protectedReason?: string;
  linkTarget?: string; brokenLink: boolean; fingerprint?: string; photoHash?: string;
  width?: number; height?: number; image?: string; repository?: boolean; childNames?:string[];
}
interface WidgetFilesContext {
  engine?: {available:string[]; busy:boolean; method?:string; error?:string; version?:string; completedAt?:string; results:Record<string, unknown>};
  roots: {id:string; path:string; label:string; bytes?:number; count:number}[];
  topEntries?: WidgetFileEntry[]; overviewPartial?:boolean;
  entries: WidgetFileEntry[]; total:number; offset:number; hasMore:boolean; scannedAt:string; error:string;
  job?: {id:string; type:string; status:string; count:number; total:number; progress:number; message:string; partial:boolean; errors:string[]; operationIDs:string[]};
  operations: {id:string; date:string; kind:string; name:string; path:string; rootID:string; bytes:number; status:string; message:string; entryID?:string}[];
  system: {diskTotal?:number; diskAvailable?:number; cpuCount:number; memoryTotal:number; batteryPercent?:number; charging?:boolean; thermal?:string};
  processes: {pid:number; ppid:number; name:string; cpu:number; memory:number; identity:string; cwd:string; sourcePath?:string; startedAt?:string; actionable:boolean}[];
  inspection?: {id:string; usageKnown:boolean; inUse:boolean; repositoryKnown?:boolean; repositoryDirty?:boolean; repositoryStatus?:string; text?:string};
}
interface WidgetFilesRequest {
  engine?:string; method?:string; arguments?:string;
  label?: string; suggestedPath?: string; roots?: string[]; rootID?:string; photos?:boolean; fingerprints?:boolean; scanAfter?:boolean;
  query?:string; kind?:string; sort?:string; modifiedBefore?:string; parent?:string; prefix?:string; depth?:number; minimumBytes?:number; offset?:number; limit?:number;
  ids?:string[]; mode?:'trash'|'remove'|'link'; sourceID?:string; operationID?:string; pid?:number; identity?:string;
  plan?:{id:string;mode:'trash'|'remove'|'link';sourceID?:string}[]; allowModifiedRepository?:boolean; notify?:boolean;
}
