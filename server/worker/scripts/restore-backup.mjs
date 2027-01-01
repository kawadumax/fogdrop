import { createHash, randomBytes } from 'node:crypto';
import { mkdir, readFile, readdir, stat, writeFile } from 'node:fs/promises';
import { join, resolve } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { Miniflare, convertV4MiniflareOptions } from 'miniflare';
import { unzipSync } from 'fflate';

const workerDir = fileURLToPath(new URL('../', import.meta.url));
const maxBytes = 64 * 1024 * 1024;
const maxArchiveBytes = maxBytes + 2 * 1024 * 1024;
const maxDate = 253402300799999;
const sections = [
  'fogs', 'drops', 'daily_notes', 'drop_activity', 'source_entries',
  'mastodon_archive', 'mastodon_archive_settings',
];
const maxAliases = 16;
// The characters trimmed from both ends of a Drop name (src/drop_names.rs).
const edgeWhitespace = new Set([
  '\u0009','\u000a','\u000b','\u000c','\u000d',' ','\u0085','\u00a0','\u1680','\u2000',
  '\u2001','\u2002','\u2003','\u2004','\u2005','\u2006','\u2007','\u2008','\u2009',
  '\u200a','\u2028','\u2029','\u202f','\u205f','\u3000','\ufeff',
]);
const hash = value => createHash('sha256').update(value).digest('hex');
const json = JSON.stringify;
const uuid = /^[a-f0-9]{8}-[a-f0-9]{4}-[47][a-f0-9]{3}-[89ab][a-f0-9]{3}-[a-f0-9]{12}$/;
const numeric = /^[0-9]{1,32}$/;
const date = /^\d{4}-\d{2}-\d{2}$/;
const hashPattern = /^[0-9a-f]{64}$/;
const slug = /^[a-z0-9][a-z0-9-]{0,31}$/;
const decoder = new TextDecoder('utf-8', {fatal:true});
const markdownPath = /^markdown\/fogs\/(\d{4}-\d{2}-\d{2}|undated)-[a-f0-9-]{36}\.md$/;

/** The form two Drop names are compared in: the same rule as src/drop_names.rs. */
export function nameKey(name) {
  const chars = [...name];
  let start = 0;
  let end = chars.length;
  while (start < end && edgeWhitespace.has(chars[start])) start++;
  while (end > start && edgeWhitespace.has(chars[end-1])) end--;
  const trimmed = chars.slice(start,end).join('');
  return (trimmed.startsWith('#') ? trimmed.slice(1) : trimmed).toLowerCase();
}

/** Every migration in the folder, in the order Wrangler applies them. */
export async function migrationNames(dir = join(workerDir,'migrations')) {
  return (await readdir(dir)).filter(name => /^\d{4}_[a-z0-9_]+\.sql$/.test(name)).sort();
}

/** One migration as a single line for D1 exec, which runs a statement per line. */
export function migrationLine(sql) {
  const line = sql.replace(/^\s*--[^\n]*$/gm,'').replace(/\s+/g,' ').trim();
  // A comment after code would swallow the rest of the joined line.
  invalid(!line.includes('--'), 'A migration has a comment after code on the same line.');
  return line;
}
const invalid = (condition, message) => { if (!condition) throw new Error(message); };
function str(value, max, pattern = undefined) {
  invalid(typeof value === 'string' && Buffer.byteLength(value) <= max
    && (!pattern || pattern.test(value)), 'Invalid backup field.');
  return value;
}
function int(value, min = 0, max = Number.MAX_SAFE_INTEGER) {
  invalid(Number.isSafeInteger(value) && value >= min && value <= max, 'Invalid backup number.');
  return value;
}
function object(value) {
  invalid(value !== null && typeof value === 'object' && !Array.isArray(value), 'Invalid backup row.');
  return value;
}
function flag(value) {
  invalid(value === true || value === false, 'Invalid backup flag.');
  return value;
}
function splitOrigin(value) {
  const parsed = new URL(str(value, 512));
  invalid(parsed.protocol === 'https:' && parsed.origin === value,
    'Invalid Mastodon origin in backup.');
  return parsed.origin;
}
function list(value, max = 100000) {
  invalid(Array.isArray(value) && value.length <= max, 'Invalid backup section.');
  return value;
}
function day(value) {
  str(value,10,date);
  const time = new Date(value);
  invalid(Number.isFinite(time.getTime()) && time.toISOString().slice(0,10) === value,
    'Invalid calendar day.');
  return value;
}
function pathOk(name) {
  return name === 'backup.json'
    || markdownPath.test(name)
    || /^images\/fog\/[a-f0-9-]{36}\/[a-f0-9]{64}\.(jpg|png)$/.test(name)
    || /^images\/mastodon\/[0-9]+\/[0-9]{1,32}\.(jpg|png)$/.test(name);
}
function inspectZip(bytes) {
  invalid(bytes.length <= maxArchiveBytes, 'ZIP exceeds the restore limit.');
  const entries = new Set();
  let expanded = 0;
  const files = unzipSync(bytes, {filter(file) {
    invalid(pathOk(file.name) && !entries.has(file.name) && entries.size < 20000,
      'Unexpected or duplicate ZIP path.');
    entries.add(file.name);
    expanded += file.originalSize;
    invalid(Number.isSafeInteger(file.originalSize) && file.originalSize >= 0
      && (file.name === 'backup.json' || file.originalSize <= 4*1024*1024)
      && expanded <= maxBytes, 'Uncompressed ZIP exceeds the restore limit.');
    return true;
  }});
  invalid(Object.hasOwn(files,'backup.json'), 'Missing backup.json.');
  const manifest = object(JSON.parse(decoder.decode(files['backup.json'])));
  invalid(manifest.format === 'fogdrop-backup' && manifest.version === 1,
    'Unsupported Fogdrop backup format/version.');
  return {files, manifest};
}

const statements = {
  fogs: 'INSERT INTO fogs(owner_id,id,body,create_hash,created_at_ms,updated_at_ms,revision,images_json,source_id,source_ref) VALUES (?,?,?,?,?,?,?,?,?,?)',
  drops: 'INSERT INTO drops(owner_id,id,title,body,tags_json,is_bookmarked,create_hash,created_at_ms,updated_at_ms,revision,aliases_json) VALUES (?,?,?,?,?,?,?,?,?,?,?)',
  daily_notes: 'INSERT INTO daily_notes(owner_id,local_date,drop_id) VALUES (?,?,?)',
  drop_activity: 'INSERT INTO drop_activity(owner_id,event_id,drop_id,kind,occurred_at_ms) VALUES (?,?,?,?,?)',
  source_entries: 'INSERT INTO source_entries(owner_id,source_id,external_id,day,payload_version,payload,updated_at_ms) VALUES (?,?,?,?,?,?,?)',
  mastodon_archive: 'INSERT INTO mastodon_archive(owner_id,origin,account_id,post_id,payload) VALUES (?,?,?,?,?)',
  mastodon_archive_settings: 'INSERT INTO mastodon_archive_settings(owner_id,origin,account_id,username,activated_ms,enabled) VALUES (?,?,?,?,?,0)',
};

function planBackup(bytes, owner) {
  const {files, manifest} = inspectZip(bytes);
  // The Markdown copies are for reading without Fogdrop; backup.json holds the data.
  const used = new Set(['backup.json', ...Object.keys(files).filter(name => markdownPath.test(name))]);
  const records = [];
  const images = [];
  const seen = new Map();
  const counts = {};
  function add(table, key, ...values) {
    const full = json([table,key]);
    invalid(!seen.has(full),'Duplicate record in backup.');
    seen.set(full,true);
    records.push([table, [owner,...values]]);
    counts[table] = (counts[table] ?? 0) + 1;
  }
  function image(entry, base, makeKey) {
    object(entry);
    const mime = str(entry.mime,10);
    invalid(mime === 'image/jpeg' || mime === 'image/png','Unsupported media format.');
    const name = base + (mime === 'image/png' ? '.png' : '.jpg');
    invalid(entry.file === name && !used.has(name) && Object.hasOwn(files,name),
      'Missing, mismatched or reused attachment.');
    used.add(name);
    const blob = files[name];
    const digest = str(entry.sha256,64,hashPattern);
    invalid(int(entry.bytes,1,4*1024*1024) === blob.length && hash(blob) === digest,
      'Attachment checksum mismatch.');
    const png = blob.length >= 8 && Buffer.from(blob.subarray(0,8)).equals(Buffer.from([137,80,78,71,13,10,26,10]));
    invalid(mime === 'image/png' ? png
      : blob.length >= 4 && blob[0] === 255 && blob[1] === 216
        && blob[blob.length-2] === 255 && blob[blob.length-1] === 217,
    'Image bytes do not match the media type.');
    images.push([makeKey(), blob, mime]);
    return digest;
  }
  for (const section of sections) counts[section] = 0;
  const sourceRefs = new Set();
  for (const row of list(manifest.fogs)) {
    object(row);
    const id = str(row.id,36,uuid);
    const body = str(row.body,16384);
    const created = int(row.created_at_ms,0,maxDate);
    const updated = int(row.updated_at_ms,created,maxDate);
    const refs = list(row.images,4).map(entry => {
      const imageId = str(entry.id,64,hashPattern);
      const digest = image(entry,'images/fog/'+id+'/'+imageId,
        () => 'fog/'+hash(owner)+'/'+id+'/'+imageId);
      invalid(digest === imageId,'Fog attachment identifier does not match its content.');
      return {id:imageId,mime:entry.mime};
    });
    const metadata = refs.length ? json(refs) : null;
    // The outside tool that posted the Fog (src/ingest.rs), if any. Older
    // backups have neither field.
    const source = row.source_id == null ? null : str(row.source_id,32,slug);
    const sourceRef = row.source_ref == null ? null : str(row.source_ref,128);
    invalid(source !== null || sourceRef === null, 'Invalid Fog source.');
    invalid(sourceRef === null || (sourceRef.trim() !== '' && !/\p{Cc}/u.test(sourceRef)),
      'Invalid Fog source.');
    if (sourceRef !== null) {
      const key = json([source,sourceRef]);
      invalid(!sourceRefs.has(key),'Duplicate record in backup.');
      sourceRefs.add(key);
    }
    add('fogs',id,id,body,hash(metadata === null ? body : body+'\0'+metadata),
      created,updated,int(row.revision,1),metadata,source,sourceRef);
  }
  const dropIds = new Set();
  for (const row of list(manifest.drops)) {
    object(row);
    const id = str(row.id,36,uuid);
    const title = row.title === null ? null : str(row.title,512);
    const body = str(row.body,16384);
    const tags = list(row.tags,128).map(t=>str(t,512));
    // Backups made before Drop aliases have no aliases field.
    const aliases = row.aliases === undefined ? [] : list(row.aliases,maxAliases).map(alias => {
      invalid(!str(alias,512).includes('\0'),'Invalid Drop alias.');
      return alias.trim();
    });
    const names = (title === null ? [] : [nameKey(title)]);
    for (const alias of aliases) {
      const key = nameKey(alias);
      invalid(key !== '' && !names.includes(key),'Invalid Drop alias.');
      names.push(key);
    }
    const bookmarked = int(row.is_bookmarked,0,1);
    const created = int(row.created_at_ms,0,maxDate);
    const content = aliases.length
      ? {title,body,tags,aliases,is_bookmarked:bookmarked===1}
      : {title,body,tags,is_bookmarked:bookmarked===1};
    add('drops',id,id,title,body,json(tags),bookmarked,hash(json(content)),
      created,int(row.updated_at_ms,created,maxDate),int(row.revision,1),json(aliases));
    dropIds.add(id);
  }
  const perDrop = new Set();
  for (const row of list(manifest.daily_notes)) {
    object(row);
    const date = day(row.local_date);
    invalid(dropIds.has(row.drop_id) && !perDrop.has(row.drop_id),'Invalid Daily Note reference.');
    perDrop.add(row.drop_id);
    add('daily_notes',date,date,row.drop_id);
  }
  for (const row of list(manifest.drop_activity)) {
    object(row);
    const id = str(row.event_id,36,uuid);
    invalid(dropIds.has(row.drop_id) && ['created','updated'].includes(row.kind),
      'Invalid Drop activity reference.');
    add('drop_activity',id,id,row.drop_id,row.kind,int(row.occurred_at_ms,0,maxDate));
  }
  for (const row of list(manifest.source_entries)) {
    object(row);
    const source = str(row.source_id,128);
    const id = str(row.external_id,512);
    add('source_entries',[source,id],source,id,day(row.day),int(row.payload_version,1),
      str(json(row.payload),1000000),int(row.updated_at_ms,0,maxDate));
  }
  for (const [index,row] of list(manifest.mastodon_archive).entries()) {
    object(row);
    const origin = splitOrigin(row.origin);
    const account = str(row.account_id,32,numeric);
    const id = str(row.post_id,32,numeric);
    let payload = null;
    if (row.post !== null) {
      const post = object(row.post);
      invalid(post.id === id && ['public','private'].includes(post.visibility),
        'Invalid archived Mastodon post.');
      const content = str(post.content,96000);
      const created = str(post.created_at,64);
      invalid(Number.isFinite(Date.parse(created)), 'Invalid Mastodon timestamp.');
      let url = null;
      if (post.url !== null) {
        const candidate = new URL(str(post.url,2000));
        if (candidate.origin === origin && !candidate.username && !candidate.password) url = candidate.href;
      }
      const saved = list(post.image_refs,4).map(entry => {
        const imageId = str(entry.id,32,numeric);
        const nonce = randomBytes(16).toString('base64url');
        image(entry,'images/mastodon/'+index+'/'+imageId,
          () => ['mastodon',hash(owner),hash(origin),account,id,imageId,nonce].join('/'));
        invalid(entry.bytes <= 512*1024, 'Archived image exceeds thumbnail limit.');
        return {id:imageId,alt:entry.alt === null ? null : str(entry.alt,6000),mime:entry.mime,nonce};
      });
      payload = json({id,created_at:created,content,visibility:post.visibility,
        sensitive:flag(post.sensitive),spoiler_text:str(post.spoiler_text,4000),
        url,has_attachment:flag(post.has_attachment),saved_images:saved});
    }
    add('mastodon_archive',[origin,account,id],origin,account,id,payload);
  }
  for (const row of list(manifest.mastodon_archive_settings)) {
    object(row);
    const origin = splitOrigin(row.origin);
    const account = str(row.account_id,32,numeric);
    int(row.enabled,0,1);
    // Do not resume ingestion or reconstruct credentials during restore.
    add('mastodon_archive_settings',[origin,account],origin,account,
      str(row.username,512),int(row.activated_ms,0,maxDate));
  }
  invalid(used.size === Object.keys(files).length, 'ZIP contains unexpected or unreferenced files.');
  return {records,images,counts};
}

export function localStateOptions(state) {
  return {
    host:'127.0.0.1',
    compatibilityDate:'2026-12-04',
    d1Databases:{DB:'3e26c67c-099b-4b57-9193-21eb7edbd0ad'},
    r2Buckets:{IMAGES:'fogdrop-local-images'},
    // Match the pinned Wrangler's --persist-to local layout.
    resourcePersistencePath:join(state,'v3'),
  };
}

export async function restoreBackup(zip, {state, dryRun = false, mode = 'local'} = {}) {
  invalid(['local','access'].includes(mode), 'Expected --mode local or access.');
  invalid(dryRun === (state === undefined), 'Choose either --dry-run or --new-local-state.');
  const file = await stat(zip);
  invalid(file.isFile() && file.size <= maxArchiveBytes, 'Expected a Fogdrop ZIP below the size limit.');
  const owner = mode === 'access' ? 'access-owner' : 'local-owner';
  const backup = planBackup(await readFile(zip), owner);
  if (!dryRun) {
    state = resolve(state);
    try { await mkdir(state,{mode:0o700}); } catch {
      throw new Error('Restore requires a path that does not exist inside an existing private directory.');
    }
    const mf = new Miniflare(convertV4MiniflareOptions({
      ...localStateOptions(state), modules:true,
      script:"export default { fetch() { return new Response(null, {status: 503}); } };",
    }));
    try {
      const db = await mf.getD1Database('DB');
      await db.exec("CREATE TABLE d1_migrations(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT UNIQUE, applied_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP NOT NULL);");
      for (const name of await migrationNames()) {
        const sql = await readFile(join(workerDir,'migrations',name),'utf8');
        await db.exec(migrationLine(sql));
        await db.prepare('INSERT INTO d1_migrations(name) VALUES (?)').bind(name).run();
      }
      const r2 = await mf.getR2Bucket('IMAGES');
      for (const [key,blob,contentType] of backup.images) {
        await r2.put(key,blob,{httpMetadata:{contentType}});
      }
      for(let offset=0;offset<backup.records.length;offset+=50) {
        await db.batch(backup.records.slice(offset,offset+50)
          .map(([table,values])=>db.prepare(statements[table]).bind(...values)));
      }
    } catch {
      throw new Error('Restore did not finish. Do not use this output directory.');
    } finally {
      await mf.dispose();
    }
    await writeFile(join(state,'FOGDROP-RESTORE-COMPLETE.json'),
      json({version:1,mode,counts:backup.counts,images:backup.images.length})+'\n',{mode:0o600,flag:'wx'});
  }
  return {counts:backup.counts,images:backup.images.length};
}

async function main(args) {
  const [command, zip, flag, arg, ...tail] = args;
  if (!command || command === '--help') {
    console.log('Usage: npm run backup:restore -- restore FILE.zip --dry-run\n'
      + '   or: npm run backup:restore -- restore FILE.zip --new-local-state PATH [--mode local|access]\n'
      + 'This never connects to Cloudflare. It will not restore into an existing directory.');
    return;
  }
  let options;
  if (command === 'restore' && zip && flag === '--dry-run' && !arg) options = {dryRun:true};
  if (command === 'restore' && zip && flag === '--new-local-state' && arg
      && (tail.length === 0 || (tail.length === 2 && tail[0] === '--mode'))) {
    options = {state:arg,mode:tail[1] ?? 'local'};
  }
  invalid(options,'Invalid arguments. Use --help.');
  const result = await restoreBackup(zip,options);
  console.log(JSON.stringify(result,null,2));
}

if (process.argv[1] && pathToFileURL(resolve(process.argv[1])).href === import.meta.url) {
  main(process.argv.slice(2)).catch(error=>{
    // Do not print manifest fields or binary data exposed in parser exceptions.
    const message = error instanceof SyntaxError || error instanceof TypeError
      ? 'Backup could not be validated.' : String(error.message ?? 'Restore failed.');
    console.error(message);
    process.exitCode=1;
  });
}
