import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { mkdtemp, readFile, rm, stat, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import test from 'node:test';
import { Miniflare, convertV4MiniflareOptions } from 'miniflare';
import { zipSync } from 'fflate';
import { localStateOptions, migrationLine, migrationNames, nameKey, restoreBackup } from '../scripts/restore-backup.mjs';

const png = Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jKSQAAAAASUVORK5CYII=', 'base64');
const sha = value => createHash('sha256').update(value).digest('hex');
const fog = '22222222-2222-4222-8222-222222222510';
const drop = '33333333-3333-4333-8333-3333333339e8';
const event = '33333333-3333-4333-8333-3333333349e8';
const origin = 'https://social.example.org';
const now = 1796468400000;
const body = '# 復元するメモ';

function backup({tamper = false, badPath = false, aliases = ['毎日', '#Journal'], markdown = 'markdown/fogs/2026-12-05-'+fog+'.md'} = {}) {
  const refs = [
    {id:sha(png),file:'images/fog/'+fog+'/'+sha(png)+'.png'},
    {id:'4',file:'images/mastodon/0/4.png',alt:'a saved thumbnail'},
  ].map(meta => ({...meta,bytes:png.length,mime:'image/png',sha256:sha(png)}));
  if (tamper) refs[1].sha256 = 'a'.repeat(64);
  const manifest = {
    format:'fogdrop-backup',version:1,started_at:new Date(now).toISOString(),
    fogs:[{id:fog,body,created_at_ms:now,updated_at_ms:now,revision:3,images:[refs[0]],
      source_id:'daily-summary',source_ref:'2026-12-05'}],
    drops:[{id:drop,title:'Daily',body:'[[別のメモ]]',tags:['drop'],
      ...(aliases !== undefined && {aliases}),is_bookmarked:1,
      created_at_ms:now,updated_at_ms:now,revision:2}],
    daily_notes:[{local_date:'2026-12-05',drop_id:drop}],
    drop_activity:[{event_id:event,drop_id:drop,kind:'created',occurred_at_ms:now}],
    source_entries:[{source_id:'weather',external_id:'2026-12-05',day:'2026-12-05',
      payload_version:1,payload:{temperature:11},updated_at_ms:now}],
    mastodon_archive:[
      {origin,account_id:'20',post_id:'101',post:{id:'101',created_at:'2026-12-05T10:00:00Z',
        content:'<p>Followers only</p>',visibility:'private',sensitive:true,
        spoiler_text:'CW',url:origin+'/posts/101',has_attachment:true,image_refs:[refs[1]]}},
      {origin,account_id:'20',post_id:'102',post:null},
    ],
    mastodon_archive_settings:[{origin,account_id:'20',username:'owner',activated_ms:now,enabled:1}],
  };
  return zipSync({
    'backup.json':Buffer.from(JSON.stringify(manifest)),
    [refs[0].file]:png,
    [refs[1].file]:png,
    // The Web app adds a Markdown copy of each Fog.
    ...(markdown && {[markdown]:Buffer.from(body+'\n')}),
    ...(badPath && {'../escape':Buffer.from('do not write')}),
  });
}

test('dry-run and restore to fresh local state preserve rows, images and isolation', async t=>{
  const root=await mkdtemp(join(tmpdir(),'fogdrop-restore-test-'));
  let mf;
  // Stop Miniflare before removing its state: Windows keeps the files locked
  // until workerd exits, and a failed rm left workerd running and the test hung.
  t.after(async()=>{
    await mf?.dispose();
    await rm(root,{recursive:true,force:true,maxRetries:5});
  });
  const zip=join(root,'export.zip');
  await writeFile(zip,backup());
  const state=join(root,'new-state');
  const validated=await restoreBackup(zip,{dryRun:true});
  assert.equal(validated.images,2);
  assert.equal(validated.counts.mastodon_archive,2);
  await assert.rejects(stat(state),{code:'ENOENT'});
  assert.deepEqual(await restoreBackup(zip,{state}),validated);
  await assert.rejects(restoreBackup(zip,{state}),/does not exist/);
  const marker=JSON.parse(await readFile(join(state,'FOGDROP-RESTORE-COMPLETE.json'),'utf8'));
  assert.equal(marker.mode,'local');

  mf=new Miniflare(convertV4MiniflareOptions({
    ...localStateOptions(state),modules:true,
    script:'export default {fetch(){return new Response(null)}}',
  }));
  const db=await mf.getD1Database('DB');
  const r2=await mf.getR2Bucket('IMAGES');
  const saved=await db.prepare('SELECT * FROM fogs').first();
  assert.equal(saved.owner_id,'local-owner');
  assert.equal(saved.body,body);
  assert.equal(saved.revision,3);
  assert.equal(saved.source_id,'daily-summary');
  assert.equal(saved.source_ref,'2026-12-05');
  const savedDrop=await db.prepare('SELECT * FROM drops').first();
  assert.deepEqual(JSON.parse(savedDrop.aliases_json),['毎日','#Journal']);
  const applied=await db.prepare('SELECT name FROM d1_migrations ORDER BY id').all();
  assert.deepEqual(applied.results.map(row=>row.name),await migrationNames());
  assert.equal((await db.prepare('SELECT * FROM daily_notes').first()).drop_id,drop);
  assert.equal((await db.prepare('SELECT * FROM drop_activity').first()).event_id,event);
  assert.equal(JSON.parse((await db.prepare('SELECT * FROM source_entries').first()).payload).temperature,11);
  assert.equal((await db.prepare('SELECT enabled FROM mastodon_archive_settings').first()).enabled,0);
  assert.equal((await db.prepare('SELECT count(*) AS count FROM mastodon_oauth_sessions').first()).count,0);
  assert.equal((await db.prepare("SELECT payload FROM mastodon_archive WHERE post_id='102'").first()).payload,null);
  const mast=JSON.parse((await db.prepare("SELECT payload FROM mastodon_archive WHERE post_id='101'").first()).payload);
  assert.equal(mast.visibility,'private');
  assert.equal(mast.saved_images[0].alt,'a saved thumbnail');
  const keys=['fog/'+sha('local-owner')+'/'+fog+'/'+sha(png),
    ['mastodon',sha('local-owner'),sha(origin),'20','101','4',mast.saved_images[0].nonce].join('/')];
  for(const key of keys) {
    const object=await r2.get(key);
    assert.ok(object);
    assert.deepEqual(Buffer.from(await object.arrayBuffer()),png);
  }
});

test('bad paths and tampered images are rejected before creating a target',async t=>{
  const root=await mkdtemp(join(tmpdir(),'fogdrop-restore-invalid-'));
  t.after(()=>rm(root,{recursive:true,force:true}));
  const zip=join(root,'bad.zip');
  const state=join(root,'new-state');
  await writeFile(zip,backup({badPath:true}));
  await assert.rejects(restoreBackup(zip,{state}),/duplicate ZIP path/);
  await writeFile(zip,backup({tamper:true}));
  await assert.rejects(restoreBackup(zip,{state}),/checksum mismatch/);
  await assert.rejects(stat(state),{code:'ENOENT'});
});

test('backups made before Drop aliases still restore',async t=>{
  const root=await mkdtemp(join(tmpdir(),'fogdrop-restore-old-'));
  t.after(()=>rm(root,{recursive:true,force:true}));
  const zip=join(root,'old.zip');
  await writeFile(zip,backup({aliases:undefined,markdown:null}));
  assert.equal((await restoreBackup(zip,{dryRun:true})).counts.drops,1);
});

test('Drop aliases follow the Worker name rule',async t=>{
  const root=await mkdtemp(join(tmpdir(),'fogdrop-restore-alias-'));
  t.after(()=>rm(root,{recursive:true,force:true}));
  const zip=join(root,'alias.zip');
  for (const aliases of [['#daily'],['Log','log '],[' '],Array(17).fill(0).map((_,i)=>'a'+i)]) {
    await writeFile(zip,backup({aliases}));
    await assert.rejects(restoreBackup(zip,{dryRun:true}),/Invalid/);
  }
  await writeFile(zip,backup({markdown:'markdown/fogs/../'+fog+'.md'}));
  await assert.rejects(restoreBackup(zip,{dryRun:true}),/Unexpected or duplicate ZIP path/);
});

test('name keys match the cases shared with the Worker and the app',async()=>{
  const cases=JSON.parse(await readFile(new URL('../src/drop_name_cases.json',import.meta.url),'utf8'));
  assert.ok(cases.length>0);
  for (const {name,key} of cases) assert.equal(nameKey(name),key,JSON.stringify(name));
});

test('migrations are joined into one line without losing statements',()=>{
  assert.equal(migrationLine('-- note\nCREATE TABLE a (\n  -- inside\n  x TEXT\n);\n'),'CREATE TABLE a ( x TEXT );');
  assert.throws(()=>migrationLine('CREATE TABLE a (x TEXT); -- trailing'),/comment after code/);
});
