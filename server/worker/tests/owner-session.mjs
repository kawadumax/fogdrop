// FOGDROP_AUTH_MODE=session: the Worker's own owner login replaces Access.
// Runs the built Worker (build/) in Miniflare, like access-private.mjs.
import { strict as assert } from 'node:assert';
import { randomUUID } from 'node:crypto';
import { mkdtemp, readFile, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { test } from 'node:test';
import { Miniflare, convertV4MiniflareOptions } from 'miniflare';
import { hashPassword } from '../scripts/set-owner-password.mjs';

const origin = 'https://notes.example.org';
const password = 'correct horse battery staple';
const cookieName = '__Host-fogdrop-owner';
const MIGRATIONS = ['0001_fogs.sql', '0002_drops.sql', '0003_source_entries.sql', '0004_daily_notes.sql',
  '0007_fog_images.sql', '0008_mastodon_archive.sql', '0020_native_devices.sql', '0021_owner_sessions.sql',
  '0022_ingest.sql', '0022_users.sql'];

test('session mode: login page, cookie sessions, devices and logout', async t => {
  const ownerHash = hashPassword(password);
  const assets = await mkdtemp(join(tmpdir(), 'fogdrop-session-'));
  await writeFile(join(assets, 'index.html'), '<html>Private asset</html>');
  await writeFile(join(assets, 'main.js'), '/* Private JS */');
  const mf = new Miniflare(convertV4MiniflareOptions({
    host: '127.0.0.1',
    name: 'fogdrop-session-test',
    compatibilityDate: '2026-12-04',
    modules: [
      { type: 'ESModule', path: 'build/index.js' },
      { type: 'CompiledWasm', path: 'build/index_bg.wasm' },
    ],
    bindings: {
      FOGDROP_AUTH_MODE: 'session',
      FOGDROP_ORIGIN: origin,
      FOGDROP_DEVICE_INGRESS: 'combined_path',
      FOGDROP_UNIFIED_API: '1',
      FOGDROP_OWNER_PASSWORD_HASH: ownerHash,
      // Access settings and a local token must not open anything in session mode.
      ACCESS_ISSUER: 'https://fogdrop-test.cloudflareaccess.com',
      ACCESS_AUDIENCE: 'a'.repeat(64),
      ACCESS_OWNER_EMAIL: 'owner@example.org',
      FOGDROP_LOCAL: '1', FOGDROP_LOCAL_TOKEN: 'x'.repeat(64),
    },
    d1Databases: { DB: 'owner-session-test-db' },
    ratelimits: {
      DEVICE_PAIR_LIMIT: { namespace_id: '2010', simple: { limit: 12, period: 60 } },
      DEVICE_API_LIMIT: { namespace_id: '2011', simple: { limit: 120, period: 60 } },
      LOGIN_LIMIT: { namespace_id: '2012', simple: { limit: 6, period: 60 } },
    },
    assets: {
      directory: assets, binding: 'WEB', run_worker_first: true,
      routerConfig: { has_user_worker: true },
      assetConfig: { not_found_handling: 'single-page-application' },
    },
    outboundService: request => {
      throw new Error('Unexpected outbound request: ' + request.url);
    },
  }));
  t.after(async () => {
    await mf.dispose();
    await rm(assets, { recursive: true, force: true });
  });
  const db = await mf.getD1Database('DB');
  for (const name of MIGRATIONS) {
    const script = await readFile(new URL('../migrations/' + name, import.meta.url), 'utf8');
    for (const sql of script.replace(/--[^\n]*/g, '').split(';').map(s => s.trim()).filter(Boolean)) {
      await db.prepare(sql).run();
    }
  }

  const req = (path, options = {}) => mf.dispatchFetch(origin + path, { redirect: 'manual', ...options });
  const login = (pw, headers = { Origin: origin }) => req('/api/v1/session', {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded', 'CF-Connecting-IP': '203.0.113.7', ...headers },
    body: new URLSearchParams({ password: pw }).toString(),
  });
  const api = '/api/v1/fogs';

  // Public: only the login page. Pages redirect, API calls get 401.
  const page = await req('/login');
  // "no-referrer" would make browsers send `Origin: null` on the login POST.
  assert.equal(page.headers.get('referrer-policy'), 'same-origin');
  assert.equal(page.status, 200);
  assert.match(page.headers.get('content-type'), /text\/html/);
  assert.match(page.headers.get('content-security-policy'), /default-src 'none'/);
  assert.match(page.headers.get('content-security-policy'), /frame-ancestors 'none'/);
  const html = await page.text();
  assert.match(html, /action="\/api\/v1\/session"/);
  assert.doesNotMatch(html, /<script/i);
  assert.doesNotMatch(await req('/login?error=%3Cscript%3E').then(r => r.text()), /<script/i);
  for (const path of ['/', '/main.js', '/some/deep/page']) {
    const res = await req(path);
    assert.equal(res.status, 303, path);
    assert.equal(res.headers.get('location'), '/login');
  }
  for (const headers of [{}, { 'Cf-Access-Jwt-Assertion': 'a.b.c' }, { Authorization: 'Bearer ' + 'x'.repeat(64) },
    { Cookie: cookieName + '=' + 'A'.repeat(43) }]) {
    const res = await req(api, { headers });
    assert.equal(res.status, 401, JSON.stringify(headers));
    assert.equal((await res.json()).error.code, 'unauthorized');
  }
  assert.equal((await req('/api/v1/session')).status, 405);
  assert.equal((await mf.dispatchFetch('https://unintended.example.org/login', { redirect: 'manual' })).status, 404);

  // Failed logins never set a cookie.
  for (const [pw, headers, status, location] of [
    ['wrong password', undefined, 303, '/login?error=1'],
    [password, {}, 403, null],
    [password, { Origin: 'https://evil.example.org' }, 403, null],
  ]) {
    const res = await login(pw, headers);
    assert.equal(res.status, status);
    assert.equal(res.headers.get('location'), location);
    assert.equal(res.headers.get('set-cookie'), null);
  }
  const json = await req('/api/v1/session', {
    method: 'POST', headers: { Origin: origin, 'Content-Type': 'application/json' },
    body: JSON.stringify({ password }),
  });
  assert.equal(json.status, 415);
  // An install that still has the secret has no setup page to show.
  assert.equal((await req('/setup')).headers.get('location'), '/login');
  assert.equal((await db.prepare('SELECT COUNT(*) AS n FROM users').first()).n, 0);

  // Successful login. The secret's hash moves into D1 once, unchanged.
  const ok = await login(password);
  assert.equal(ok.status, 303, await ok.clone().text());
  assert.equal(ok.headers.get('location'), '/');
  const setCookie = ok.headers.get('set-cookie');
  assert.match(setCookie, new RegExp('^' + cookieName + '=[A-Za-z0-9_-]{43};'));
  for (const flag of ['HttpOnly', 'Secure', 'SameSite=Lax', 'Path=/']) assert.ok(setCookie.includes(flag), flag);
  const token = setCookie.split(';')[0].split('=')[1];
  const rows = await db.prepare('SELECT * FROM owner_sessions').all();
  assert.equal(rows.results.length, 1);
  assert.equal(rows.results[0].owner_id, 'access-owner');
  assert.ok(!JSON.stringify(rows).includes(token));
  const users = await db.prepare('SELECT * FROM users').all();
  assert.equal(users.results.length, 1);
  assert.equal(users.results[0].id, 'access-owner');
  assert.equal(users.results[0].password_hash, ownerHash);
  assert.equal(users.results[0].setup_code_hash, null);
  const cookie = { Cookie: cookieName + '=' + token };

  // Pages and API with the cookie.
  const home = await req('/', { headers: cookie });
  assert.equal(home.status, 200);
  assert.match(await home.text(), /Private asset/);
  assert.equal((await req('/main.js', { headers: cookie }).then(r => r.text())), '/* Private JS */');
  const body = JSON.stringify({ id: randomUUID(), body: 'Written in the browser' });
  const post = headers => req(api, { method: 'POST', headers: { ...cookie, 'Content-Type': 'application/json', ...headers }, body });
  assert.equal((await post({})).status, 403);
  assert.equal((await post({ Origin: 'https://evil.example.org' })).status, 403);
  const created = await post({ Origin: origin });
  assert.equal(created.status, 201, await created.clone().text());
  const listed = await req(api, { headers: { ...cookie, 'Sec-Fetch-Site': 'same-origin' } });
  assert.equal(listed.status, 200, await listed.clone().text());
  assert.equal((await listed.json()).items[0].body, 'Written in the browser');
  // The shared product API refuses cross-site browser requests even with the cookie.
  assert.equal((await req(api, { headers: { ...cookie, 'Sec-Fetch-Site': 'cross-site' } })).status, 403);
  // Backup export works in session mode as in Access mode.
  const exported = await req('/api/v1/export/fogs', { headers: { ...cookie, 'X-Fogdrop-Export': '1' } });
  assert.equal(exported.status, 200, await exported.clone().text());
  // Mastodon routes are owner routes in session mode too (not configured here).
  assert.equal((await req('/api/v1/mastodon/oauth/start', { method: 'POST', headers: { Origin: origin } })).status, 401);
  assert.notEqual((await req('/api/v1/mastodon/oauth/start', { method: 'POST', headers: { ...cookie, Origin: origin } })).status, 401);

  // Pair the Android app with the browser session; the device uses its own token.
  const paired = await req('/api/v1/devices', { method: 'POST', headers: { ...cookie, Origin: origin } });
  assert.equal(paired.status, 201, await paired.clone().text());
  const { code, origin: deviceBase } = await paired.json();
  assert.equal(deviceBase, origin + '/device');
  const redeemed = await mf.dispatchFetch(deviceBase + '/api/v1/device-session', {
    method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ code }),
  });
  assert.equal(redeemed.status, 201, await redeemed.clone().text());
  const device = { Authorization: 'Bearer ' + (await redeemed.json()).token, 'X-Fogdrop-Device-Api': 'shared-v1' };
  for (const url of [deviceBase + api, origin + api]) {
    const res = await mf.dispatchFetch(url, { headers: device });
    assert.equal(res.status, 200, url + ': ' + await res.clone().text());
    assert.equal((await res.json()).items[0].body, 'Written in the browser');
  }
  // A device token is not a browser session.
  assert.equal((await req('/api/v1/devices', { headers: device })).status, 401);

  // Logout ends this session only.
  const second = (await login(password)).headers.get('set-cookie').split(';')[0];
  assert.equal((await req('/api/v1/session/logout', { method: 'POST', headers: cookie })).status, 403);
  const out = await req('/api/v1/session/logout', { method: 'POST', headers: { ...cookie, Origin: origin } });
  assert.equal(out.status, 303);
  assert.equal(out.headers.get('location'), '/login');
  assert.match(out.headers.get('set-cookie'), /Max-Age=0/);
  assert.equal((await req(api, { headers: cookie })).status, 401);
  assert.equal((await req('/', { headers: cookie })).status, 303);
  assert.equal((await req(api, { headers: { Cookie: second } })).status, 200);

  // Expired sessions stop working and are pruned on the next login.
  await db.prepare('UPDATE owner_sessions SET expires_at_ms = 0').run();
  assert.equal((await req(api, { headers: { Cookie: second } })).status, 401);
  assert.equal((await login(password)).status, 303);
  assert.equal((await db.prepare('SELECT COUNT(*) AS n FROM owner_sessions').first()).n, 1);

  // Rate limit: the binding allows 6 attempts a minute. Requests refused for
  // their origin never reach it; the JSON one did, so this is the 6th and 7th.
  assert.equal((await login('wrong password')).headers.get('location'), '/login?error=1');
  const limited = await login(password);
  assert.equal(limited.headers.get('location'), '/login?error=rate');
  assert.equal(limited.headers.get('set-cookie'), null);
  assert.match(await req('/login?error=rate').then(r => r.text()), /試行が多すぎます/);
});
