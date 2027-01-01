import { strict as assert } from 'node:assert';
import { createHash, randomBytes, randomUUID } from 'node:crypto';
import { spawn, spawnSync } from 'node:child_process';
import { mkdtemp, rm, writeFile } from 'node:fs/promises';
import { createServer } from 'node:net';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { once } from 'node:events';
import { test } from 'node:test';
import { setTimeout as delay } from 'node:timers/promises';
import { fileURLToPath } from 'node:url';

const workerDir = fileURLToPath(new URL('../', import.meta.url));
const wrangler = join(workerDir, 'node_modules', 'wrangler', 'bin', 'wrangler.js');
const cli = (args) => spawn(process.execPath, [wrangler, ...args], {
  cwd: workerDir, stdio: ['ignore', 'pipe', 'pipe'],
  env: { ...process.env, CI: 'true', WRANGLER_SEND_METRICS: 'false' },
});
const openPort = async () => {
  const listener = createServer();
  listener.listen(0, '127.0.0.1');
  await once(listener, 'listening');
  const { port } = listener.address();
  listener.close();
  await once(listener, 'close');
  return port;
};

test('Fog and Drop HTTP against real local Wrangler/D1', { timeout: 420_000 }, async (t) => {
  const state = await mkdtemp(join(tmpdir(), 'fogdrop-worker-'));
  const port = await openPort();
  const token = randomBytes(32).toString('hex');
  let server;
  let exited;
  let log = '';
  const record = chunk => { log = (log + chunk).slice(-24000); };
  async function stop() {
    if (!server) return;
    if (server.exitCode === null && server.signalCode === null) {
      if (process.platform === 'win32') {
        spawnSync('taskkill.exe', ['/PID', String(server.pid), '/T', '/F'], { stdio: 'ignore' });
      } else {
        server.kill('SIGTERM');
      }
    }
    await Promise.race([exited.catch(() => {}), delay(5000, null, { ref: false })]);
    for (const s of [server.stdout, server.stderr]) s.destroy();
    server = undefined;
  }
  t.after(async () => {
    await stop();
    await rm(state, { recursive: true, force: true, maxRetries: 4, retryDelay: 150 });
  });

  const migrator = cli(['d1', 'migrations', 'apply', 'DB', '--local', '--persist-to', state]);
  migrator.stdout.on('data', record);
  migrator.stderr.on('data', record);
  assert.equal((await once(migrator, 'close'))[0], 0, log);

  const call = (path = '', { method = 'GET', payload, raw, headers = {}, selectedToken = token, host = '127.0.0.1', collection = 'fogs' } = {}) => fetch(
    'http://' + host + ':' + port + '/api/v1/' + collection + path,
    { method, body: raw ?? (payload === undefined ? undefined : JSON.stringify(payload)),
      headers: { ...(selectedToken ? { Authorization: 'Bearer ' + selectedToken } : {}),
        ...(payload !== undefined ? { 'Content-Type': 'application/json' } : {}), ...headers },
      signal: AbortSignal.timeout(8000) },
  );
  async function start(local, vars = []) {
    log = '';
    server = cli(['dev', '--local', '--ip', '127.0.0.1', '--port', String(port), '--persist-to', state,
      '--var', 'FOGDROP_LOCAL:' + (local ? 1 : 0), '--var', 'FOGDROP_LOCAL_TOKEN:' + token,
      ...vars.flatMap(v => ['--var', v])]);
    exited = once(server, 'exit');
    server.stdout.on('data', record);
    server.stderr.on('data', record);
    const deadline = Date.now() + 270_000;
    while (Date.now() < deadline && server.exitCode === null) {
      const result = await call().catch(() => null);
      if (result && result.headers.get('cache-control') === 'private, no-store') {
        assert.equal(result.status, local ? 200 : 401, log);
        await result.arrayBuffer();
        return;
      }
      await result?.body?.cancel();
      await delay(500);
    }
    assert.fail('Local Worker did not become ready: ' + log.replaceAll(token, '[test token]'));
  }

  const error = async (response, status, code) => {
    const body = await response.json();
    assert.equal(response.status, status, JSON.stringify(body));
    assert.equal(body.error.code, code);
    assert.equal(response.headers.get('cache-control'), 'private, no-store');
  };
  const create = (id, body) => call('', { method: 'POST', payload: { id, body } });
  const edit = (id, revision, body) => call('/' + id, { method: 'PATCH', payload: { body },
    headers: revision ? { 'If-Match': revision } : {} });
  const del = (id, revision) => call('/' + id, { method: 'DELETE', headers: { 'If-Match': revision } });

  await start(true);
  const update = async (path = '') => call(path, { collection: 'app/update' });
  assert.deepEqual(await (await update()).json(), { source: 'app_default' });
  await error(await update('/android/1.apk'), 404, 'not_found');
  await error(await call('', { selectedToken: '', headers: {
    'X-User-ID': 'local-owner', 'Cf-Access-Authenticated-User-Email': 'forged@example.com',
  } }), 401, 'unauthorized');
  await error(await call('', { selectedToken: 'wrong' }), 401, 'unauthorized');
  const png = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+a9XsAAAAASUVORK5CYII=';
  const imageFogId = randomUUID();
  const attachment = { id: imageFogId, body: ' \n\t　', images: [png] };
  const imageCreate = payload => call('/with-images', { method: 'POST', payload });
  await error(await imageCreate({ ...attachment, images: [Buffer.from('<svg/>').toString('base64')] }), 422, 'invalid_image');
  await error(await imageCreate({ ...attachment, images: Array(5).fill(png) }), 413, 'image_limit');
  const pasted = await imageCreate(attachment);
  assert.equal(pasted.status, 201, await pasted.clone().text());
  const rowWithImages = await pasted.json();
  assert.equal(rowWithImages.images.length, 1);
  assert.equal(rowWithImages.body, '');
  assert.equal((await imageCreate({ ...attachment, body: '' })).status, 200);
  assert.equal((await imageCreate({ ...attachment, body: 'different' })).status, 409);
  const imgPath = '/' + imageFogId + '/images/' + rowWithImages.images[0].id;
  const img = await call(imgPath);
  assert.equal(img.status, 200, await img.clone().text());
  assert.equal(img.headers.get('content-type'), 'image/png');
  assert.equal(img.headers.get('cache-control'), 'private, no-store');
  assert.equal(img.headers.get('x-content-type-options'), 'nosniff');
  assert.equal(Buffer.from(await img.arrayBuffer()).toString('base64'), png);
  await error(await call(imgPath, { selectedToken: '' }), 401, 'unauthorized');
  await error(await call('/' + randomUUID() + '/images/' + rowWithImages.images[0].id), 404, 'not_found');
  const textWithBreaks = ' added caption  \n\nsecond line\n';
  const captionEdit = await edit(imageFogId, '"1"', textWithBreaks);
  assert.equal(captionEdit.status, 200);
  assert.equal((await captionEdit.json()).body, textWithBreaks);
  const blankEdit = await edit(imageFogId, '"2"', '\n　 ');
  assert.equal(blankEdit.status, 200);
  assert.equal((await blankEdit.json()).body, '');
  assert.equal((await del(imageFogId, '"3"')).status, 204);
  assert.equal((await del(imageFogId, '"3"')).status, 204);
  await error(await call(imgPath), 404, 'not_found');
  await error(await call('?limit=0'), 400, 'invalid_limit');
  await error(await call('?cursor=invalid'), 400, 'invalid_cursor');
  await error(await call('?limit=1&limit=2'), 400, 'invalid_query');
  await error(await call('', { method: 'POST', raw: '{}' }), 415, 'unsupported_media_type');
  await error(await call('', { method: 'POST', raw: '{', headers: { 'Content-Type': 'application/json' } }), 400, 'invalid_json');

  const id = randomUUID(), original = '  日本語の霧\r\n- 箇条書き #メモ  ';
  await error(await create('123', original), 400, 'invalid_id');
  await error(await create(id, '　 '), 422, 'invalid_body');
  await error(await create(id, '界'.repeat(6000)), 413, 'body_too_large');
  await error(await create(id, 'a'.repeat(101_000)), 413, 'body_too_large');

  // Two overlapping POSTs with a single stable client UUID create only one row.
  const births = await Promise.all([create(id, original), create(id, original)]);
  assert.deepEqual(births.map(r => r.status).sort(), [200, 201]);
  for (const response of births) {
    if (response.status === 201) assert.equal(response.headers.get('location'), '/api/v1/fogs/' + id);
    assert.equal(response.headers.get('etag'), '"1"');
    const row = await response.json();
    assert.equal(row.body, original);
    assert.equal(row.id, id);
    assert.equal(row.created_at_ms, row.updated_at_ms);
    assert.equal(row.revision, 1);
  }
  await error(await create(id, 'different create'), 409, 'id_in_use');
  const got = await call('/' + id);
  assert.equal((await got.json()).body, original);
  assert.equal(got.headers.get('etag'), '"1"');
  await error(await edit(id, null, 'new'), 428, 'revision_required');
  await error(await edit(id, '*', 'new'), 400, 'invalid_revision');

  const edits = await Promise.all([
    edit(id, '"1"', '変化 A'), edit(id, '"1"', '変化 B'),
  ]);
  assert.deepEqual(edits.map(r => r.status).sort(), [200, 412]);
  await error(edits.find(r => r.status === 412), 412, 'revision_conflict');
  const winner = await edits.find(r => r.status === 200).json();
  assert.equal(winner.revision, 2);
  const replay = await edit(id, '"1"', winner.body);
  assert.equal(replay.status, 200);
  assert.equal(replay.headers.get('etag'), '"2"');
  assert.deepEqual(await replay.json(), winner);
  const recreate = await create(id, original);
  assert.deepEqual(await recreate.json(), winner);

  const others = Array.from({ length: 3 }, randomUUID);
  for (const key of others) {
    const result = await create(key, '同時刻 ordering');
    assert.equal(result.status, 201);
    await result.arrayBuffer();
  }
  // Seed an equal timestamp pair via the same local D1 API to exercise tie-breaking.
  const tie = cli(['d1', 'execute', 'DB', '--local', '--persist-to', state, '--command',
    "UPDATE fogs SET created_at_ms = 5 WHERE id IN ('" + others.slice(0, 2).join("','") + "')"]);
  tie.stdout.on('data', record);
  tie.stderr.on('data', record);
  assert.equal((await once(tie, 'close'))[0], 0, log);

  const page1 = await call('?limit=1').then(r => r.json());
  const fresh = randomUUID();
  await delay(5);
  const freshPost = await create(fresh, 'posted between pages');
  assert.equal(freshPost.status, 201);
  await freshPost.arrayBuffer();
  const page2 = await call('?limit=2&cursor=' + page1.next_cursor).then(r => r.json());
  const page3 = await call('?limit=2&cursor=' + page2.next_cursor).then(r => r.json());
  const rows = [...page1.items, ...page2.items, ...page3.items];
  assert.deepEqual(new Set(rows.map(r => r.id)), new Set([id, ...others]));
  assert.equal(rows.length, 4);
  assert.equal(page3.next_cursor, null);
  assert.deepEqual(rows.map(r => r.id), rows.toSorted((a, b) => b.created_at_ms - a.created_at_ms || b.id.localeCompare(a.id)).map(r => r.id));

  // The lower bound is inclusive; at the upper bound rows don't appear.
  const bounds = 'created_from_ms=5&created_before_ms=6';
  const day1 = await (await call('?limit=1&' + bounds)).json();
  assert.equal(day1.items.length, 1);
  assert.equal(day1.items[0].created_at_ms, 5);
  assert.ok(day1.next_cursor);
  const day2 = await (await call('?limit=1&' + bounds + '&cursor=' + day1.next_cursor)).json();
  assert.equal(day2.items.length, 1);
  assert.equal(day2.items[0].created_at_ms, 5);
  assert.equal(day2.next_cursor, null);
  assert.deepEqual(new Set([day1.items[0].id, day2.items[0].id]), new Set(others.slice(0, 2)));
  const excludesUpper = await (await call('?created_from_ms=0&created_before_ms=5')).json();
  assert.deepEqual(excludesUpper.items, []);
  for (const invalid of ['created_from_ms=5', 'created_from_ms=5&created_before_ms=5',
    'created_from_ms=-1&created_before_ms=5', 'created_from_ms=0&created_before_ms=172800001']) {
    await error(await call('?' + invalid), 400, 'invalid_range');
  }

  await error(await del(id, '"1"'), 412, 'revision_conflict');
  assert.equal((await del(id, '"2"')).status, 204);
  assert.equal((await del(id, '"2"')).status, 204);
  await error(await call('/' + id), 404, 'not_found');
  await error(await create(id, original), 410, 'fog_deleted');
  assert.ok(!(await call().then(r => r.json())).items.some(r => r.id === id));

  const drop = (path = '', options = {}) => call(path, { ...options, collection: 'drops' });
  const dropId = fresh; // The same ID is independently scoped to each resource.
  const content = { title: '端末間のDrop', body: '**本文**\r\n', tags: ['同期'] };
  const postDrop = (draft = content) => drop('', { method: 'POST', payload: { id: dropId, content: draft } });
  const patchDrop = (revision, draft, created_at_ms) => drop('/' + dropId, {
    method: 'PATCH', headers: revision ? { 'If-Match': revision } : {},
    payload: { content: draft, created_at_ms },
  });
  const deleteDrop = revision => drop('/' + dropId, { method: 'DELETE', headers: { 'If-Match': revision } });
  await error(await drop('', { selectedToken: '' }), 401, 'unauthorized');
  assert.deepEqual(await (await drop()).json(), { items: [], next_cursor: null });
  await error(await postDrop({ ...content, title: null }), 422, 'invalid_title');
  const createdDrop = await postDrop();
  assert.equal(createdDrop.status, 201);
  assert.equal(createdDrop.headers.get('etag'), '"1"');
  const initialDrop = await createdDrop.json();
  assert.equal(initialDrop.id, dropId);
  assert.equal(initialDrop.body, content.body);
  assert.deepEqual(initialDrop.tags, content.tags);
  assert.equal(initialDrop.is_bookmarked, false);
  assert.equal((await postDrop()).status, 200);
  await error(await postDrop({ ...content, title: 'different' }), 409, 'id_in_use');
  const duplicateId = randomUUID();
  await error(await drop('', { method: 'POST', payload: {
    id: duplicateId, content: { ...content, title: '\t　' + content.title + '  ' },
  } }), 409, 'duplicate_drop_title');
  await error(await patchDrop(null, content), 428, 'revision_required');
  const contenders = await Promise.all([
    patchDrop('"1"', { ...content, body: 'Windows' }),
    patchDrop('"1"', { ...content, body: 'Android' }),
  ]);
  assert.deepEqual(contenders.map(r => r.status).sort(), [200, 412]);
  const dropWinner = await contenders.find(r => r.status === 200).json();
  await error(contenders.find(r => r.status === 412), 412, 'revision_conflict');
  const readBack = await drop('/' + dropId);
  assert.equal(readBack.headers.get('etag'), '"2"');
  assert.equal((await readBack.json()).body, dropWinner.body);
  // A title-only Drop is valid; clearing title on an existing Drop is allowed.
  const changedDrop = await patchDrop(
    '"2"', { title: null, body: '', tags: [], is_bookmarked: true }, 1700000000000,
  );
  assert.equal(changedDrop.status, 200);
  const currentDrop = await changedDrop.json();
  assert.equal(currentDrop.revision, 3);
  assert.equal(currentDrop.title, null);
  assert.equal(currentDrop.name_key, undefined);
  assert.equal(currentDrop.body, '');
  assert.equal(currentDrop.is_bookmarked, true);
  assert.equal(currentDrop.created_at_ms, 1700000000000);
  assert.equal((await call('/' + fresh)).status, 200);
  const secondId = randomUUID();
  assert.equal((await drop('', { method: 'POST', payload: {
    id: secondId, content: { title: 'Empty body', body: '', tags: [] },
  } })).status, 201);
  const firstDropPage = await (await drop('?limit=1')).json();
  assert.ok(firstDropPage.next_cursor);
  const nextDropPage = await (await drop('?limit=1&cursor=' + encodeURIComponent(firstDropPage.next_cursor))).json();
  assert.notEqual(firstDropPage.items[0].id, nextDropPage.items[0].id);
  assert.equal(nextDropPage.next_cursor, null);
  await error(await deleteDrop('"2"'), 412, 'revision_conflict');
  assert.equal((await deleteDrop('"3"')).status, 204);
  assert.equal((await deleteDrop('"3"')).status, 204);
  await error(await drop('/' + dropId), 404, 'not_found');
  await error(await postDrop(), 410, 'drop_deleted');
  assert.equal((await call('/' + fresh)).status, 200);

  // A Drop's title is its tag (#181): case and a leading `#` do not make a
  // new name, but full-width and half-width forms are different names.
  const named = (title, id = randomUUID()) =>
    drop('', { method: 'POST', payload: { id, content: { title, body: '', tags: [] } } });
  const caseNameId = randomUUID();
  const caseNamed = await named('  Case Name ', caseNameId);
  assert.equal(caseNamed.status, 201);
  assert.equal((await caseNamed.json()).name_key, 'case name');
  assert.equal((await named('  Case Name ', caseNameId)).status, 200);
  const listed = (await (await drop()).json()).items.find(r => r.id === caseNameId);
  assert.equal(listed.name_key, 'case name');
  await error(await named('case name'), 409, 'duplicate_drop_title');
  await error(await named('#CASE NAME'), 409, 'duplicate_drop_title');
  const wideId = randomUUID();
  assert.equal((await named('Ｃａｓｅ Name', wideId)).status, 201);
  await error(await drop('/' + wideId, {
    method: 'PATCH', headers: { 'If-Match': '"1"' },
    payload: { content: { title: 'CASE name', body: '', tags: [] } },
  }), 409, 'duplicate_drop_title');
  assert.equal((await drop('/' + caseNameId, {
    method: 'PATCH', headers: { 'If-Match': '"1"' },
    payload: { content: { title: 'case NAME', body: 'Same name, new case', tags: [] } },
  })).status, 200);

  // Names starting with fogdrop- are kept for the Drops Fogdrop makes itself.
  await error(await named('fogdrop-conflict'), 422, 'reserved_drop_name');
  await error(await named('#Fogdrop-Restored'), 422, 'reserved_drop_name');
  assert.equal((await named('fogdrop notes')).status, 201);
  await error(await drop('/' + wideId, {
    method: 'PATCH', headers: { 'If-Match': '"1"' },
    payload: { content: { title: 'Ｃａｓｅ Name', body: '', tags: [], aliases: ['fogdrop-x'] } },
  }), 422, 'reserved_drop_name');

  // Aliases are other names of a Drop (#181): one namespace with titles.
  const aliased = (content, id = randomUUID()) =>
    drop('', { method: 'POST', payload: { id, content: { body: '', tags: [], ...content } } });
  const coffeeId = randomUUID();
  const coffee = await aliased({ title: 'Coffee', aliases: [' コーヒー ', '#Kaffee'] }, coffeeId);
  assert.equal(coffee.status, 201);
  const coffeeRow = await coffee.json();
  assert.deepEqual(coffeeRow.aliases, ['コーヒー', '#Kaffee']);
  assert.deepEqual(coffeeRow.alias_keys, ['コーヒー', 'kaffee']);
  await error(await aliased({ title: 'kaffee' }), 409, 'duplicate_drop_title');
  await error(await aliased({ title: 'Other', aliases: ['COFFEE'] }), 409, 'duplicate_drop_title');
  await error(await aliased({ title: 'Tea', aliases: ['#tea'] }), 422, 'invalid_aliases');
  await error(await aliased({ title: 'Tea', aliases: ['Cha', 'cha'] }), 422, 'invalid_aliases');
  const patchCoffee = (revision, content) => drop('/' + coffeeId, {
    method: 'PATCH', headers: { 'If-Match': revision },
    payload: { content: { title: 'Coffee', body: '', tags: [], ...content } },
  });
  // An edit that leaves aliases out keeps them, so older apps never clear them.
  const kept = await patchCoffee('"1"', { body: 'Beans' });
  assert.equal(kept.status, 200);
  assert.deepEqual((await kept.json()).aliases, ['コーヒー', '#Kaffee']);
  const cleared = await patchCoffee('"2"', { aliases: [] });
  assert.equal(cleared.status, 200);
  const clearedRow = await cleared.json();
  assert.equal(clearedRow.aliases, undefined);
  assert.equal(clearedRow.alias_keys, undefined);
  assert.equal((await aliased({ title: 'Kaffee' })).status, 201);

  // Fogs keep the names they refer to (#181), so a Drop's Stream can find
  // every Fog that refers to it. The app sends the names; the Worker keeps
  // their keys for the revision they came with.
  const referred = async name => (await (await call('/refs?name=' + encodeURIComponent(name))).json())
    .items.map(r => r.id).sort();
  const pendingIds = async () => (await (await call('/refs/pending?limit=100')).json())
    .items.map(r => r.id);
  const putRefs = (id, revision, refs) => call('/' + id + '/refs', {
    method: 'PUT', payload: { refs }, headers: { 'If-Match': revision },
  });
  const taggedId = randomUUID();
  assert.equal((await call('', { method: 'POST', payload: {
    id: taggedId, body: 'Brew #Beans', refs: ['Beans', 'beans', ' '],
  } })).status, 201);
  assert.deepEqual(await referred('#BEANS'), [taggedId]);
  assert.ok(!(await pendingIds()).includes(taggedId));
  const plainId = randomUUID();
  assert.equal((await create(plainId, 'Written by an older app [[Beans]]')).status, 201);
  assert.ok((await pendingIds()).includes(plainId));
  assert.deepEqual(await referred('beans'), [taggedId]);
  await error(await putRefs(plainId, '"2"', ['Beans']), 412, 'revision_conflict');
  assert.equal((await putRefs(plainId, '"1"', ['Beans'])).status, 204);
  assert.ok(!(await pendingIds()).includes(plainId));
  assert.deepEqual(await referred('Beans'), [plainId, taggedId].sort());
  // An edit without names drops the old ones until the app reads it again.
  assert.equal((await edit(taggedId, '"1"', 'Brew tea')).status, 200);
  assert.deepEqual(await referred('Beans'), [plainId]);
  assert.ok((await pendingIds()).includes(taggedId));
  assert.equal((await call('/' + taggedId, { method: 'PATCH', headers: { 'If-Match': '"2"' },
    payload: { body: 'Brew #Tea', refs: ['Tea'] } })).status, 200);
  assert.deepEqual(await referred('tea'), [taggedId]);
  assert.equal((await del(taggedId, '"3"')).status, 204);
  assert.deepEqual(await referred('tea'), []);
  assert.ok(!(await pendingIds()).includes(taggedId));
  await error(await call('/refs'), 400, 'invalid_name');
  await error(await call('/refs?name=a&extra=1'), 400, 'invalid_query');
  await error(await putRefs(randomUUID(), '"1"', []), 412, 'revision_conflict');

  const activity = (path, options = {}) => call(path, { collection: 'drop-activity', ...options });
  const configureActivity = enabled => activity('/settings', { method: 'PUT', payload: { enabled } });
  const activityEntries = async (query = '') => {
    const response = await activity('/entries' + query);
    assert.equal(response.status, 200);
    return response.json();
  };
  await error(await activity('/entries', { selectedToken: '' }), 401, 'unauthorized');
  assert.deepEqual(await (await activity('/settings')).json(), { enabled: false });
  assert.deepEqual((await activityEntries()).items, []);
  assert.equal((await configureActivity(true)).status, 204);
  assert.equal((await configureActivity(true)).status, 204);

  // Daily Notes keep immutable date metadata. A regular Drop with a date
  // as its title is never silently adopted as a daily note.
  const dailyDate = '2028-02-29';
  const daily = (localDate = dailyDate) =>
    drop('/daily', { method: 'POST', payload: { local_date: localDate } });
  for (const invalid of ['2027-02-29', '2028-2-29', '2028-04-31', '0000-01-01', '２０２８-02-29']) {
    await error(await daily(invalid), 422, 'invalid_date');
  }
  const ordinaryId = randomUUID();
  const ordinaryTitle = '2028-02-28';
  assert.equal((await drop('', { method: 'POST', payload: {
    id: ordinaryId, content: { title: ordinaryTitle, body: 'Ordinary draft', tags: [] },
  } })).status, 201);
  await error(await daily(ordinaryTitle), 409, 'duplicate_drop_title');
  const opens = await Promise.all([daily(), daily()]);
  assert.deepEqual(opens.map(r => r.status).sort(), [200, 201]);
  const [dailyA, dailyB] = await Promise.all(opens.map(r => r.json()));
  assert.equal(dailyA.id, dailyB.id);
  assert.notEqual(dailyA.id, ordinaryId);
  assert.equal(dailyA.title, dailyDate);
  assert.equal(dailyA.daily_date, dailyDate);
  await error(await drop('/' + ordinaryId, {
    method: 'PATCH', headers: { 'If-Match': '"1"' },
    payload: { content: { title: dailyDate, body: 'Still ordinary', tags: [] } },
  }), 409, 'duplicate_drop_title');
  const dailyPath = '/' + dailyA.id;
  assert.equal((await drop(dailyPath, {
    method: 'PATCH', headers: { 'If-Match': '"1"' },
    payload: { content: { title: 'Renamed', body: 'Keep this note', tags: [] } },
  })).status, 200);
  const reopened = await (await daily()).json();
  assert.equal(reopened.id, dailyA.id);
  assert.equal(reopened.title, 'Renamed');
  assert.equal(reopened.daily_date, dailyDate);
  assert.equal((await (await drop(dailyPath)).json()).daily_date, dailyDate);
  const listing = await (await drop('?limit=100')).json();
  assert.equal(listing.items.find(row => row.id === dailyA.id).daily_date, dailyDate);
  assert.equal(listing.items.find(row => row.id === ordinaryId).daily_date, undefined);
  assert.equal(reopened.body, 'Keep this note');
  let logged = (await activityEntries()).items;
  assert.equal(logged.filter(e => e.drop_id === dailyA.id).length, 1);
  const dailyEvent = logged.find(e => e.drop_id === dailyA.id);
  assert.equal(dailyEvent.kind, 'created');
  assert.equal(dailyEvent.daily_date, dailyDate);
  assert.ok(Math.abs(Date.now() - dailyEvent.occurred_at_ms) < 120_000);
  assert.equal(dailyEvent.body, undefined);
  const ordinary = (title, body, is_bookmarked = false) => ({
    content: { title, body, tags: [], is_bookmarked },
  });
  const patchOrdinary = (rev, ...args) => drop('/' + ordinaryId, {
    method: 'PATCH', headers: { 'If-Match': '"' + rev + '"' },
    payload: ordinary(...args),
  });
  assert.equal((await patchOrdinary(1, ordinaryTitle, 'Ordinary draft', true)).status, 200);
  assert.equal((await patchOrdinary(2, ordinaryTitle, 'Saved content change', true)).status, 200);
  await error(await patchOrdinary(2, ordinaryTitle, 'Stale', true), 412, 'revision_conflict');
  assert.equal((await patchOrdinary(3, ordinaryTitle, 'Saved content change', true)).status, 200);
  logged = (await activityEntries()).items;
  assert.deepEqual(logged.filter(e => e.drop_id === ordinaryId).map(e => e.kind).sort(), ['created', 'updated']);
  assert.equal(logged.find(e => e.drop_id === ordinaryId).daily_date, null);
  const activityPage = await activityEntries('?limit=1');
  const activityNext = await activityEntries('?limit=1&cursor=' + encodeURIComponent(activityPage.next_cursor));
  assert.notEqual(activityNext.items[0].event_id, activityPage.items[0].event_id);
  await error(await activity('/entries?cursor=invalid'), 400, 'invalid_cursor');
  assert.equal((await configureActivity(false)).status, 204);
  assert.deepEqual((await activityEntries()).items, []);
  assert.equal((await patchOrdinary(4, ordinaryTitle, 'Saved while opted out', true)).status, 200);
  assert.equal((await configureActivity(true)).status, 204);
  assert.equal((await activityEntries()).items.filter(e => e.drop_id === ordinaryId).length, 2);
  assert.notEqual((await (await daily('2028-03-01')).json()).id, dailyA.id);
  assert.equal((await drop(dailyPath, {
    method: 'DELETE', headers: { 'If-Match': '"2"' },
  })).status, 204);
  assert.equal((await activityEntries()).items.some(e => e.drop_id === dailyA.id), false);
  const replacements = await Promise.all([daily(), daily()]);
  assert.deepEqual(replacements.map(r => r.status).sort(), [200, 201]);
  const [blankA, blankB] = await Promise.all(replacements.map(r => r.json()));
  assert.notEqual(blankA.id, dailyA.id);
  assert.equal(blankA.id, blankB.id);
  assert.equal(blankA.body, '');
  await error(await drop(dailyPath), 404, 'not_found');
  assert.equal((await drop('/' + ordinaryId)).status, 200);

  // Restart the process to verify persistence, then prove fail-closed mode
  // rejects even with a valid local token when explicit local mode is absent.
  await stop();
  const repeat = cli(['d1', 'migrations', 'apply', 'DB', '--local', '--persist-to', state]);
  repeat.stdout.on('data', record);
  repeat.stderr.on('data', record);
  assert.equal((await once(repeat, 'close'))[0], 0, log);
  // In-app update (#111): the r2 source serves the manifest's APK only.
  const apk = randomBytes(70_000);
  const manifest = { package: 'com.example.fogdrop.test', version_code: 2011, version_name: '2011',
    sha256: createHash('sha256').update(apk).digest('hex'), size: apk.length };
  for (const [key, data] of [['2011.apk', apk], ['2010.apk', randomBytes(10)],
    ['latest.json', JSON.stringify(manifest)]]) {
    const file = join(state, 'upload-' + key);
    await writeFile(file, data);
    const put = cli(['r2', 'object', 'put', 'fogdrop-local-images/app-updates/android/' + key,
      '--file', file, '--local', '--persist-to', state]);
    put.stdout.on('data', record);
    put.stderr.on('data', record);
    assert.equal((await once(put, 'close'))[0], 0, log);
  }
  await start(true, ['FOGDROP_APP_UPDATE_SOURCE:r2']);
  assert.deepEqual(await (await update()).json(), { source: 'worker', latest: {
    ...manifest, download_path: '/api/v1/app/update/android/2011.apk' } });
  const downloaded = await update('/android/2011.apk');
  assert.equal(downloaded.status, 200);
  assert.equal(downloaded.headers.get('content-type'), 'application/vnd.android.package-archive');
  assert.equal(downloaded.headers.get('cache-control'), 'private, no-store');
  assert.deepEqual(Buffer.from(await downloaded.arrayBuffer()), apk);
  await error(await update('/android/2010.apk'), 404, 'not_found');
  await error(await update('/android/02011.apk'), 404, 'not_found');
  assert.equal((await call('', { collection: 'app/update', method: 'POST' })).status, 405);
  await stop();
  await start(true, ['FOGDROP_APP_UPDATE_SOURCE:github:kawadumax/fogdrop']);
  assert.deepEqual(await (await update()).json(), { source: 'github', repository: 'kawadumax/fogdrop' });
  await error(await update('/android/2011.apk'), 404, 'not_found');
  await stop();
  await start(true);
  assert.equal((await (await daily()).json()).id, blankA.id);
  assert.equal((await call('/' + fresh)).status, 200);
  assert.equal((await drop('/' + secondId)).status, 200);
  await stop();
  await start(false);
  await error(await call('/' + fresh), 401, 'unauthorized');
  await error(await drop('/' + secondId), 401, 'unauthorized');
});
