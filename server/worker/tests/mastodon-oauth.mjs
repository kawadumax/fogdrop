import assert from 'node:assert/strict';
import { createHash, generateKeyPairSync, sign, randomUUID } from 'node:crypto';
import { readFile, mkdtemp, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { Miniflare, Response, convertV4MiniflareOptions } from 'miniflare';
import { zipSync } from 'fflate';
import { localStateOptions, restoreBackup } from '../scripts/restore-backup.mjs';

const issuer = 'https://fogdrop-test.cloudflareaccess.com';
const origin = 'https://notes.example.org';
const upstream = 'https://mastodon.example.org';
const cdn = 'https://attachments.example.org';
const png = Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/l2sAAAAASUVORK5CYII=', 'base64');
const mediaFetches = [];
const media = (id,path) => ({id,type:'image',preview_url:cdn+path,description:'alt '+id});
const base = '/api/v1/mastodon/oauth';
const call = base + '/callback';
const token = 'FAKE_ACCESS_TOKEN_NOT_A_SECRET';
const email = 'owner@example.org';
const audience = 'a'.repeat(64);
const kid = '1'.repeat(64);
const { privateKey, publicKey } = generateKeyPairSync('rsa', { modulusLength: 2048 });
const encode = value => Buffer.from(JSON.stringify(value)).toString('base64url');
const message = encode({alg:'RS256',kid}) + '.' + encode({
  iss:issuer,aud:[audience],sub:'owner-123',email,iat:Math.floor(Date.now()/1000)-5,exp:Math.floor(Date.now()/1000)+3600,
});
const jwt = message + '.' + sign('RSA-SHA256', Buffer.from(message), privateKey).toString('base64url');
const assets = await mkdtemp(join(tmpdir(), 'fake-oauth-assets-'));
await writeFile(join(assets, 'index.html'), 'test');
let gotGrant = 0;
let challenge;
let revoked = false;
let remoteAvailable = true;
let previewAvailable = true;
let replacementAccount = false;
let statuses;
const statusRequests = [];
const status = (id, visibility, user='42') => ({
  id, visibility, account:{id:user}, created_at:'2026-12-04T08:53:12Z', content:'<p>test</p>',
  ...(id==='101' && user==='42' ? {
    sensitive:true, spoiler_text:'warning', media_attachments:[
      media('1','/preview.png'),media('2','/redirect'),media('3','/unsupported'),media('4','/oversized'),
    ],
  } : {}),
});
const mf = new Miniflare(convertV4MiniflareOptions({
  host:'127.0.0.1',
  name:'fake-mastodon-oauth',
  compatibilityDate:'2026-12-04',
  modules:[
    {type:'ESModule',path:'build/index.js'},
    {type:'CompiledWasm',path:'build/index_bg.wasm'},
  ],
  bindings:{
    ACCESS_ISSUER:issuer, ACCESS_AUDIENCE:audience, ACCESS_OWNER_EMAIL:email, FOGDROP_ORIGIN:origin, FOGDROP_AUTH_MODE:'access',
    FOGDROP_DEVICE_INGRESS:'combined_path', FOGDROP_UNIFIED_API:'1', FOGDROP_MASTODON_ORIGIN:upstream, FOGDROP_MASTODON_MEDIA_ORIGIN:cdn,
    FOGDROP_MASTODON_CLIENT_ID:'fake_app', FOGDROP_MASTODON_CLIENT_SECRET:'fake_secret',
    FOGDROP_DATA_KEY:Buffer.alloc(32, 1).toString('base64url'),
  },
  d1Databases:{DB:'fake-mastodon-oauth-db'},
  r2Buckets:{IMAGES:'fake-mastodon-images'},
  ratelimits: {
    DEVICE_PAIR_LIMIT:{namespace_id:'3001',simple:{limit:12,period:60}},
    DEVICE_API_LIMIT:{namespace_id:'3002',simple:{limit:120,period:60}},
  },
  assets:{directory:assets,binding:'WEB',run_worker_first:true,routerConfig:{has_user_worker:true}},
  outboundService:async request => {
    const url = new URL(request.url);
    if (url.origin === issuer) return Response.json({keys:[{...publicKey.export({format:'jwk'}),kid,alg:'RS256',use:'sig'}]});
    if (url.origin === cdn) {
      mediaFetches.push(url.pathname);
      assert.equal(request.headers.get('Authorization'),null);
      assert.equal(request.headers.get('Cookie'),null);
      assert.equal(request.headers.get('Cf-Access-Jwt-Assertion'),null);
      if (!remoteAvailable) return new Response('',{status:404});
      if (url.pathname === '/preview.png') return previewAvailable
        ? new Response(png,{headers:{'content-type':'image/png'}})
        : new Response('',{status:404});
      if (url.pathname === '/redirect') return new Response('',{status:302,headers:{Location:'https://unapproved.example.org/image.png'}});
      if (url.pathname === '/unsupported') return new Response('<svg/>',{headers:{'content-type':'image/svg+xml'}});
      if (url.pathname === '/oversized') return new Response(Buffer.alloc(513*1024),{headers:{'content-type':'image/png'}});
      throw new Error('Unexpected media path');
    }
    assert.equal(url.origin, upstream);
    if (url.pathname === '/oauth/token') {
      assert.equal(request.method, 'POST');
      const params = new URLSearchParams(await request.text());
      assert.equal(params.get('client_secret'), 'fake_secret');
      assert.equal(params.get('redirect_uri'), origin + call);
      assert.equal(params.get('code'), 'fake_code');
      assert.equal(createHash('sha256').update(params.get('code_verifier')).digest('base64url'), challenge);
      gotGrant++;
      return Response.json({access_token:token,token_type:'Bearer',scope:'read:accounts read:statuses'});
    }
    if (url.pathname === '/oauth/revoke') {
      assert.equal(new URLSearchParams(await request.text()).get('token'),token);
      revoked = true;
      return Response.json({});
    }
    assert.equal(request.headers.get('Authorization'), 'Bearer ' + token);
    if (url.pathname === '/api/v1/accounts/verify_credentials')
      return Response.json({id:replacementAccount?'43':'42',username:replacementAccount?'other':'owner',email});
    if (url.pathname === '/api/v1/statuses/101')
      return remoteAvailable ? Response.json(status('101','private')) : Response.json({}, {status:404});
    if (url.pathname === '/api/v1/statuses/103')
      return Response.json(status('103','private','43'));
    assert.equal(url.pathname, '/api/v1/accounts/42/statuses');
    const limit = url.searchParams.get('limit');
    assert.ok(['20','40'].includes(limit), limit);
    const minId = url.searchParams.get('min_id');
    if (minId !== null) assert.equal(limit,'40');
    statusRequests.push({limit, minId});
    if (!remoteAvailable) return Response.json({}, {status:503});
    const all = statuses ?? [status('100','public'),status('101','private'),status('102','direct'),status('103','private','43')];
    const newer = id => minId === null || id.length > minId.length || (id.length === minId.length && id > minId);
    return Response.json(all.filter(item => newer(item.id)).slice(0, Number(limit)));
  },
}));
const req = (path, {method='GET', cookie, requestOrigin=origin, bearer=jwt, extra={}}={}) => mf.dispatchFetch(origin + path, {
  method, redirect:'manual', headers:{
    'Cf-Access-Jwt-Assertion':bearer,
    ...method === 'POST' ? {Origin:requestOrigin} : {},
    ...cookie ? {Cookie:cookie} : {},
    ...extra,
  },
});
// Mastodon's redirect reaches Fogdrop with no login at all: in the Android
// app's case it comes from the system browser.
const anonymous = path => mf.dispatchFetch(origin + path, {redirect:'manual'});
// The connection is the owner's, not the browser's: no cookie is needed.
const session = '';
try {
  const db = await mf.getD1Database('DB');
  const sql = await readFile('./migrations/0006_mastodon_oauth_sessions.sql','utf8');
  await db.exec(sql.replace(/\s+/g,' '));
  for (const migration of ['0001_fogs.sql','0002_drops.sql','0024_drop_aliases.sql','0004_daily_notes.sql','0007_fog_images.sql','0020_native_devices.sql']) {
    const text=await readFile('./migrations/'+migration,'utf8');
    for (const statement of text.split(';').map(x=>x.trim()).filter(Boolean)) await db.prepare(statement).run();
  }
  const archiveSql = await readFile('./migrations/0008_mastodon_archive.sql','utf8');
  await db.exec(archiveSql.replace(/\s+/g,' '));
  assert.equal((await req(base, {bearer:'invalid'})).status,401);
  assert.equal((await req(base + '/start',{method:'POST',requestOrigin:'https://other.example.org'})).status,403);
  assert.equal((await req(base + '/posts',{extra:{'Sec-Fetch-Site':'cross-site'}})).status,403);

  assert.equal((await req(base + '/start?client=web',{method:'POST'})).status,400);
  const begin = await req(base + '/start',{method:'POST'});
  assert.equal(begin.status,200,await begin.clone().text());
  assert.deepEqual(begin.headers.getSetCookie(),[]);
  const oauth = new URL((await begin.json()).authorization_url);
  assert.equal(oauth.origin,upstream);
  assert.equal(oauth.searchParams.get('code_challenge_method'),'S256');
  assert.equal(oauth.searchParams.get('scope'),'read:accounts read:statuses');
  assert.equal(oauth.searchParams.get('redirect_uri'),origin + call);
  challenge = oauth.searchParams.get('code_challenge');
  const pending = await db.prepare('SELECT session_hash, sealed_session FROM mastodon_oauth_sessions').first();
  assert.match(pending.session_hash,/^flow:/);
  assert.ok(!pending.sealed_session.includes(oauth.searchParams.get('state')));
  assert.match(pending.sealed_session,/^v1\.1\./);

  const wrong = await anonymous(call + '?code=fake_code&state=' + 'x'.repeat(43));
  assert.equal(wrong.status,400);
  assert.equal(gotGrant,0);
  assert.equal((await anonymous(call + '?code=fake_code')).status,400);
  assert.equal((await mf.dispatchFetch(origin + call + '?code=fake_code&state=' + oauth.searchParams.get('state'),{method:'POST'})).status,405);
  assert.equal(gotGrant,0);

  const good = await anonymous(call + '?code=fake_code&state=' + oauth.searchParams.get('state'));
  assert.equal(good.status,303,await good.clone().text());
  assert.equal(good.headers.get('Location'),'/?mastodon_oauth=connected');
  assert.equal(gotGrant,1);
  assert.ok(!good.headers.getSetCookie().some(value => value.includes(token)));
  // The state works once.
  assert.equal((await anonymous(call + '?code=fake_code&state=' + oauth.searchParams.get('state'))).status,400);
  assert.equal(gotGrant,1);
  const rows = (await db.prepare('SELECT session_hash, sealed_session, expires_s FROM mastodon_oauth_sessions').all()).results;
  assert.deepEqual(rows.map(row=>row.session_hash),['connection']);
  assert.ok(!rows[0].sealed_session.includes(token));
  assert.ok(rows[0].expires_s > Date.now()/1000 + 365*24*3600, 'a connection does not expire after hours');
  const enabled = await db.prepare('SELECT account_id, enabled FROM mastodon_archive_settings').all();
  assert.deepEqual(enabled.results,[{account_id:'42',enabled:1}]);
  assert.equal((await (await req(base,{cookie:session})).json()).handle,'@owner@mastodon.example.org');
  const pair = await req('/api/v1/devices',{method:'POST'});
  assert.equal(pair.status,201,await pair.clone().text());
  const {code} = await pair.json();
  const paired = await mf.dispatchFetch(origin+'/device/api/v1/device-session',{
    method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({code}),
  });
  assert.equal(paired.status,201,await paired.clone().text());
  const {token:deviceToken} = await paired.json();
  const sameApi = '/api/v1/fogs';
  const cookieOnly = {Cookie:'CF_Authorization='+jwt, 'Sec-Fetch-Site':'same-origin'};
  const tokenOnly = {Authorization:'Bearer '+deviceToken, 'X-Fogdrop-Device-Api':'shared-v1'};
  const callUnified = (headers={}, method='GET') => mf.dispatchFetch(origin+sameApi, {headers,method});
  assert.equal((await callUnified()).status,401);
  assert.equal((await callUnified(cookieOnly)).status,200);
  assert.equal((await callUnified(tokenOnly)).status,200);
  assert.equal((await callUnified({...cookieOnly, 'Sec-Fetch-Site':'cross-site'})).status,403);
  assert.equal((await callUnified({...cookieOnly, Origin:'https://foreign.example.org'}, 'POST')).status,403);
  assert.equal((await callUnified({...tokenOnly, Origin:origin})).status,401);
  assert.equal((await callUnified({Cookie:'CF_Authorization=forged'})).status,401);
  assert.equal((await callUnified({Cookie:'CF_Authorization='+jwt+'; CF_Authorization='+jwt})).status,401);
  assert.notEqual((await mf.dispatchFetch(origin+'/api/v1/devices',{headers:tokenOnly})).status,200);

  const device = (path,method='GET',payload,auth=deviceToken) => mf.dispatchFetch(origin+'/device'+path,{
    method, headers:{'X-Fogdrop-Device-Api':'shared-v1',...(auth ? {Authorization:'Bearer '+auth} : {}),...(payload ? {'Content-Type':'application/json'} : {})},
    ...(payload ? {body:JSON.stringify(payload)} : {}),
  });
  assert.equal((await device(base,'GET',undefined,'')).status,401);
  // The app starts the same sign-in; the browser it opens gets a plain page.
  const appBegin = await device(base+'/start?client=app','POST');
  assert.equal(appBegin.status,200,await appBegin.clone().text());
  const appOauth = new URL((await appBegin.json()).authorization_url);
  assert.equal(appOauth.searchParams.get('redirect_uri'),origin + call);
  challenge = appOauth.searchParams.get('code_challenge');
  const appDone = await anonymous(call + '?code=fake_code&state=' + appOauth.searchParams.get('state'));
  assert.equal(appDone.status,200,await appDone.clone().text());
  assert.match(appDone.headers.get('Content-Type'),/^text\/html/);
  assert.match(appDone.headers.get('Content-Security-Policy'),/default-src 'none'/);
  assert.match(await appDone.text(),/Fogdrop/);
  assert.equal(gotGrant,2);
  assert.equal((await db.prepare('SELECT count(*) AS n FROM mastodon_oauth_sessions').first()).n,1);
  // A paired device reaches every API except these, whatever its token allows.
  for (const [path, method] of [
    ['/api/v1/devices','GET'], ['/api/v1/devices','POST'], ['/api/v1/session','POST'],
    ['/api/v1/session/logout','POST'], ['/api/v1/setup','POST'], ['/api/v1/export/manifest','GET'],
    ['/api/v1/export/fogs','GET'], ['/api/v1/ingest/fogs','POST'], [base+'/callback','GET'],
  ]) {
    assert.equal((await device(path,method)).status,404,`${method} ${path}`);
  }
  assert.equal((await device('/api/v1/some-future-api')).status,404);
  const deviceStatus=await device(base);
  assert.equal(deviceStatus.status,200,await deviceStatus.clone().text());
  const deviceConnection=await deviceStatus.json();
  assert.equal(deviceConnection.handle,'@owner@mastodon.example.org');
  assert.ok(!JSON.stringify(deviceConnection).includes(token));
  const deviceArchive = await device(base+'/archive/start','POST');
  assert.equal(deviceArchive.status,200,await deviceArchive.clone().text());
  const intake = await device(base+'/archive/refresh','POST');
  assert.equal(intake.status,200,await intake.clone().text());
  assert.deepEqual((await intake.json()).items.map(x=>x.id).sort(),['100','101']);
  const savedImage=await device(base+'/images/101/1');
  assert.equal(savedImage.status,200,await savedImage.clone().text());
  assert.deepEqual(Buffer.from(await savedImage.arrayBuffer()),png);
  const paused = await device(base+'/archive/pause','POST');
  assert.equal(paused.status,200);
  // Clear only these fixture snapshots so following legacy Web assertions begin unarchived.
  await db.prepare('DELETE FROM mastodon_archive').run();
  await db.prepare('DELETE FROM mastodon_archive_settings').run();
  mediaFetches.length=0;
  const daily = {local_date:'2026-12-10'};
  assert.equal((await device('/api/v1/drops/daily','POST',daily,'')).status,401);
  const fromDevice = await device('/api/v1/drops/daily','POST',daily);
  assert.ok(fromDevice.ok,await fromDevice.clone().text());
  const fromWeb = await mf.dispatchFetch(origin+'/api/v1/drops/daily',{method:'POST',headers:{'Cf-Access-Jwt-Assertion':jwt,Origin:origin,'Content-Type':'application/json'},body:JSON.stringify(daily)});
  assert.ok(fromWeb.ok,await fromWeb.clone().text());
  assert.equal((await fromDevice.json()).id,(await fromWeb.json()).id);
  const fogId=randomUUID(), fogBase='/api/v1/fogs';
  const imageFog={id:fogId,body:'Paired image',images:[png.toString('base64')]};
  assert.equal((await device(fogBase+'/with-images','POST',imageFog,'')).status,401);
  const created=await device(fogBase+'/with-images','POST',imageFog);
  assert.equal(created.status,201,await created.clone().text());
  const attachment=(await created.json()).images[0].id;
  const imagePath=fogBase+'/'+fogId+'/images/'+attachment;
  assert.equal((await device(imagePath,'GET',undefined,'')).status,401);
  const readPaired=await device(imagePath);
  assert.equal(readPaired.status,200,await readPaired.clone().text());
  assert.deepEqual(Buffer.from(await readPaired.arrayBuffer()),png);
  assert.deepEqual(Buffer.from(await (await req(imagePath)).arrayBuffer()),png);
  // Reset only this test's in-memory Miniflare bucket before legacy assertions.
  const fixtureBucket = await mf.getR2Bucket('IMAGES');
  for (const obj of (await fixtureBucket.list()).objects) await fixtureBucket.delete(obj.key);
  const posts = await req(base + '/posts',{cookie:session});
  assert.equal(posts.status,200,await posts.clone().text());
  assert.equal(posts.headers.get('Cache-Control'),'private, no-store');
  const live = (await posts.json()).items;
  assert.deepEqual(live.map(i=>[i.id,i.visibility]),[['100','public'],['101','private']]);
  assert.equal(live[1].spoiler_text,'warning');
  assert.equal(live[1].sensitive,true);
  assert.deepEqual(live[1].image_refs.map(i=>i.id),['1','2','3','4']);
  assert.ok(!JSON.stringify(live).includes(cdn));
  const getImage = (post, image, options={}) => req(base+'/images/'+post+'/'+image,{cookie:session,...options});
  const received = await getImage('101','1');
  assert.equal(received.status,200,await received.clone().text());
  assert.equal(received.headers.get('cache-control'),'private, no-store');
  assert.equal(received.headers.get('cross-origin-resource-policy'),'same-origin');
  assert.deepEqual(Buffer.from(await received.arrayBuffer()),png);
  assert.equal((await getImage('101','2')).status,404);
  assert.equal((await getImage('101','3')).status,422);
  assert.equal((await getImage('101','4')).status,422);
  assert.equal((await getImage('103','1')).status,404);
  assert.equal((await getImage('101','1',{bearer:'invalid'})).status,401);
  assert.equal((await getImage('101','1',{extra:{'Sec-Fetch-Site':'cross-site'}})).status,403);
  const r2 = await mf.getR2Bucket('IMAGES');
  assert.equal((await r2.list()).objects.length,0);

  const refreshPost = (id, options={}) => req(base+'/posts/'+id+'/refresh', {
    method:'POST', cookie:session, ...options,
  });
  assert.equal((await refreshPost('101', {bearer:'invalid'})).status,401);
  assert.equal((await refreshPost('101', {requestOrigin:'https://other.example.org'})).status,403);
  assert.equal((await refreshPost('103')).status,404);
  assert.equal((await refreshPost('101?unexpected=1')).status,404);
  const liveRefresh = await refreshPost('101');
  assert.equal(liveRefresh.status,200,await liveRefresh.clone().text());
  assert.equal(liveRefresh.headers.get('Cache-Control'),'private, no-store');
  assert.equal((await liveRefresh.json()).items[0].image_refs.length,4);
  assert.equal((await r2.list()).objects.length,0);

  const getArchive = async (suffix = '', cookie = session) => {
    const res = await req(base + '/archive' + suffix, {cookie});
    assert.equal(res.status, 200, await res.clone().text());
    assert.equal(res.headers.get('Cache-Control'), 'private, no-store');
    return res.json();
  };
  const postArchive = (suffix, cookie = session) =>
    req(base + '/archive/' + suffix, {method:'POST',cookie});
  assert.equal((await postArchive('refresh')).status,409);
  assert.equal((await postArchive('start')).status,200);
  assert.deepEqual((await getArchive()).items, []);
  previewAvailable = false;
  assert.equal((await postArchive('refresh')).status,200);
  assert.deepEqual((await getArchive()).items[0].image_refs,[]);
  previewAvailable = true;
  const recovered = await refreshPost('101');
  assert.equal(recovered.status,200,await recovered.clone().text());
  const recoveredItems = (await recovered.json()).items;
  assert.equal(recoveredItems.length,1);
  assert.equal(recoveredItems[0].id,'101');
  assert.deepEqual(recoveredItems[0].image_refs,[{alt:'alt 1',id:'1'}]);
  const initialArchive = (await getArchive()).items;
  assert.deepEqual(initialArchive.map(i=>[i.id,i.visibility]),[['101','private'],['100','public']]);
  assert.deepEqual(initialArchive[0].image_refs,[{alt:'alt 1',id:'1'}]);
  assert.ok(!JSON.stringify(initialArchive).includes('nonce'));
  assert.equal((await r2.list()).objects.length,1);
  assert.equal((await getImage('101','2')).status,404);

  const connectAgain = async () => {
    const begin = await req(base + '/start',{method:'POST'});
    const auth = new URL((await begin.json()).authorization_url);
    challenge = auth.searchParams.get('code_challenge');
    const callback = await anonymous(call + '?code=fake_code&state=' + auth.searchParams.get('state'));
    assert.equal(callback.headers.get('Location'),'/?mastodon_oauth=connected');
    return '';
  };
  replacementAccount = true;
  const unrelatedSession = await connectAgain();
  assert.equal((await getImage('101','1',{cookie:unrelatedSession})).status,404);
  replacementAccount = false;
  await connectAgain();
  const unrelatedJwtMessage = message.split('.')[0] + '.' + encode({
    iss:issuer,aud:[audience],sub:'not-owner',email:'not-owner@example.org',iat:Math.floor(Date.now()/1000)-5,exp:Math.floor(Date.now()/1000)+3600,
  });
  const unrelatedJwt = unrelatedJwtMessage + '.' + sign('RSA-SHA256', Buffer.from(unrelatedJwtMessage), privateKey).toString('base64url');
  assert.equal((await getImage('101','1',{bearer:unrelatedJwt})).status,401);
  assert.equal((await r2.list()).objects.length,1);

  // Upstream expiry and failure never discard saved copies.
  statuses = Array.from({length:20}, (_, i)=>status(String(110 + i),'private'));
  statusRequests.length = 0;
  assert.equal((await postArchive('refresh')).status,200);
  // Only what came after the newest saved post is asked for.
  assert.deepEqual(statusRequests,[{limit:'40',minId:'101'}]);
  const newest = await getArchive();
  assert.equal(newest.items.length,20);
  assert.equal(newest.before,'110');
  assert.deepEqual((await getArchive('?before=' + newest.before)).items.map(i=>i.id),['101','100']);
  remoteAvailable = false;
  assert.equal((await postArchive('refresh')).status,502);
  assert.equal((await refreshPost('101')).status,404);
  assert.deepEqual((await getArchive('?before=110')).items[0].image_refs,[{alt:'alt 1',id:'1'}]);
  assert.equal((await getArchive()).items.length,20);
  const numFetches = mediaFetches.length;
  const offline = await getImage('101','1',{cookie:''});
  assert.equal(offline.status,200,await offline.clone().text());
  assert.deepEqual(Buffer.from(await offline.arrayBuffer()),png);
  assert.equal(mediaFetches.length,numFetches);
  const expPath = '/api/v1/export/';
  const expOpts = {extra:{'X-Fogdrop-Export':'1'}};
  const archived = await req(expPath+'mastodon_archive', expOpts);
  assert.equal(archived.status,200,await archived.clone().text());
  const exported = (await archived.json()).items.find(row=>row.post_id==='101');
  assert.equal(exported.post.visibility,'private');
  assert.deepEqual(exported.post.image_refs,[{id:'1',alt:'alt 1'}]);
  assert.ok(!('saved_images' in exported.post));
  const query = new URLSearchParams({origin:upstream,account:'42',post:'101',image:'1'});
  const archivedImage = await req(expPath+'mastodon-image?'+query, expOpts);
  assert.equal(archivedImage.status,200,await archivedImage.clone().text());
  assert.deepEqual(Buffer.from(await archivedImage.arrayBuffer()),png);
  assert.equal((await req(expPath+'mastodon-image?'+query,{...expOpts,bearer:'invalid'})).status,401);
  assert.equal(mediaFetches.length,numFetches, 'backup must not request remote media');
  // Exercise the real export → ZIP container → fresh D1/R2 restore →
  // real export path without access to Mastodon or the original bucket.
  const root = await mkdtemp(join(tmpdir(), 'fogdrop-export-restore-'));
  try {
    const records = [];
    let after;
    do {
      const path = expPath+'mastodon_archive'+(after ? '?after='+encodeURIComponent(after) : '');
      const page = await req(path,expOpts);
      assert.equal(page.status,200,await page.clone().text());
      const data = await page.json();
      records.push(...data.items);
      after = data.next;
    } while(after);
    const settingsResponse = await req(expPath+'mastodon_archive_settings',expOpts);
    assert.equal(settingsResponse.status,200,await settingsResponse.clone().text());
    const settings = (await settingsResponse.json()).items;
    const files = {};
    for (const [i,record] of records.entries()) {
      for (const ref of record.post?.image_refs ?? []) {
        const params = new URLSearchParams({
          origin:record.origin,account:record.account_id,post:record.post_id,image:ref.id,
        });
        const res = await req(expPath+'mastodon-image?'+params,expOpts);
        assert.equal(res.status,200,await res.clone().text());
        const bytes = Buffer.from(await res.arrayBuffer());
        const mime = res.headers.get('Content-Type');
        const name = 'images/mastodon/'+i+'/'+ref.id+(mime==='image/png'?'.png':'.jpg');
        Object.assign(ref,{file:name,mime,sha256:createHash('sha256').update(bytes).digest('hex'),bytes:bytes.length});
        files[name] = bytes;
      }
    }
    files['backup.json'] = Buffer.from(JSON.stringify({
      format:'fogdrop-backup',version:1,started_at:'2026-12-07T00:00:00Z',
      fogs:[],drops:[],daily_notes:[],drop_activity:[],source_entries:[],
      mastodon_archive:records,mastodon_archive_settings:settings,
    }));
    const zip = join(root,'backup.zip');
    const state = join(root,'empty');
    await writeFile(zip,zipSync(files));
    assert.equal((await restoreBackup(zip,{state,mode:'access'})).images,1);
    const restored = new Miniflare(convertV4MiniflareOptions({
      ...localStateOptions(state),
      // Use the real application but no OAuth credentials and no Mastodon access.
      modules:[
        {type:'ESModule',path:'build/index.js'},
        {type:'CompiledWasm',path:'build/index_bg.wasm'},
      ],
      bindings:{ACCESS_ISSUER:issuer,ACCESS_AUDIENCE:audience,ACCESS_OWNER_EMAIL:email,
        FOGDROP_ORIGIN:origin,FOGDROP_AUTH_MODE:'access'},
      outboundService: request => {
        assert.equal(request.url,issuer+'/cdn-cgi/access/certs');
        return Response.json({keys:[{...publicKey.export({format:'jwk'}),kid,alg:'RS256',use:'sig'}]});
      },
    }));
    try {
      const headers = {'Cf-Access-Jwt-Assertion':jwt, 'X-Fogdrop-Export':'1'};
      const forward = path => restored.dispatchFetch(origin+expPath+path,{headers});
      const restoredImage = await forward('mastodon-image?'+query);
      assert.equal(restoredImage.status,200,await restoredImage.clone().text());
      assert.deepEqual(Buffer.from(await restoredImage.arrayBuffer()),png);
      const restoredSettings = (await (await forward('mastodon_archive_settings')).json()).items;
      assert.equal(restoredSettings[0].enabled,0);
    } finally { await restored.dispose(); }
  } finally { await rm(root,{force:true,recursive:true}); }

  remoteAvailable = true;
  statuses = [status('101','private')];
  assert.equal((await postArchive('remove/101')).status,200);
  assert.equal((await postArchive('remove/101')).status,200);
  const deleted = await db.prepare('SELECT payload FROM mastodon_archive WHERE origin=?1 AND account_id=?2 AND post_id=?3').bind(upstream,'42','101').first();
  assert.equal(deleted.payload,null);
  assert.equal((await refreshPost('101')).status,404);
  assert.equal((await getImage('101','1')).status,404);
  assert.equal((await r2.list()).objects.length,0);
  assert.equal((await postArchive('refresh')).status,200);
  assert.equal((await getImage('101','1')).status,404);
  assert.equal((await r2.list()).objects.length,0);
  assert.deepEqual((await getArchive('?before=110')).items.map(i=>i.id),['100']);
  assert.equal((await postArchive('pause')).status,200);
  assert.equal((await postArchive('refresh')).status,409);

  // A different archive identity (including another Fogdrop owner) is not selected.
  await db.prepare('INSERT INTO mastodon_archive_settings VALUES (?1, ?2, ?3, ?4, ?5, 1)')
    .bind('different-owner',upstream,'42','inaccessible',Date.now()).run();
  await db.prepare('INSERT INTO mastodon_archive VALUES (?1, ?2, ?3, ?4, ?5)')
    .bind('different-owner',upstream,'42','999',JSON.stringify(status('999','private'))).run();
  assert.ok(!(await getArchive()).items.some(i=>i.id==='999'));
  assert.equal((await postArchive('remove/999')).status,200);
  const otherOwner = await db.prepare('SELECT payload FROM mastodon_archive WHERE owner_id=?1 AND post_id=?2').bind('different-owner','999').first();
  assert.ok(otherOwner.payload);
  assert.equal((await req(base + '/archive',{bearer:'invalid'})).status,401);
  assert.equal((await req(base + '/archive/remove/100',{method:'POST',cookie:session,requestOrigin:'https://other.example.org'})).status,403);

  const disconnect = await req(base + '/disconnect',{method:'POST',cookie:session});
  assert.equal(disconnect.status,200,await disconnect.clone().text());
  assert.ok(revoked);
  assert.equal((await req(base + '/posts',{cookie:session})).status,401);
  assert.equal((await (await req(base)).json()).archive_handle,'@owner@mastodon.example.org');
  assert.deepEqual((await getArchive('?before=110','')).items.map(i=>i.id),['100']);
  assert.equal((await postArchive('refresh','')).status,401);

  replacementAccount = true;
  const sessionOther = await connectAgain();
  assert.deepEqual((await getArchive('',sessionOther)).items,[]);
  assert.equal((await postArchive('remove/100',sessionOther)).status,200);

  replacementAccount = false;
  remoteAvailable = false;
  const sameAccountAgain = await connectAgain();
  const restored = (await getArchive('?before=110',sameAccountAgain)).items;
  assert.deepEqual(restored.map(i=>[i.id,i.created_at]),[['100','2026-12-04T08:53:12Z']]);
  // Connecting again turns saving back on.
  assert.equal((await postArchive('refresh',sameAccountAgain)).status,502);
  assert.deepEqual((await getArchive('?before=110',sameAccountAgain)).items,restored);
  console.log('OAuth and durable archive: server-side PKCE flow, public callback, app page, one connection per owner, catch-up, local removal, pause, disconnect and account isolation passed');
} finally {
  await mf.dispose();
  await rm(assets,{recursive:true,force:true});
}
