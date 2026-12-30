// FOGDROP_AUTH_MODE=session: first setup and password reset with the setup
// code (FOGDROP_SETUP_CODE), and the old secret once D1 holds the password.
// Runs the built Worker (build/) in Miniflare, like owner-session.mjs.
import { strict as assert } from 'node:assert';
import { mkdir, mkdtemp, readFile, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { test } from 'node:test';
import { Miniflare, convertV4MiniflareOptions } from 'miniflare';
import { hashPassword } from '../scripts/set-owner-password.mjs';

const origin = 'https://notes.example.org';
const cookieName = '__Host-fogdrop-owner';
const firstCode = 'first-setup-code-0001';
const secondCode = 'second-setup-code-0002';
const firstPassword = 'first owner password';
const secondPassword = 'second owner password';
const MIGRATIONS = ['0001_fogs.sql', '0002_drops.sql', '0003_source_entries.sql', '0004_daily_notes.sql',
  '0007_fog_images.sql', '0008_mastodon_archive.sql', '0020_native_devices.sql', '0021_owner_sessions.sql',
  '0022_users.sql'];

async function start(t, extraBindings) {
  const dir = await mkdtemp(join(tmpdir(), 'fogdrop-setup-'));
  const assets = join(dir, 'assets');
  await mkdir(assets);
  await writeFile(join(assets, 'index.html'), '<html>Private asset</html>');
  const options = bindings => convertV4MiniflareOptions({
    host: '127.0.0.1',
    name: 'fogdrop-setup-test',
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
      ...bindings,
    },
    d1Databases: { DB: 'owner-setup-test-db' },
    d1Persist: join(dir, 'd1'),
    ratelimits: {
      DEVICE_PAIR_LIMIT: { namespace_id: '2020', simple: { limit: 12, period: 60 } },
      DEVICE_API_LIMIT: { namespace_id: '2021', simple: { limit: 120, period: 60 } },
      LOGIN_LIMIT: { namespace_id: '2022', simple: { limit: 100, period: 60 } },
    },
    assets: {
      directory: assets, binding: 'WEB', run_worker_first: true,
      routerConfig: { has_user_worker: true },
      assetConfig: { not_found_handling: 'single-page-application' },
    },
    outboundService: request => {
      throw new Error('Unexpected outbound request: ' + request.url);
    },
  });
  const mf = new Miniflare(options(extraBindings));
  t.after(async () => {
    await mf.dispose();
    await rm(dir, { recursive: true, force: true });
  });
  const db = await mf.getD1Database('DB');
  for (const name of MIGRATIONS) {
    const script = await readFile(new URL('../migrations/' + name, import.meta.url), 'utf8');
    for (const sql of script.replace(/--[^\n]*/g, '').split(';').map(s => s.trim()).filter(Boolean)) {
      await db.prepare(sql).run();
    }
  }
  const req = (path, init = {}) => mf.dispatchFetch(origin + path, { redirect: 'manual', ...init });
  const post = (path, fields, headers = { Origin: origin }) => req(path, {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded', 'CF-Connecting-IP': '203.0.113.9', ...headers },
    body: new URLSearchParams(fields).toString(),
  });
  return {
    mf, req, post,
    db: () => mf.getD1Database('DB'),
    // Changing a secret on the dashboard redeploys the Worker with the same D1.
    rebind: async bindings => mf.setOptions(options(bindings)),
    setup: (code, password, confirm = password) => post('/api/v1/setup', { code, password, confirm }),
    login: password => post('/api/v1/session', { password }),
  };
}

const cookieOf = res => {
  const setCookie = res.headers.get('set-cookie');
  assert.match(setCookie ?? '', new RegExp('^' + cookieName + '=[A-Za-z0-9_-]{43};'));
  return { Cookie: setCookie.split(';')[0] };
};

test('new install: no password until the setup code is set', async t => {
  const w = await start(t, {});
  assert.equal((await w.req('/')).headers.get('location'), '/login');
  assert.equal((await w.req('/login')).headers.get('location'), '/setup');
  const page = await w.req('/setup');
  assert.equal(page.status, 200);
  assert.match(page.headers.get('content-security-policy'), /default-src 'none'/);
  const html = await page.text();
  assert.match(html, /FOGDROP_SETUP_CODE/);
  assert.doesNotMatch(html, /<form/);
  assert.equal((await w.login('anything at all')).headers.get('location'), '/setup');
  // Without a code, or with one too short to trust, the form does nothing.
  assert.equal((await w.setup('x'.repeat(20), firstPassword)).headers.get('location'), '/setup');
  await w.rebind({ FOGDROP_SETUP_CODE: 'too-short' });
  assert.doesNotMatch(await w.req('/setup').then(r => r.text()), /<form/);
  assert.equal((await w.setup('too-short', firstPassword)).headers.get('location'), '/setup');
  assert.equal((await (await w.db()).prepare('SELECT COUNT(*) AS n FROM users').first()).n, 0);
});

test('first setup, then a reset with a new code', async t => {
  const w = await start(t, { FOGDROP_SETUP_CODE: firstCode });
  const first = await w.req('/setup');
  assert.equal(first.status, 200);
  assert.equal(first.headers.get('referrer-policy'), 'same-origin');
  const html = await first.text();
  assert.match(html, /はじめての設定/);
  assert.match(html, /action="\/api\/v1\/setup"/);
  assert.doesNotMatch(html, new RegExp(firstCode));
  assert.doesNotMatch(await w.req('/setup?error=%3Cscript%3E').then(r => r.text()), /<script/i);
  assert.equal((await w.req('/api/v1/setup')).status, 405);

  // Refusals set no cookie and create nothing.
  for (const [fields, headers, status, location] of [
    [{ code: 'wrong-setup-code-0000', password: firstPassword, confirm: firstPassword }, undefined, 303, '/setup?error=code'],
    [{ code: firstCode, password: firstPassword, confirm: 'something else!' }, undefined, 303, '/setup?error=mismatch'],
    [{ code: firstCode, password: 'too short', confirm: 'too short' }, undefined, 303, '/setup?error=length'],
    [{ code: firstCode, password: firstPassword, confirm: firstPassword }, {}, 403, null],
    [{ code: firstCode, password: firstPassword, confirm: firstPassword }, { Origin: 'https://evil.example.org' }, 403, null],
  ]) {
    const res = await w.post('/api/v1/setup', fields, headers);
    assert.equal(res.status, status, JSON.stringify(fields));
    assert.equal(res.headers.get('location'), location);
    assert.equal(res.headers.get('set-cookie'), null);
  }
  assert.equal((await w.post('/api/v1/setup', { code: firstCode })).status, 400);
  let db = await w.db();
  assert.equal((await db.prepare('SELECT COUNT(*) AS n FROM users').first()).n, 0);

  // Setup logs the owner in. Only hashes are stored.
  const done = await w.setup(firstCode, firstPassword);
  assert.equal(done.status, 303);
  assert.equal(done.headers.get('location'), '/');
  const cookie = cookieOf(done);
  assert.equal((await w.req('/api/v1/fogs', { headers: cookie })).status, 200);
  const created = await db.prepare('SELECT * FROM users').first();
  assert.equal(created.id, 'access-owner');
  assert.match(created.password_hash, /^pbkdf2-sha256\$100000\$/);
  assert.match(created.setup_code_hash, /^pbkdf2-sha256\$10000\$/);
  const stored = JSON.stringify(created);
  assert.ok(!stored.includes(firstPassword) && !stored.includes(firstCode));
  const fog = { id: crypto.randomUUID(), body: 'kept across a reset' };
  assert.equal((await w.req('/api/v1/fogs', {
    method: 'POST', headers: { ...cookie, Origin: origin, 'Content-Type': 'application/json', 'Sec-Fetch-Site': 'same-origin' },
    body: JSON.stringify(fog),
  })).status, 201);

  // The login page works now, and the same code cannot be used again.
  assert.equal((await w.req('/login')).status, 200);
  assert.match(await w.req('/setup').then(r => r.text()), /パスワードの再設定/);
  assert.equal((await w.login(firstPassword)).status, 303);
  assert.equal((await w.login('wrong password!')).headers.get('location'), '/login?error=1');
  const again = await w.setup(firstCode, secondPassword);
  assert.equal(again.headers.get('location'), '/setup?error=used');
  assert.equal(again.headers.get('set-cookie'), null);
  assert.equal((await w.login(secondPassword)).headers.get('location'), '/login?error=1');

  // A new code on the dashboard resets the password once and signs out
  // every browser; the data stays.
  await w.rebind({ FOGDROP_SETUP_CODE: secondCode });
  db = await w.db();
  assert.equal((await w.setup(firstCode, secondPassword)).headers.get('location'), '/setup?error=code');
  const reset = await w.setup(secondCode, secondPassword);
  assert.equal(reset.status, 303);
  const fresh = cookieOf(reset);
  assert.equal((await w.req('/api/v1/fogs', { headers: cookie })).status, 401);
  const list = await w.req('/api/v1/fogs', { headers: fresh });
  assert.equal(list.status, 200);
  assert.ok(JSON.stringify(await list.json()).includes('kept across a reset'));
  assert.equal((await db.prepare('SELECT COUNT(*) AS n FROM owner_sessions').first()).n, 1);
  assert.equal((await w.login(firstPassword)).headers.get('location'), '/login?error=1');
  assert.equal((await w.login(secondPassword)).status, 303);
  assert.equal((await w.setup(secondCode, firstPassword)).headers.get('location'), '/setup?error=used');

  // Removing the code closes the setup page.
  await w.rebind({});
  assert.equal((await w.req('/setup')).headers.get('location'), '/login');
});

test('the old secret stops counting once D1 has the password', async t => {
  const oldPassword = 'password from the secret';
  const w = await start(t, { FOGDROP_OWNER_PASSWORD_HASH: hashPassword(oldPassword) });
  assert.equal((await w.login(oldPassword)).status, 303);
  // A reset with a setup code replaces the moved hash; the secret is ignored.
  await w.rebind({ FOGDROP_OWNER_PASSWORD_HASH: hashPassword(oldPassword), FOGDROP_SETUP_CODE: firstCode });
  assert.match(await w.req('/setup').then(r => r.text()), /パスワードの再設定/);
  assert.equal((await w.setup(firstCode, firstPassword)).status, 303);
  assert.equal((await w.login(oldPassword)).headers.get('location'), '/login?error=1');
  assert.equal((await w.login(firstPassword)).status, 303);
  // A new secret value does not log in either.
  await w.rebind({ FOGDROP_OWNER_PASSWORD_HASH: hashPassword(secondPassword) });
  assert.equal((await w.login(secondPassword)).headers.get('location'), '/login?error=1');
  assert.equal((await w.login(firstPassword)).status, 303);
});
