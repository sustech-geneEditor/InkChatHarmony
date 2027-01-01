// Only SDK boundaries are stubbed. Load the actual ArkTS classes as JavaScript on Node 24+.
import * as calculator from '../entry/src/main/ets/core/finance/engine.js';
import { readFileSync, mkdtempSync, writeFileSync, existsSync, openSync, closeSync, fsyncSync,
  writeSync, renameSync, unlinkSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { stripTypeScriptTypes } from 'node:module';
import { fileURLToPath } from 'node:url';
import { DatabaseSync } from 'node:sqlite';
import { mediaKit } from './media-stubs.mjs';
import { inflateRawSync, crc32 } from 'node:zlib';
import { randomUUID, createHash } from 'node:crypto';

const root = fileURLToPath(new URL('../entry/src/main/ets/', import.meta.url));
const read = (name) => readFileSync(join(root, name + '.ets'), 'utf8');
export const base = 'https://example.test/v1';
export const other = 'https://different.test/v1';
export const fixture = 'unit-fixture-not-a-credential';
// Only strip a complete app-generated header. Search executors and saved text
// are deliberately asserted directly, with no normalization.
export function splitTime(content) {
  const match = content.match(/^(<time_context>\n当前 [^\n]+\n[\s\S]*?<\/time_context>\n)([\s\S]*)$/);
  if (!match) throw new Error('Missing time context on main prompt');
  return { header: match[1], question: match[2] };
}

// Each runtime owns its clock. A simulated change of zone never alters TZ or
// another test worker's timers. Intl supplies the platform's historical offsets.
function deviceClock(state) {
  const clock = state.clock = { at: undefined, zone: '', failZone: false };
  const localZone = Intl.DateTimeFormat().resolvedOptions().timeZone;
  const formats = new Map();
  function offset(id, at) {
    if (!formats.has(id)) formats.set(id, new Intl.DateTimeFormat('en', {
      timeZone: id, hour: '2-digit', timeZoneName: 'longOffset'
    }));
    const zone = formats.get(id).formatToParts(at).find(p => p.type === 'timeZoneName').value;
    if (zone === 'GMT') return 0;
    const [, sign, hours, minutes] = zone.match(/^GMT([+-])(\d+):(\d+)$/);
    return (sign === '-' ? -1 : 1) * (60 * Number(hours) + Number(minutes));
  }
  class DeviceDate extends Date {
    static now() { return clock.at ?? Date.now(); }
    constructor(...args) { super(...(args.length ? args : [DeviceDate.now()])); }
    getTimezoneOffset() { return clock.zone ? -offset(clock.zone, this.getTime()) : super.getTimezoneOffset(); }
    local() { return new Date(this.getTime() - this.getTimezoneOffset() * 60000); }
    getFullYear() { return this.local().getUTCFullYear(); }
    getMonth() { return this.local().getUTCMonth(); }
    getDate() { return this.local().getUTCDate(); }
    getDay() { return this.local().getUTCDay(); }
    getHours() { return this.local().getUTCHours(); }
    getMinutes() { return this.local().getUTCMinutes(); }
  }
  return {
    Date: DeviceDate,
    systemDateTime: { getTimezoneSync() {
      if (clock.failZone) throw new Error('Timezone service unavailable');
      return clock.zone || localZone;
    } },
    i18n: { getTimeZone: id => ({ getOffset: at => offset(id, at) * 60000 }) }
  };
}
const core = name => read('core/' + name).replace(/^import [^;]+;\s*/gm, '');
const convert = source => stripTypeScriptTypes(source.replace(/^@Concurrent$/gm, '').replace(/^export /gm, ''), { mode:'strip' });
export function runtime(ui = false, v2 = false) {
  const folder = mkdtempSync(join(tmpdir(), 'ink-memory-'));
  const path = join(folder, 'memory-v1.json');
  const archive = join(folder, 'inkchat.json');
  const state = { folder, path, archive, fail: '', requests: [], dialogs: [], writes: 0 };
  const records = new Map();
  const Tag = Object.fromEntries(['ALIAS','SECRET','ACCESSIBILITY','REQUIRE_PASSWORD_SET','SYNC_TYPE',
    'DATA_LABEL_CRITICAL_1','RETURN_TYPE','RETURN_LIMIT','RETURN_OFFSET','AUTH_TYPE','CONFLICT_RESOLUTION'].map(name=>[name,name]));
  const idOf = q=>new TextDecoder().decode(q.get(Tag.ALIAS));
  const duplicate = row=>new Map([...row].map(([k,v])=>[k,v instanceof Uint8Array?v.slice():v]));
  const fault = code => { throw Object.assign(new Error('simulated system error'),{code}); };
  const asset = {
    Tag, records, locked:false, passcode:true, fail:'', reads:0, wait:null,
    ReturnType:{ALL:0,ATTRIBUTES:1}, SyncType:{NEVER:0}, Accessibility:{DEVICE_UNLOCKED:2},
    AuthType:{NONE:0}, ConflictResolution:{THROW_ERROR:1}, ErrorCode:{NOT_FOUND:24000002},
    async query(q) {
      if(this.fail==='query') fault(24000001);
      if(q.get(Tag.RETURN_TYPE)===1) {
        const offset=q.get(Tag.RETURN_OFFSET) ?? 0;
        const matches=[...records.values()].filter(row=>[Tag.ALIAS,Tag.DATA_LABEL_CRITICAL_1].every(tag=>
          !q.has(tag) || Buffer.from(q.get(tag)).equals(row.get(tag))));
        if(offset>=matches.length)fault(24000002);
        return matches.slice(offset,offset+(q.get(Tag.RETURN_LIMIT) ?? 100))
          .map(row=>new Map([[Tag.ALIAS,row.get(Tag.ALIAS).slice()]]));
      }
      this.reads++;
      if(this.wait) await this.wait;
      if(this.locked || !this.passcode) fault(24000005);
      const id=idOf(q);
      if(!records.has(id))fault(24000002);
      return [duplicate(records.get(id))];
    },
    async add(q) {
      if(this.locked || !this.passcode) fault(24000005);
      if(this.fail==='add')fault(24000001);
      if(records.has(idOf(q)))fault(24000003);
      records.set(idOf(q),duplicate(q));
    },
    async update(q, attrs) {
      if(this.fail==='update' || this.locked)fault(24000005);
      if(!records.has(idOf(q)))fault(24000002);
      records.get(idOf(q)).set(Tag.SECRET,attrs.get(Tag.SECRET).slice());
    },
    async remove(q) {
      if(this.fail==='remove')fault(24000004);
      if(!records.delete(idOf(q)))fault(24000002);
    }
  };
  state.asset = asset;
  state.visits = [];
  state.requestMatches = [];
  const guard = stage => { if (stage === state.fail) throw new Error('offline fault ' + stage); };
  const fs = {
    OpenMode: { CREATE: 1, WRITE_ONLY: 2, TRUNC: 4 },
    accessSync: existsSync,
    openSync(name) { guard('open'); return { fd: openSync(name, 'w') }; },
    writeSync(fd, data) {
      guard('write');
      return writeSync(fd, state.fail === 'short' ? data.slice(0, 9) : data);
    },
    fsyncSync(fd) { guard('sync'); fsyncSync(fd); },
    closeSync(handle) { closeSync(typeof handle === 'number' ? handle : handle.fd); },
    readTextSync(name) { guard('read'); return readFileSync(name, 'utf8'); },
    renameSync(from, to) { guard('rename'); renameSync(from, to); state.writes++; },
    unlinkSync
  };
  // Keep details of unexpected host filesystem failures out of production.
  for (const [name, fn] of Object.entries(fs)) {
    if (typeof fn !== 'function') continue;
    fs[name] = (...args) => {
      try { return fn(...args); }
      catch (error) { state.lastIOError = [name, error.code || error.name]; throw error; }
    };
  }
  let db;
  const statements = new Map();
  function stmt(sql) {
    if (!statements.has(sql)) statements.set(sql,db.prepare(sql));
    return statements.get(sql);
  }
  const relationalStore = {
    SecurityLevel: { S3:3 },
    async getRdbStore(_, options) {
      state.options = options;
      guard('openRdb');
      db ??= new DatabaseSync(':memory:');
      return {
        async executeSql(sql){ db.exec(sql); },
        async createTransaction(){
          db.exec('BEGIN');
          state.migrations=(state.migrations||0)+1;
          state.migrating=true;
          const store=this;
          return {
            executeSync(sql,args){store.executeSync(sql,args,true)},
            querySqlSync(sql,args){return store.querySqlSync(sql,args,true)},
            async commit(){guard('commit');db.exec('COMMIT');state.migrating=false},
            async rollback(){db.exec('ROLLBACK');state.migrating=false}
          };
        },
        executeSync(sql,args,owned=false) {
          if (state.migrating && !owned) throw new Error('wrong transaction writer');
          if (state.sqlFail && sql.includes(state.sqlFail)) throw new Error('test write failure');
          stmt(sql).run(...args);
        },
        querySqlSync(sql,args,owned=false) {
          if (state.migrating && !owned) throw new Error('reader cannot see pending rows');
          const s = stmt(sql);
          s.setReturnArrays(true);
          const values = s.all(...args);
          let i=-1;
          return { columnCount: values[0]?.length ?? 0, goToNextRow:()=>++i < values.length,
            isColumnNull:j=>values[i][j]===null, getString:j=>String(values[i][j]), getBlob:j=>new Uint8Array(values[i][j]), close(){} };
        },
        beginTransaction(){db.exec('BEGIN')}, commit(){guard('commit');db.exec('COMMIT')},
        rollBack(){db.exec('ROLLBACK')}, async close() {}
      };
    }
  };
  state.bg = { duration:180000, grants:0, releases:[], active:true, fail:false, current:null, nowLeft:null };
  state.notifications = [];
  state.cancelled = [];
  state.permission = true;
  const kit = { ...calculator,
    ...deviceClock(state),
    ...mediaKit(state,fs),
    zlib:{ReturnStatus:{OK:0,STREAM_END:1},CompressFlushMode:{FINISH:4},
      async createChecksum(){return {crc32:async (n,b)=>crc32(new Uint8Array(b),n)}},
      async createZip(){return {async inflateInit2(s,bits){if(bits!==-15)throw Error('deflate');return 0},
        async inflate(s){const out=inflateRawSync(new Uint8Array(s.nextIn),{maxOutputLength:s.availableOut});
          new Uint8Array(s.nextOut).set(out);s.totalOut=out.length;return 1},async inflateEnd(){return 0}}}},
    commonEventManager:{Support:{COMMON_EVENT_SCREEN_OFF:'off',COMMON_EVENT_SCREEN_LOCKED:'locked'},
      async createSubscriber(){return {}},subscribe(_,cb){state.onScreen=cb},unsubscribe(){state.onScreen=null}},
    power:{isActive:()=>state.bg.active},
    backgroundTaskManager:{
      requestSuspendDelay(reason,cb){
        state.bg.grants++;
        if (state.bg.fail) throw new Error('denied');
        state.bg.current=cb;
        return {requestId:state.bg.grants, actualDelayTime:state.bg.duration};
      },
      async getRemainingDelayTime(){if (state.bg.remainingFail) throw new Error('expired');return state.bg.nowLeft??state.bg.duration},
      cancelSuspendDelay(id){state.bg.releases.push(id)}
    },
    notificationManager:{
      SlotType:{SOCIAL_COMMUNICATION:1},ContentType:{NOTIFICATION_CONTENT_BASIC_TEXT:1},
      async requestEnableNotification(){state.permissionAsked=true},
      async isNotificationEnabled(){return state.permission},
      async openNotificationSettings(){state.openedSettings=true},
      async publish(req){if(state.throttle) throw new Error('rate');state.notifications.push(req)},
      async cancel(id){state.cancelled.push(id)}
    },
    wantAgent:{OperationType:{START_ABILITY:1},WantAgentFlags:{CONSTANT_FLAG:4,UPDATE_PRESENT_FLAG:3},
      async getWantAgent(info){return info}},
    LengthMetrics:{vp:n=>n}, ScrollAlign:{START:0},
    hilog:{info(){},error(){},warn(...args){state.lastWarning=args}},
    relationalStore, intelligence:{ModelVersion:{BASIC_MODEL:1},async getTextEmbeddingModel(){
      if(!state.embed) fault(801);
      return {async loadModel(){},async releaseModel(){},getEmbedding:state.embed};
    }},
    fs, taskpool:{execute:async(fn,...args)=>{
      state.media.pool.push(fn.name);
      if (state.media.poolError) throw new Error('worker not available');
      if (state.media.poolEmpty) return {};
      return fn(...args);
    }}, canIUse:()=>asset.available!==false, deviceInfo: { get sdkApiVersion(){return state.media?.api ?? 26} },
    http: {
      RequestMethod: { POST:'POST',GET:'GET' },HttpDataType:{STRING:1},
      createHttp() {
        const evt = { destroyed: false, status:200 };
        return {
          on(event, fn) { evt[event] = fn; },
          destroy() { evt.destroyed = true; },
          async request(url,options) {
            if(!state.publicGet) throw Error('No public fixture');
            return {responseCode:200,result:await state.publicGet(url,options)};
          },
          requestInStream(url, options) {
            state.requestMatches.push(options.header.Authorization === 'Bearer ' + fixture);
            evt.url = url;
            evt.payload = JSON.parse(options.extraData);
            evt.redirects = options.maxRedirects;
            state.requests.push(evt);
            return new Promise((resolve, reject) => {
              evt.resolve = resolve;
              evt.reject = reject;
            });
          }
        };
      }
    },
    cryptoFramework:{ createMd(name) {
      const h = createHash(name);
      return { updateSync({data}){h.update(data)}, digestSync(){return {data:h.digest()}} };
    } },
    asset, util: { Base64Helper:class {async encodeToString(data){return this.encodeToStringSync(data)} encodeToStringSync(data){return Buffer.from(data).toString('base64')}},generateRandomUUID: randomUUID.bind(null,{}), TextEncoder:{create:()=>({encodeInto:s=>new TextEncoder().encode(s)})}, TextDecoder: { create(encoding,options) {
      const decoder = new TextDecoder(encoding,options);
      return { decodeToString(bytes, options) { return decoder.decode(bytes, options); } };
    } } },
    getContext: () => ({filesDir:folder, cacheDir:folder, openLink: async url=>state.visits.push(url)}), Scroller: class { scrollEdge() {state.bottoms=(state.bottoms??0)+1} scrollToIndex(n) { state.pos=n; } getItemRect(){return state.rect??{y:0,height:0}} isAtEnd(){return !!state.atEnd} },
    Edge: {Bottom:0}, AlertDialog: {show(cfg) { state.dialogs.push(cfg); } },
    promptAction: { showToast() {} }
  };
  const names = ['MemoryProposals','WebSearch','TimeContext','Chat','CredentialStore','Snapshot','Archive','Transport','MemoryPolicy','MemoryStore',
    'files/FileSchema','files/FileTypes','files/FileText','files/AttachmentStore','files/AttachmentManager','files/MediaCodec','files/FilePicker','files/Workers','files/OfficePackage','files/OfficeTable','files/OfficeReader','files/TableQuery','files/DocumentReader','files/FileTools','files/FileWire','files/FileEvidence','files/FileSession','files/ReadingPlan','files/ReadingJob','files/Viewer',
    'tasks/TaskSchema','MemoryDatabase','MemoryLearner','MemoryBook','tools/MemorySession','LocalVectors','MemoryRetriever','MemorySummarizer','MemoryEngine','Formula',
    'agent/AgentTypes','agent/ToolRegistry','agent/ToolCallReader','agent/ToolPolicy','agent/SearchEvidence',
    'tools/WebSearchTool','tasks/TaskTypes','finance/CalculationSession','agent/AgentRunner','tasks/TaskJournal','tasks/BackgroundManager',
    'tasks/NotificationManager','pet/PetSprites','pet/PetPhysics','pet/PetPreferences','pet/PetRail','pet/PetBehavior','pet/PetTimeline','pet/PetController','pet/SquidAtlas','pet/PetRenderer','tasks/TaskManager','tasks/TaskRow'];
  const source = names.map(core).join('\n');
  const layout = read('pages/PetLayer').split('export class PetLayout')[1].split('// Paint')[0];
  const page = ui ? 'class PetLayout' + layout + read('pages/Index').split('  @Builder')[0].replace(/^import [^;]+;\s*/gm, '')
    .replace(/@Entry\s*@Component\s*struct Index \{/, 'class Index {').replace(/@State /g,'') + '\n}' : '';
  const panel = ui ? read('pages/MemoryPanel').split('  @Builder')[0].replace(/^import [^;]+;\s*/gm,'')
    .replace(/@Component\s*export struct MemoryPanel \{/, 'class MemoryPanel {')
    .replace(/@(State|Prop) /g,'') + '\n}' : '';
  const petPanel = ui ? read('pages/PetSettings').split('  @Builder')[0].replace(/^import [^;]+;\s*/gm,'')
    .replace(/@Component\s*export struct PetSettings \{/, 'class PetSettings {')
    .replace(/@(State|Prop) /g,'') + '\n}' : '';
  const filePreview = ui ? 'class FilePreview {' + read('pages/AttachmentViews').split('export struct FilePreview {')[1].split('  @Builder')[0]
    .replace(/@(State|Prop) /g,'') + '\n}' : '';
  const api = 'Settings,Thread,Turn,Transport,bodyFor,ReplyReader,normalizeBase,Archive,saveArchive,loadArchive,' +
    'clockNow,ClockZone,ClockStamp,TimeContext,validTime,stampDay,calendarHints,sourceText,RecallRange,historyLabel,conversationInput,' +
    'MemoryStore,Note,MemoryScope,ChangeSet,Suggestion,automaticNotes,explicitNotes,localAction,selectMemory,' +
    'noteError,characterCount,normalizedNote,MemoryRef,matchesNote,SearchInfo,SearchReader,publicHost,searchSpans,' +
    'restoreSearch,searchLabel,CredentialStore,validConnectionId,endpoint,MemoryDatabase,MemoryLearner,MemoryBook,Topic,MemorySession,skipMemory,skipSave,' +
    'LocalVectors,MemoryEngine,MemorySummarizer,MemoryRetriever,RecallPlan,tokenEstimate,recallSafe,memoryDay,' +
    'FINANCE_IDS,FINANCE_NAMES,FILE_ACTIONS,PetImage,PetRenderer,PetLook,SquidAtlas,liveLook,previewLook,drawCrabTop,PetRail,onRail,snapRail,PetBehavior,MOODS,petMood,moodPalette,TOP_ACTIONS,STORIES,PetTimeline,galleryIds,galleryNames,motionFrame,motionLength,' +
    'PetPhysics,PetController,PetRect,PetPreferences,cleanPreferences,loadPet,savePet,PET_ACTIONS,PET_NAMES,drawPet,drawRail,PET_COLORS,' +
    'pickFiles,fromSelection,cameraPhoto,pastedPhoto,scratchPdf,clearScratch,processPdf,processPicture,packImage,previewPage,previewCount,previewNumber,previewOffset,jumpTarget,FileView,PreviewLine,displaySpans,taskLabel,ReadingPlan,ReadingJob,ReadingBatch,DocumentJobs,planReading,readBatch,readingBody,readingEstimate,readingProgress,readingEvidence,fullReading,' +
    'FileSession,FileScope,sentScope,refersToFiles,fileBodyFits,FileCapabilities,FileEvidence,FileMessage,fileDefinitions,parseFileCall,fileCallFits,publicFileTopic,FILE_GUIDE,REGIONS,pictureMessage,chatFiles,regionLabel,' +
    'tableQuery,inspectOffice,OfficePackage,columnName,cellAddress,delimitedTable,SheetInfo,AttachmentStore,AttachmentManager,DocumentReader,FileRef,FileMeta,FileResult,FilePage,FileCard,FilePacket,FilePoint,FileCitation,FileWorkers,TextData,PictureData,PdfData,' +
    'fileTitle,fileSize,fileKind,fileName,fileLimit,checkFiles,validateFile,fileLabel,cloneRefs,messageTitle,sameRefs,decodeFile,textPages,lineText,fileSecret,fileKeywords,matchScore,explicitPage,wantsPageImage,pictureSlices,rotatedPhoto,FILE_AUTO_PROMPT,FILE_BLOCK,' +
    'QueueMessage,ChatTask,TaskManager,TaskJournal,ConversationState,MessageQueue,TEMPORARY_ID,bindTasks,ReplyLink,TaskEvents,' +
    'BackgroundManager,NotificationManager,NotificationOptions,quietAt,redactReply,canStoreText,interruptionText,' +
    'CalculationSession,FinancialResearchJob,calculationStage,recalculate,formulaScript,hasFormula,formulaPieces,publicQuery,webPermission,AgentRunner,ToolCallReader,SearchEvidence' + (ui ? ',Index,MemoryPanel,PetSettings,FilePreview':'');
  const init = new Function(...Object.keys(kit), convert(source + '\n' + page + '\n' + panel + '\n' + petPanel + '\n' + filePreview) + '\nreturn {' + api + '};');
  const classes = init(...Object.values(kit));
  if (ui) {
    // Keep the 1.x JSON compatibility suite separate from the real async 2.x startup path.
    if (!v2) classes.Index.prototype.aboutToAppear = function () {
      this.directory = folder;
      try { this.openArchive(classes.loadArchive(folder)); }
      catch { this.directory='';this.diskWarning='无法读取存档。为保护旧记录，本次不会保存更改。'; }
    };
    classes.Index.prototype.getUIContext = () => ({
      getHostContext: kit.getContext, showAlertDialog: kit.AlertDialog.show
    });
    classes.MemoryPanel.prototype.getUIContext = classes.Index.prototype.getUIContext;
  }
  return Object.assign(state, classes, {
    readFile(file = path) { return readFileSync(file, 'utf8'); },
    exists(file = path) { return existsSync(file); },
    seed(content) { writeFileSync(path, content, 'utf8'); },
    store(url = base, consent = true) {
      const db = new classes.MemoryStore();
      db.open(folder, url);
      db.bind(url, consent);
      return db;
    },
    cleanup() { db?.close(); rmSync(folder, { recursive:true, force:true }); }
  });
}

export async function deliver(evt, text, code = 200, stride = 1) {
  evt.resolve(code);
  await Promise.resolve();
  const bytes = new TextEncoder().encode(text);
  for (let i = 0; i < bytes.length; i += stride) evt.dataReceive(bytes.slice(i, i + stride).buffer);
  evt.dataEnd();
  // Drain the credential, continuation and journal microtasks, without advancing timers.
  await flush();
}

export function successful(text = '这是离线回答。') {
  return 'data: ' + JSON.stringify({type:'response.output_text.delta',delta:text}) + '\n\n' +
    'data: ' + JSON.stringify({type:'response.completed',response:{status:'completed'}}) + '\n\n';
}

export async function flush() { for (let i=0; i<32; i++) await Promise.resolve(); }
