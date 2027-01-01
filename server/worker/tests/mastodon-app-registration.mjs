// Without FOGDROP_MASTODON_CLIENT_ID/SECRET the Worker registers its own app
// on the instance at the first sign-in and keeps it in D1 (#149).
import assert from 'node:assert/strict';
import { createHash, generateKeyPairSync, sign } from 'node:crypto';
import { readFile, mkdtemp, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { Miniflare, Response, convertV4MiniflareOptions } from 'miniflare';

const issuer = 'https://fogdrop-test.cloudflareaccess.com';
const origin = 'https://notes.example.org';
const upstream = 'https://mastodon.example.org';
const base = '/api/v1/mastodon/oauth';
const call = base + '/callback';
const clientId = 'registered_client_NOT_A_SECRET';
const clientSecret = 'registered_secret_NOT_A_SECRET';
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
const assets = await mkdtemp(join(tmpdir(), 'fake-app-assets-'));
await writeFile(join(assets, 'index.html'), 'test');
let registrations = 0;
let registrationFails = false;
let challenge;
let revoked = 0;
const mf = new Miniflare(convertV4MiniflareOptions({
  host:'127.0.0.1',
  name:'fake-mastodon-app',
  compatibilityDate:'2026-12-04',
  modules:[
    {type:'ESModule',path:'build/index.js'},
    {type:'CompiledWasm',path:'build/index_bg.wasm'},
  ],
  bindings:{
    ACCESS_ISSUER:issuer, ACCESS_AUDIENCE:audience, ACCESS_OWNER_EMAIL:email, FOGDROP_ORIGIN:origin, FOGDROP_AUTH_MODE:'access',
    FOGDROP_DEVICE_INGRESS:'combined_path', FOGDROP_UNIFIED_API:'1', FOGDROP_MASTODON_ORIGIN:upstream,
    FOGDROP_DATA_KEY:Buffer.alloc(32, 1).toString('base64url'),
  },
  d1Databases:{DB:'fake-mastodon-app-db'},
  r2Buckets:{IMAGES:'fake-mastodon-app-images'},
  ratelimits: {
    DEVICE_PAIR_LIMIT:{namespace_id:'3101',simple:{limit:12,period:60}},
    DEVICE_API_LIMIT:{namespace_id:'3102',simple:{limit:120,period:60}},
  },
  assets:{directory:assets,binding:'WEB',run_worker_first:true,routerConfig:{has_user_worker:true}},
  outboundService:async request => {
    const url = new URL(request.url);
    if (url.origin === issuer) return Response.json({keys:[{...publicKey.export({format:'jwk'}),kid,alg:'RS256',use:'sig'}]});
    assert.equal(url.origin, upstream);
    if (url.pathname === '/api/v1/apps') {
      assert.equal(request.method, 'POST');
      assert.equal(request.headers.get('Authorization'), null);
      const params = new URLSearchParams(await request.text());
      assert.equal(params.get('client_name'), 'Fogdrop');
      assert.equal(params.get('redirect_uris'), origin + call);
      assert.equal(params.get('scopes'), 'read:accounts read:statuses');
      registrations++;
      if (registrationFails) return Response.json({error:'busy'}, {status:503});
      return Response.json({id:'1', name:'Fogdrop', client_id:clientId, client_secret:clientSecret});
    }
    if (url.pathname === '/oauth/token') {
      const params = new URLSearchParams(await request.text());
      assert.equal(params.get('client_id'), clientId);
      assert.equal(params.get('client_secret'), clientSecret);
      assert.equal(params.get('redirect_uri'), origin + call);
      assert.equal(createHash('sha256').update(params.get('code_verifier')).digest('base64url'), challenge);
      return Response.json({access_token:token,token_type:'Bearer',scope:'read:accounts read:statuses'});
    }
    if (url.pathname === '/oauth/revoke') {
      const params = new URLSearchParams(await request.text());
      assert.equal(params.get('client_id'), clientId);
      assert.equal(params.get('client_secret'), clientSecret);
      revoked++;
      return Response.json({});
    }
    assert.equal(request.headers.get('Authorization'), 'Bearer ' + token);
    assert.equal(url.pathname, '/api/v1/accounts/verify_credentials');
    return Response.json({id:'42',username:'owner'});
  },
}));
const req = (path, method='GET') => mf.dispatchFetch(origin + path, {
  method, redirect:'manual', headers:{'Cf-Access-Jwt-Assertion':jwt, ...method === 'POST' ? {Origin:origin} : {}},
});
const start = async () => {
  const res = await req(base + '/start', 'POST');
  assert.equal(res.status, 200, await res.clone().text());
  return new URL((await res.json()).authorization_url);
};
try {
  const db = await mf.getD1Database('DB');
  for (const migration of ['0006_mastodon_oauth_sessions.sql','0008_mastodon_archive.sql','0025_mastodon_apps.sql']) {
    await db.exec((await readFile('./migrations/' + migration, 'utf8')).replace(/--[^\n]*/g, '').replace(/\s+/g, ' '));
  }
  // Reading the status registers nothing.
  const status = await req(base);
  assert.equal(status.status, 200, await status.clone().text());
  assert.equal((await status.json()).available, true);
  assert.equal(registrations, 0);

  // A failed registration keeps nothing, and the next sign-in tries again.
  registrationFails = true;
  assert.equal((await req(base + '/start', 'POST')).status, 502);
  assert.equal((await db.prepare('SELECT count(*) AS n FROM mastodon_apps').first()).n, 0);
  registrationFails = false;

  const first = await start();
  assert.equal(registrations, 2);
  assert.equal(first.searchParams.get('client_id'), clientId);
  assert.equal(first.searchParams.get('redirect_uri'), origin + call);
  const app = await db.prepare('SELECT origin, redirect_uri, client_id, sealed_secret FROM mastodon_apps').first();
  assert.equal(app.origin, upstream);
  assert.equal(app.redirect_uri, origin + call);
  assert.equal(app.client_id, clientId);
  assert.ok(!app.sealed_secret.includes(clientSecret));
  assert.match(app.sealed_secret, /^v1\.1\./);

  // The second sign-in reuses the app.
  const second = await start();
  assert.equal(registrations, 2);
  assert.equal(second.searchParams.get('client_id'), clientId);
  challenge = second.searchParams.get('code_challenge');
  const done = await mf.dispatchFetch(origin + call + '?code=fake_code&state=' + second.searchParams.get('state'), {redirect:'manual'});
  assert.equal(done.status, 303, await done.clone().text());
  assert.equal(done.headers.get('Location'), '/?mastodon_oauth=connected');
  assert.equal((await (await req(base)).json()).handle, '@owner@mastodon.example.org');

  const disconnect = await req(base + '/disconnect', 'POST');
  assert.equal(disconnect.status, 200, await disconnect.clone().text());
  assert.equal((await disconnect.json()).revoked, true);
  assert.equal(revoked, 1);

  // A row sealed with another data key is replaced by a new registration.
  await db.prepare('UPDATE mastodon_apps SET sealed_secret = ?1').bind('v1.1.unreadable').run();
  const third = await start();
  assert.equal(registrations, 3);
  assert.equal(third.searchParams.get('client_id'), clientId);
  assert.equal((await db.prepare('SELECT count(*) AS n FROM mastodon_apps').first()).n, 1);
} finally {
  await mf.dispose();
  await rm(assets, {recursive:true, force:true});
}
