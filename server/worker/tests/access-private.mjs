import { strict as assert } from 'node:assert';
import { generateKeyPairSync, randomUUID, sign } from 'node:crypto';
import { mkdtemp, readFile, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { test } from 'node:test';
import { Miniflare, Response, convertV4MiniflareOptions } from 'miniflare';
import { migrationLine } from '../scripts/restore-backup.mjs';

const issuer = 'https://fogdrop-test.cloudflareaccess.com';
const origin = 'https://notes.example.org';
const otherOrigin = 'https://native.example.org';
const audience = 'a'.repeat(64);
const kid = 'c'.repeat(64);
const email = 'owner@example.org';
const noon = Math.floor(Date.now() / 1000);
const defaults = { iss: issuer, aud: [audience], sub: 'owner-123', email, iat: noon - 60, exp: noon + 3600 };
const encode = value => Buffer.from(JSON.stringify(value)).toString('base64url');

test('private Worker verifies Access and device assertions', async t => {
  const { privateKey, publicKey } = generateKeyPairSync('rsa', { modulusLength: 2048 });
  const forgedKey = generateKeyPairSync('rsa', { modulusLength: 2048 }).privateKey;
  const createJwt = (claims = {}, header = {}, key = privateKey) => {
    const message = encode({ alg: 'RS256', kid, ...header }) + '.' + encode({ ...defaults, ...claims });
    return message + '.' + sign('RSA-SHA256', Buffer.from(message), key).toString('base64url');
  };
  const assets = await mkdtemp(join(tmpdir(), 'fogdrop-access-'));
  await writeFile(join(assets, 'index.html'), '<html>Private asset</html>');
  await writeFile(join(assets, 'main.js'), '/* Private JS */');
  let outbounds = 0;
  const mf = new Miniflare(convertV4MiniflareOptions({
    host: '127.0.0.1',
    name: 'fogdrop-access-test',
    compatibilityDate: '2026-12-04',
    modules: [
      { type: 'ESModule', path: 'build/index.js' },
      { type: 'CompiledWasm', path: 'build/index_bg.wasm' },
    ],
    bindings: {
      ACCESS_ISSUER: issuer, ACCESS_AUDIENCE: audience, ACCESS_OWNER_EMAIL: email,
      FOGDROP_ORIGIN: origin, FOGDROP_AUTH_MODE: 'access', FOGDROP_DEVICE_INGRESS: 'combined_path',
      // Even a local token + flag must be ignored in Access mode.
      FOGDROP_LOCAL: '1', FOGDROP_LOCAL_TOKEN: 'x'.repeat(64),
      FOGDROP_MASTODON_ORIGIN: 'https://mastodon.example.org',
      FOGDROP_MASTODON_CLIENT_ID: 'fixture_client',
      FOGDROP_MASTODON_CLIENT_SECRET: 'fixture_secret',
      FOGDROP_DATA_KEY: 'A'.repeat(43),
    },
    d1Databases: { DB: 'private-auth-test-db' },
    ratelimits: {
      DEVICE_PAIR_LIMIT: { namespace_id: '1010', simple: { limit: 12, period: 60 } },
      DEVICE_API_LIMIT: { namespace_id: '1011', simple: { limit: 120, period: 60 } },
    },
    assets: {
      directory: assets, binding: 'WEB', run_worker_first: true,
      routerConfig: { has_user_worker: true },
      assetConfig: { not_found_handling: 'single-page-application' },
    },
    outboundService: request => {
      assert.equal(request.url, issuer + '/cdn-cgi/access/certs');
      outbounds++;
      return Response.json({ keys: [{ ...publicKey.export({ format: 'jwk' }), kid, alg: 'RS256', use: 'sig' }] });
    },
  }));
  t.after(async () => {
    await mf.dispose();
    await rm(assets, { recursive: true, force: true });
  });

  const api = '/api/v1/fogs';
  const headers = jwt => ({ 'Cf-Access-Jwt-Assertion': jwt });
  const req = (path, options) => mf.dispatchFetch(origin + path, options);
  for (const path of ['/', '/index.html', '/main.js', api]) {
    const response = await req(path, { headers: {
      'Cf-Access-Authenticated-User-Email': email,
      Authorization: 'Bearer ' + 'x'.repeat(64),
    } });
    assert.equal(response.status, 401, path + ": " + await response.clone().text());
    assert.equal((await response.json()).error.code, 'unauthorized');
  }
  assert.equal(outbounds, 0);

  for (const jwt of [
    createJwt({ aud: ['other'] }),
    createJwt({ email: 'another@example.org' }),
    createJwt({ iss: 'https://other.cloudflareaccess.com' }),
    createJwt({ exp: noon - 1 }),
    createJwt({ nbf: noon + 1000 }),
    createJwt({}, { alg: 'HS256' }),
  ]) {
    assert.equal((await req(api, { headers: headers(jwt) })).status, 401);
  }
  assert.equal(outbounds, 0);

  const tampered = createJwt({}, {}, forgedKey);
  assert.equal((await req(api, { headers: headers(tampered) })).status, 401);
  assert.equal(outbounds, 1);
  assert.equal((await req(api, { headers: headers(createJwt({}, { kid: 'd'.repeat(64) })) })).status, 401);
  assert.equal(outbounds, 1); // Unknown kid does not multiply outbound requests.

  const authorized = headers(createJwt());
  const asset = await req('/main.js', { headers: authorized });
  assert.equal(asset.status, 200, await asset.clone().text());
  assert.equal(await asset.text(), '/* Private JS */');
  assert.equal(asset.headers.get('cache-control'), 'private, no-store');
  const home = await req('/', { headers: authorized });
  assert.equal(home.status, 200, await home.clone().text());
  assert.match(await home.text(), /Private asset/);

  const db = await mf.getD1Database('DB');
  const sql = await readFile(new URL('../migrations/0001_fogs.sql', import.meta.url), 'utf8');
  await db.exec(sql.replace(/\s+/g, ' '));
  const imageSql = await readFile(new URL('../migrations/0007_fog_images.sql', import.meta.url), 'utf8');
  await db.exec(imageSql.trim());
  // The Fog source columns: the export includes them.
  await db.exec(migrationLine(await readFile(new URL('../migrations/0022_ingest.sql', import.meta.url), 'utf8')));
  const deviceSql = await readFile(new URL('../migrations/0020_native_devices.sql', import.meta.url), 'utf8');
  await db.exec(deviceSql.replace(/\s+/g, ' '));
  const weatherSql = await readFile(new URL('../migrations/0003_source_entries.sql', import.meta.url), 'utf8');
  await db.exec(weatherSql.replace(/\s+/g, ' '));
  const weatherPut = originHeader => req('/api/v1/weather/settings', {
    method: 'PUT',
    headers: { ...authorized, 'Content-Type': 'application/json', ...(originHeader && { Origin: originHeader }) },
    body: JSON.stringify({ enabled: true, region: 'fukuoka' }),
  });
  assert.equal((await weatherPut('https://other.example.org')).status, 403);
  assert.equal((await weatherPut(null)).status, 403);
  assert.equal((await weatherPut(origin)).status, 204);
  assert.equal((await req('/api/v1/weather/settings', { headers: authorized }).then(r => r.json())).region, 'fukuoka');
  const body = JSON.stringify({ id: randomUUID(), body: 'A private Fog' });
  const post = (originHeader) => req(api, {
    method: 'POST',
    headers: { ...authorized, 'Content-Type': 'application/json', ...(originHeader && { Origin: originHeader }) },
    body,
  });
  assert.equal((await post('https://other.example.org')).status, 403);
  assert.equal((await post(null)).status, 403);
  const saved = await post(origin);
  assert.equal(saved.status, 201, await saved.clone().text());
  assert.equal((await req(api, { headers: authorized }).then(r => r.json())).items[0].body, 'A private Fog');
  const exportPath = '/api/v1/export/fogs';
  const exportHeaders = {...authorized, 'X-Fogdrop-Export':'1'};
  assert.equal((await req(exportPath)).status,401);
  assert.equal((await req(exportPath,{headers:authorized})).status,403);
  assert.equal((await req(exportPath,{headers:{...exportHeaders,'Sec-Fetch-Site':'cross-site'}})).status,403);
  assert.equal((await req(exportPath,{method:'POST',headers:{...exportHeaders,Origin:origin}})).status,405);
  const foreign = ["external-owner",randomUUID(), "Do not include this user", '0'.repeat(64)];
  await db.prepare('INSERT INTO fogs(owner_id,id,body,create_hash,created_at_ms,updated_at_ms,revision) VALUES (?,?,?,?,1,1,1)')
    .bind(...foreign).run();
  const ids = new Set();
  for(let i=0;i<17;i++) {
    const id = randomUUID();
    ids.add(id);
    await db.prepare('INSERT INTO fogs(owner_id,id,body,create_hash,created_at_ms,updated_at_ms,revision) SELECT owner_id,?,?,?,1,1,1 FROM fogs WHERE body=?')
      .bind(id, 'page fixture', '1'.repeat(64), 'A private Fog').run();
  }
  const page1 = await req(exportPath,{headers:exportHeaders});
  assert.equal(page1.status,200,await page1.clone().text());
  assert.equal(page1.headers.get('cache-control'),'private, no-store');
  const {items:first,next} = await page1.json();
  assert.equal(first.length,16);
  assert.ok(next);
  const page2 = await req(exportPath+'?after='+encodeURIComponent(next),{headers:exportHeaders});
  assert.equal(page2.status,200,await page2.clone().text());
  const {items:last,next:end} = await page2.json();
  assert.equal(end,null);
  assert.equal([...first,...last].length,18);
  for(const id of ids) assert.ok([...first,...last].some(row=>row.id===id));
  assert.ok(![...first,...last].some(row=>row.id===foreign[1] || 'owner_id' in row || 'create_hash' in row));
  assert.equal((await mf.dispatchFetch('https://unintended.example.org' + api, { headers: authorized })).status, 404);

  const dropApi = '/api/v1/drops';
  for (const name of ['0002_drops.sql', '0024_drop_aliases.sql', '0004_daily_notes.sql', '0008_mastodon_archive.sql']) {
    const script = await readFile(new URL('../migrations/' + name, import.meta.url), 'utf8');
    for (const sql of script.split(';').map(value => value.trim()).filter(Boolean)) {
      await db.prepare(sql).run();
    }
  }

  // Device credentials are allowed only under /device on the Web origin.
  const devices = '/api/v1/devices';
  const exchange = '/api/v1/device-session';
  const nativeBase = origin + '/device';
  const native = (path, options) => mf.dispatchFetch(nativeBase + path, options);
  const management = { ...authorized, Origin: origin };
  assert.equal((await req(devices, { method: 'POST', headers: { Origin: origin } })).status, 401);
  assert.equal((await req(devices, { method: 'POST', headers: authorized })).status, 403);
  const createPair = () => req(devices, { method: 'POST', headers: management });
  const redeem = code => native(exchange, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ code }),
  });
  assert.equal((await native(api)).status, 401);
  assert.equal((await native('/main.js', { headers: authorized })).status, 404);
  assert.equal((await native(devices, { method: 'POST', headers: management })).status, 404);
  const paired = await createPair();
  assert.equal(paired.status, 201, await paired.clone().text());
  assert.equal(paired.headers.get('cache-control'), 'private, no-store');
  const { id: deviceId, code, origin: returnedOrigin } = await paired.json();
  assert.equal(returnedOrigin, nativeBase);
  const registrations = await req(devices, { headers: authorized }).then(r => r.json());
  assert.equal(registrations.devices[0].id, deviceId);
  assert.equal(registrations.devices[0].token_expires_at_ms, null);
  assert.ok(!JSON.stringify(registrations).includes(code));
  assert.ok(!JSON.stringify(await db.prepare('SELECT * FROM native_devices').all()).includes(code));

  const race = await Promise.all([redeem(code), redeem(code)]);
  assert.deepEqual(race.map(r => r.status).sort(), [201, 401]);
  const { token } = await race.find(r => r.status === 201).json();
  assert.ok(!JSON.stringify(await db.prepare('SELECT * FROM native_devices').all()).includes(token));
  const deviceHeaders = { Authorization: 'Bearer ' + token, 'X-Fogdrop-Device-Api': 'shared-v1' };
  // The removed text-only client sent no marker; it is no longer served.
  const unmarked = { Authorization: 'Bearer ' + token };
  for (const path of [api, dropApi, '/api/v1/mastodon/archive']) {
    assert.equal((await native(path, { headers: unmarked })).status, 404, path);
  }
  assert.equal((await req(api, { headers: deviceHeaders })).status, 401);
  assert.equal((await native(api, { headers: { ...deviceHeaders, Origin: origin } })).status, 401);
  assert.equal((await native('/api/v1/export/fogs', { headers: deviceHeaders })).status, 404);
  assert.equal((await native('/api/v1/import/check', { method: 'POST', headers: deviceHeaders, body: '{}' })).status, 404);
  const onPhone = await native(api, { headers: deviceHeaders });
  assert.equal(onPhone.status, 200, await onPhone.clone().text());
  assert.equal((await onPhone.json()).items[0].body, 'A private Fog');
  // #204: a token in use is extended once less than half of its 30 days is left.
  const stored = async () => (await db.prepare('SELECT token_expires_at_ms AS e FROM native_devices WHERE id = ?').bind(deviceId).first()).e;
  const fresh = await stored();
  assert.equal(onPhone.headers.get('x-fogdrop-token-expires'), String(fresh));
  const day = 24 * 60 * 60 * 1000;
  await db.prepare('UPDATE native_devices SET token_expires_at_ms = ? WHERE id = ?').bind(Date.now() + day, deviceId).run();
  const renewed = await native(api, { headers: deviceHeaders });
  assert.equal(renewed.status, 200);
  const extended = await stored();
  assert.ok(extended > Date.now() + 29 * day, String(extended));
  assert.equal(renewed.headers.get('x-fogdrop-token-expires'), String(extended));

  const nativeId = randomUUID();
  const fromPhone = await native(api, {
    method: 'POST',
    headers: { ...deviceHeaders, 'Content-Type': 'application/json' },
    body: JSON.stringify({ id: nativeId, body: 'Written on Android' }),
  });
  assert.equal(fromPhone.status, 201, await fromPhone.clone().text());
  assert.equal((await req(api + '/' + nativeId, { headers: authorized }).then(r => r.json())).body, 'Written on Android');
  const itemPath = api + '/' + nativeId;
  const patch = (path, headers, revision) => native(path, {
    method: 'PATCH',
    headers: { ...headers, 'Content-Type': 'application/json', ...(revision && { 'If-Match': revision }) },
    body: JSON.stringify({body: 'Edited on Android'}),
  });
  assert.equal((await patch(itemPath, {}, '"1"')).status, 401);
  assert.equal((await patch(itemPath, { Authorization: 'Bearer ' + 'b'.repeat(43) }, '"1"')).status, 401);
  assert.equal((await patch(itemPath, { ...deviceHeaders, Origin: origin }, '"1"')).status, 401);
  assert.equal((await patch(itemPath + '/images/example', deviceHeaders, '"1"')).status, 405);
  assert.equal((await patch(api + '/' + foreign[1], deviceHeaders, '"1"')).status, 404);
  assert.equal((await patch(itemPath, deviceHeaders)).status, 428);
  assert.equal((await patch(itemPath, deviceHeaders, '"1"')).status, 200);
  assert.equal((await req(itemPath, { headers: authorized }).then(r => r.json())).body, 'Edited on Android');
  const remove = (path, revision) => native(path, {
    method: 'DELETE', headers: { ...deviceHeaders, 'If-Match': revision },
  });
  assert.equal((await remove(itemPath, '"1"')).status, 412);
  assert.equal((await remove(itemPath, '"2"')).status, 204);
  assert.equal((await req(itemPath, { headers: authorized })).status, 404);

  const id = randomUUID();
  const item = dropApi + '/' + id;
  const payload = { id, content: { title: 'Preview Drop', body: 'From APK', tags: [] } };
  const sendDrop = (path, method, credentials, body, revision) => native(path, {
    method, headers: { ...credentials, 'Content-Type': 'application/json',
      ...(revision && { 'If-Match': revision }) },
    body: body == null ? undefined : JSON.stringify(body),
  });
  for (const [path, method, body] of [
    [dropApi, 'GET', null], [dropApi, 'POST', payload],
    [item, 'GET', null], [item, 'PATCH', { content: payload.content }],
  ]) {
    assert.equal((await sendDrop(path, method, {}, body, '"1"')).status, 401);
    assert.equal((await sendDrop(path, method, authorized, body, '"1"')).status, 401);
  }
  assert.equal((await req(dropApi, {headers: deviceHeaders})).status, 401);
  const created = await sendDrop(dropApi, 'POST', deviceHeaders, payload);
  assert.equal(created.status, 201, await created.clone().text());
  const inWeb = await req(item, {headers: authorized});
  assert.equal(inWeb.status, 200, await inWeb.clone().text());
  assert.equal((await inWeb.json()).body, 'From APK');
  const edit = { content: { ...payload.content, body: 'Edited from APK' } };
  assert.equal((await sendDrop(item, 'PATCH', deviceHeaders, edit, '"1"')).status, 200);
  assert.equal((await sendDrop(item, 'PATCH', deviceHeaders, edit, '"1"')).status, 412);
  const page = await native(dropApi, {headers: deviceHeaders});
  assert.equal(page.status, 200, await page.clone().text());
  assert.ok((await page.json()).items.some(row => row.id === id && row.body === 'Edited from APK'));
  assert.equal((await req(item, {headers: authorized}).then(res => res.json())).body, 'Edited from APK');
  const { owner_id: owner } = await db.prepare('SELECT owner_id FROM drops WHERE id = ?').bind(id).first();
  await db.prepare('UPDATE drops SET owner_id = ? WHERE id = ?').bind('different-owner', id).run();
  assert.equal((await sendDrop(item, 'GET', deviceHeaders, null)).status, 404);
  assert.equal((await sendDrop(item, 'PATCH', deviceHeaders, edit, '"2"')).status, 404);
  assert.equal((await sendDrop(item, 'DELETE', deviceHeaders, null, '"2"')).status, 404);
  await db.prepare('UPDATE drops SET owner_id = ? WHERE id = ?').bind(owner, id).run();
  assert.equal((await sendDrop(item, 'DELETE', deviceHeaders, null, '"2"')).status, 204);
  assert.equal((await req(item, {headers: authorized})).status, 404);

  await db.prepare('UPDATE native_devices SET token_expires_at_ms = 0 WHERE id = ?').bind(deviceId).run();
  assert.equal((await native(api, { headers: deviceHeaders })).status, 401);
  assert.equal((await native(dropApi, { headers: deviceHeaders })).status, 401);
  const pending = await createPair().then(r => r.json());
  await db.prepare('UPDATE native_devices SET pair_expires_at_ms = 0 WHERE id = ?').bind(pending.id).run();
  assert.equal((await redeem(pending.code)).status, 401);
  const second = await createPair().then(r => r.json());
  const secondSession = await redeem(second.code).then(r => r.json());
  const secondHeaders = { Authorization: 'Bearer ' + secondSession.token, 'X-Fogdrop-Device-Api': 'shared-v1' };
  assert.equal((await native(api, { headers: secondHeaders })).status, 200);
  assert.equal((await req(devices + '/' + second.id, { method: 'DELETE', headers: management })).status, 204);
  assert.equal((await native(api, { headers: secondHeaders })).status, 401);
});

test('locked bootstrap has no route that can disclose application data', async t => {
  const mf = new Miniflare(convertV4MiniflareOptions({
    host: '127.0.0.1',
    compatibilityDate: '2026-12-04',
    modules: [
      { type: 'ESModule', path: 'build/index.js' },
      { type: 'CompiledWasm', path: 'build/index_bg.wasm' },
    ],
    bindings: { FOGDROP_AUTH_MODE: 'locked', FOGDROP_ORIGIN: origin },
  }));
  t.after(() => mf.dispose());

  for (const path of ['/', '/main.dart.js', '/api/v1/fogs']) {
    const response = await mf.dispatchFetch(origin + path);
    assert.equal(response.status, 401);
    assert.equal((await response.json()).error.code, 'unauthorized');
  }
});


test('devices reach the Worker only under /device of the combined ingress', async t => {
  const makeWorker = role => {
    const mf = new Miniflare(convertV4MiniflareOptions({
      host: '127.0.0.1',
      name: 'fogdrop-' + role,
      compatibilityDate: '2026-12-04',
      modules: [
        { type: 'ESModule', path: 'build/index.js' },
        { type: 'CompiledWasm', path: 'build/index_bg.wasm' },
      ],
      bindings: {
        FOGDROP_AUTH_MODE: 'access',
        FOGDROP_ORIGIN: origin,
        FOGDROP_DEVICE_INGRESS: role,
        ACCESS_ISSUER: issuer,
        ACCESS_AUDIENCE: audience,
        ACCESS_OWNER_EMAIL: email,
      },
      outboundService: () => {
        assert.fail('Denied requests must not fetch certificates or assets');
      },
    }));
    t.after(() => mf.dispose());
    return (host, path, options) => mf.dispatchFetch(host + path, options);
  };

  const pathWorker = makeWorker('combined_path');
  const web = makeWorker('web');
  const api = '/api/v1/fogs';
  const devices = '/api/v1/devices';
  assert.equal((await web(origin, devices)).status, 401);
  assert.equal((await web(origin, '/device/api/v1/fogs')).status, 401);
  assert.equal((await pathWorker(origin, api)).status, 401);
  const marked = { headers: { 'X-Fogdrop-Device-Api': 'shared-v1' } };
  assert.equal((await pathWorker(origin, '/device/api/v1/fogs')).status, 401);
  assert.equal((await pathWorker(origin, '/device/api/v1/fogs', marked)).status, 401);
  assert.equal((await pathWorker(origin, '/device/api/v1/devices', marked)).status, 404);
  assert.equal((await pathWorker(otherOrigin, '/device/api/v1/fogs', marked)).status, 404);
  // The separate device-only Worker was removed.
  assert.equal((await makeWorker('native')(otherOrigin, api)).status, 404);
  assert.equal((await makeWorker('typo')(origin, api)).status, 404);
});
