// Backup import into a running server (#19): check, apply and image upload.
// Runs the built Worker (build/) in Miniflare in session mode.
import { strict as assert } from 'node:assert';
import { createHash, randomUUID } from 'node:crypto';
import { readFile } from 'node:fs/promises';
import { test } from 'node:test';
import { Miniflare, convertV4MiniflareOptions } from 'miniflare';
import { hashPassword } from '../scripts/set-owner-password.mjs';
import { migrationLine, migrationNames } from '../scripts/restore-backup.mjs';

const origin = 'https://notes.example.org';
const password = 'correct horse battery staple';
const png = Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jKSQAAAAASUVORK5CYII=', 'base64');
const sha = value => createHash('sha256').update(value).digest('hex');

test('import checks state, writes only what it expects and keeps images', async t => {
  const mf = new Miniflare(convertV4MiniflareOptions({
    host: '127.0.0.1',
    name: 'fogdrop-import-test',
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
      FOGDROP_OWNER_PASSWORD_HASH: hashPassword(password),
    },
    d1Databases: { DB: 'import-test-db' },
    r2Buckets: { IMAGES: 'import-test-images' },
    ratelimits: {
      DEVICE_PAIR_LIMIT: { namespace_id: '2020', simple: { limit: 12, period: 60 } },
      DEVICE_API_LIMIT: { namespace_id: '2021', simple: { limit: 120, period: 60 } },
      LOGIN_LIMIT: { namespace_id: '2022', simple: { limit: 6, period: 60 } },
    },
    outboundService: request => {
      throw new Error('Unexpected outbound request: ' + request.url);
    },
  }));
  t.after(() => mf.dispose());
  const db = await mf.getD1Database('DB');
  for (const name of await migrationNames()) {
    await db.exec(migrationLine(await readFile(new URL('../migrations/' + name, import.meta.url), 'utf8')));
  }

  const req = (path, options = {}) => mf.dispatchFetch(origin + path, { redirect: 'manual', ...options });
  const login = await req('/api/v1/session', {
    method: 'POST',
    headers: { Origin: origin, 'Content-Type': 'application/x-www-form-urlencoded', 'CF-Connecting-IP': '203.0.113.9' },
    body: new URLSearchParams({ password }).toString(),
  });
  assert.equal(login.status, 303);
  const cookie = login.headers.get('set-cookie').split(';')[0];
  const owner = { Cookie: cookie, Origin: origin, 'Content-Type': 'application/json' };
  const headers = { ...owner, 'X-Fogdrop-Import': '1' };
  const api = (path, method, payload, extra = {}) => req(path, {
    method, headers: { ...owner, ...extra }, body: payload === undefined ? undefined : JSON.stringify(payload),
  });
  const check = async payload => {
    const res = await req('/api/v1/import/check', { method: 'POST', headers, body: JSON.stringify(payload) });
    assert.equal(res.status, 200, await res.clone().text());
    return res.json();
  };
  const apply = async (...ops) => {
    const res = await req('/api/v1/import/apply', { method: 'POST', headers, body: JSON.stringify({ ops }) });
    assert.equal(res.status, 200, await res.clone().text());
    return (await res.json()).results.map(row => row.result);
  };

  // Only the app may call it: the header, same origin, the right method.
  assert.equal((await req('/api/v1/import/check', { method: 'POST', headers: owner, body: '{}' })).status, 403);
  assert.equal((await req('/api/v1/import/check', {
    method: 'POST', headers: { ...headers, 'Sec-Fetch-Site': 'cross-site' }, body: '{}',
  })).status, 403);
  assert.equal((await req('/api/v1/import/check', { headers })).status, 405);
  assert.equal((await req('/api/v1/import/check', {
    method: 'POST', headers: { Origin: origin, 'X-Fogdrop-Import': '1' }, body: '{}',
  })).status, 401);

  // What the server has now.
  const liveFog = randomUUID();
  const goneFog = randomUUID();
  const newFog = randomUUID();
  const coffee = randomUUID();
  assert.equal((await api('/api/v1/fogs', 'POST', { id: liveFog, body: 'on the server' })).status, 201);
  assert.equal((await api('/api/v1/fogs', 'POST', { id: goneFog, body: 'deleted by mistake' })).status, 201);
  assert.equal((await api('/api/v1/fogs/' + goneFog, 'DELETE', undefined, { 'If-Match': '"1"' })).status, 204);
  assert.equal((await api('/api/v1/drops', 'POST', {
    id: coffee, content: { title: 'Coffee', body: '', tags: [], aliases: ['Kaffee'] },
  })).status, 201);

  const state = await check({ fogs: [liveFog, goneFog, newFog], drops: [coffee], names: ['#KAFFEE', 'tea'] });
  const byId = Object.fromEntries(state.fogs.map(row => [row.id, row]));
  assert.equal(byId[liveFog].body, 'on the server');
  assert.equal(byId[liveFog].deleted_at_ms, null);
  assert.ok(byId[goneFog].deleted_at_ms > 0);
  assert.equal(byId[goneFog].body, '');
  assert.equal(byId[goneFog].revision, 2);
  assert.equal(byId[newFog], undefined);
  assert.deepEqual(state.drops[0].aliases, ['Kaffee']);
  assert.deepEqual(state.names, [{ key: 'kaffee', drop_id: coffee }, { key: 'tea', drop_id: null }]);

  // A Fog's images must be uploaded before the Fog links them.
  const image = { id: sha(png), mime: 'image/png' };
  const putFog = (id, body, expect, images = []) =>
    ({ op: 'put_fog', id, body, created_at_ms: 1796468400000, images, expect });
  assert.deepEqual(await apply(putFog(newFog, 'from the ZIP', { state: 'absent' }, [image])), ['image_missing']);
  const upload = (fog, id, bytes) => req('/api/v1/import/images/fog/' + fog + '/' + id, {
    method: 'PUT', headers: { ...headers, 'Content-Type': 'image/png' }, body: bytes,
  });
  assert.equal((await upload(newFog, 'a'.repeat(64), png)).status, 422);
  assert.equal((await upload(newFog, image.id, png)).status, 204);
  assert.equal((await upload(newFog, image.id, png)).status, 204);
  assert.deepEqual(await apply(putFog(newFog, 'from the ZIP', { state: 'absent' }, [image])), ['written']);
  assert.deepEqual(await apply(putFog(newFog, 'from the ZIP', { state: 'absent' }, [image])), ['stale']);
  const imported = await (await api('/api/v1/fogs/' + newFog + '/images/' + image.id, 'GET')).arrayBuffer();
  assert.deepEqual(Buffer.from(imported), png);

  // A live Fog changes only at the revision the app saw.
  assert.deepEqual(await apply(putFog(liveFog, 'ZIP wins', { state: 'live', revision: 2 })), ['stale']);
  assert.deepEqual(await apply(putFog(liveFog, 'ZIP wins', { state: 'live', revision: 1 })), ['written']);
  const updated = await (await api('/api/v1/fogs/' + liveFog, 'GET')).json();
  assert.equal(updated.body, 'ZIP wins');
  assert.equal(updated.revision, 2);

  // A deleted Fog comes back only when the app asked for a deleted one.
  assert.deepEqual(await apply(putFog(goneFog, 'back again', { state: 'live', revision: 2 })), ['stale']);
  assert.deepEqual(await apply(putFog(goneFog, 'back again', { state: 'deleted', revision: 2 })), ['written']);
  const back = await (await api('/api/v1/fogs/' + goneFog, 'GET')).json();
  assert.equal(back.body, 'back again');
  assert.equal(back.created_at_ms, 1796468400000);
  assert.equal(back.revision, 3);

  // A Fog posted by an outside tool keeps its source; a key another Fog
  // already has stays with that Fog.
  const posted = randomUUID();
  const twin = randomUUID();
  const sourced = (id) => ({ ...putFog(id, 'daily summary', { state: 'absent' }),
    source_id: 'daily-summary', source_ref: '2026-12-05' });
  assert.deepEqual(await apply(sourced(posted), sourced(twin)), ['written', 'written']);
  const sources = await db.prepare('SELECT id, source_id, source_ref FROM fogs WHERE source_id IS NOT NULL').all();
  assert.deepEqual(Object.fromEntries(sources.results.map(row => [row.id, row.source_ref])),
    { [posted]: '2026-12-05', [twin]: null });
  const exported = await req('/api/v1/export/fogs', { headers: { Cookie: cookie, 'X-Fogdrop-Export': '1' } });
  const exportedRow = (await exported.json()).items.find(row => row.id === posted);
  assert.equal(exportedRow.source_id, 'daily-summary');
  assert.equal(exportedRow.source_ref, '2026-12-05');
  const badSource = await req('/api/v1/import/apply', {
    method: 'POST', headers, body: JSON.stringify({ ops: [{ ...sourced(randomUUID()), source_id: 'Not A Slug' }] }),
  });
  assert.equal(badSource.status, 422);

  // Drops keep one namespace; only Fogdrop's own reserved names are allowed.
  const putDrop = (id, title, expect, aliases = []) => ({
    op: 'put_drop', id, title, body: '', tags: [], aliases, is_bookmarked: false,
    created_at_ms: 1796468400000, expect,
  });
  const tea = randomUUID();
  const conflicts = randomUUID();
  assert.deepEqual(await apply(
    putDrop(randomUUID(), 'kaffee', { state: 'absent' }),
    putDrop(tea, 'Tea', { state: 'absent' }, ['Cha']),
    putDrop(randomUUID(), 'cha', { state: 'absent' }),
    putDrop(conflicts, 'fogdrop-conflict', { state: 'absent' }),
  ), ['name_taken', 'written', 'name_taken', 'written']);
  const reserved = await req('/api/v1/import/apply', {
    method: 'POST', headers, body: JSON.stringify({ ops: [putDrop(randomUUID(), 'fogdrop-other', { state: 'absent' })] }),
  });
  assert.equal(reserved.status, 422);
  assert.equal((await reserved.json()).error.code, 'reserved_drop_name');

  // Archived Mastodon posts come back with their saved thumbnails, paused.
  const social = 'https://social.example.org';
  const nonce = 'A'.repeat(21) + 'w';
  const thumb = (path, bytes) => req('/api/v1/import/images/mastodon/' + path + '?origin=' + encodeURIComponent(social), {
    method: 'PUT', headers: { ...headers, 'Content-Type': 'image/png' }, body: bytes,
  });
  const post = {
    id: '101', created_at: '2026-12-05T10:00:00Z', content: '<p>Followers only</p>', visibility: 'private',
    sensitive: false, spoiler_text: '', url: social + '/@owner/101', has_attachment: true,
    image_refs: [{ id: '7', alt: 'a thumbnail', mime: 'image/png', nonce }],
  };
  const archived = { op: 'mastodon_post', origin: social, account_id: '20', post_id: '101', post };
  const gone = { op: 'mastodon_post', origin: social, account_id: '20', post_id: '102', post: null };
  const settings = { op: 'mastodon_settings', origin: social, account_id: '20', username: 'owner', activated_ms: 5 };
  assert.deepEqual(await apply(archived), ['image_missing']);
  assert.equal((await thumb('20/101/7/short', png)).status, 404);
  assert.equal((await thumb('20/101/7/' + nonce, png)).status, 204);
  assert.deepEqual(await apply(archived, gone, settings), ['written', 'written', 'written']);
  assert.deepEqual(await apply(archived, gone, settings), ['kept', 'kept', 'kept']);
  const known = await check({ mastodon: [
    { origin: social, account_id: '20', post_id: '101' }, { origin: social, account_id: '20', post_id: '999' },
  ] });
  assert.deepEqual(known.mastodon, [{ origin: social, account_id: '20', post_id: '101' }]);
  assert.equal((await db.prepare('SELECT enabled FROM mastodon_archive_settings').first()).enabled, 0);
  const exportHeaders = { Cookie: cookie, 'X-Fogdrop-Export': '1' };
  const exportedPosts = await (await req('/api/v1/export/mastodon_archive', { headers: exportHeaders })).json();
  const exportedPost = exportedPosts.items.find(row => row.post_id === '101').post;
  assert.deepEqual(exportedPost.image_refs, [{ id: '7', alt: 'a thumbnail' }]);
  const thumbnail = await req('/api/v1/export/mastodon-image?' + new URLSearchParams({
    origin: social, account: '20', post: '101', image: '7',
  }), { headers: exportHeaders });
  assert.equal(thumbnail.status, 200);
  assert.deepEqual(Buffer.from(await thumbnail.arrayBuffer()), png);
  const badPost = await req('/api/v1/import/apply', {
    method: 'POST', headers, body: JSON.stringify({ ops: [{ ...archived, post: { ...post, visibility: 'direct' } }] }),
  });
  assert.equal(badPost.status, 422);

  // Daily Notes, activity and source entries never replace what is there.
  const event = randomUUID();
  const daily = { op: 'daily_note', local_date: '2026-12-05', drop_id: tea };
  const activity = { op: 'drop_activity', event_id: event, drop_id: tea, kind: 'created', occurred_at_ms: 1 };
  const weather = (updated_at_ms, temperature) => ({
    op: 'source_entry', source_id: 'weather', external_id: '2026-12-05', day: '2026-12-05',
    payload_version: 1, payload: { temperature }, updated_at_ms,
  });
  assert.deepEqual(await apply(daily, activity, weather(10, 11)), ['written', 'written', 'written']);
  assert.deepEqual(await apply(
    { ...daily, drop_id: conflicts }, activity, weather(5, 3), weather(20, 12),
  ), ['kept', 'kept', 'kept', 'written']);
  assert.equal((await db.prepare('SELECT drop_id FROM daily_notes').first()).drop_id, tea);
  assert.equal(JSON.parse((await db.prepare('SELECT payload FROM source_entries').first()).payload).temperature, 12);
});
