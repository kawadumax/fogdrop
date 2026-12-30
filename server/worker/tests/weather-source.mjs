import { strict as assert } from 'node:assert';
import { readFile } from 'node:fs/promises';
import { test } from 'node:test';
import { Miniflare, Response, convertV4MiniflareOptions } from 'miniflare';

test('weather loads only on demand, preserves the original region and reuses stored days', async t => {
  const token = 'local-weather-test-token-'.padEnd(48, 'x');
  const now = Date.now();
  const jstDay = ms => new Date(ms + 9 * 3_600_000).toISOString().slice(0, 10);
  const today = jstDay(now);
  const yesterday = jstDay(now - 86_400_000);
  const outbound = [];
  let outage = false;
  const mf = new Miniflare(convertV4MiniflareOptions({
    host: '127.0.0.1',
    name: 'fogdrop-weather-test',
    compatibilityDate: '2026-12-04',
    modules: [
      { type: 'ESModule', path: 'build/index.js' },
      { type: 'CompiledWasm', path: 'build/index_bg.wasm' },
    ],
    bindings: { FOGDROP_LOCAL: '1', FOGDROP_LOCAL_TOKEN: token },
    d1Databases: { DB: 'weather-test-db' },
    outboundService: request => {
      const url = new URL(request.url);
      const day = url.searchParams.get('start_date');
      outbound.push(url);
      assert.ok(['api.open-meteo.com','archive-api.open-meteo.com'].includes(url.hostname));
      assert.equal(url.searchParams.get('timezone'), 'Asia/Tokyo');
      if (outage) return new Response(null, { status: 503 });
      return Response.json({ daily: {
        time: [day], weather_code: [0], temperature_2m_max: [14.2], temperature_2m_min: [7.1],
      } });
    },
  }));
  t.after(() => mf.dispose());
  const db = await mf.getD1Database('DB');
  const sql = await readFile(new URL('../migrations/0003_source_entries.sql', import.meta.url), 'utf8');
  await db.exec(sql.replace(/\s+/g, ' '));
  const origin = 'http://127.0.0.1';
  const req = (path, {method = 'GET', payload, auth = true} = {}) => mf.dispatchFetch(
    origin + '/api/v1/weather/' + path,
    { method, body: payload && JSON.stringify(payload), headers: {
      ...(auth ? { Authorization: 'Bearer ' + token } : {}),
      ...(payload ? { 'Content-Type': 'application/json' } : {}),
    }},
  );
  const put = (enabled, region) => req('settings', {method:'PUT',payload:{enabled,region}});
  const month = day => req('entries?month=' + day.slice(0,7)).then(r => r.json());
  const unauthorized = await req('settings', {auth:false});
  assert.equal(unauthorized.status, 401, await unauthorized.clone().text());
  assert.equal((await req('settings').then(r => r.json())).enabled, false);
  assert.equal((await req('entries?month=2060-13')).status, 400);
  assert.equal((await put(true, null)).status, 422);
  assert.equal((await put(true, 'https://example.invalid')).status, 422);
  const loadDay = day => req('refresh', {method:'POST',payload:{day}});
  assert.equal((await loadDay(today)).status, 200);
  assert.equal(outbound.length, 0);
  await db.prepare(
    'INSERT INTO source_entries VALUES (?1,?2,?3,?3,1,?4,?5)',
  ).bind('other-owner','weather',today,JSON.stringify({
    region:'tokyo', weather_code:1, high_c:22, low_c:12, estimate:false,
  }), now).run();

  assert.equal((await put(true, 'fukuoka')).status, 204);
  assert.deepEqual((await month(today)).items, []);
  assert.equal(outbound.length, 0);
  assert.equal((await loadDay('2099-01-01')).status, 400);
  assert.equal((await loadDay('2026-02-29')).status, 400);
  assert.equal((await loadDay(yesterday).then(r => r.json())).item, null);
  assert.equal(outbound.length, 0);
  const current = (await loadDay(today).then(r => r.json())).item;
  assert.equal(current.payload.high_c, 14.2);
  assert.equal(current.payload.region, 'fukuoka');
  assert.equal(current.payload.estimate, false);
  assert.equal(outbound.length, 1);
  assert.equal((await loadDay(today).then(r => r.json())).item.payload.region, 'fukuoka');
  assert.equal((await month(today)).items.filter(row => row.day === today).length, 1);
  assert.equal(outbound.length, 1);

  // Simulate prior region history; no network or secret involved in the fixture.
  await db.prepare("UPDATE source_settings SET configuration=?1 WHERE owner_id='local-owner' AND source_id='weather'")
    .bind(JSON.stringify({region:'fukuoka', changes:[
      {day:yesterday,region:'sapporo'}, {day:today,region:'fukuoka'},
    ]})).run();
  outage = true;
  assert.equal((await loadDay(yesterday)).status, 502);
  assert.equal((await month(yesterday)).items.find(row => row.day === yesterday), undefined);
  outage = false;
  const past = (await loadDay(yesterday).then(r => r.json())).item;
  assert.equal(past.payload.region, 'sapporo');
  assert.equal(past.payload.estimate, true);
  assert.equal(outbound.at(-1).hostname, 'archive-api.open-meteo.com');
  assert.equal(outbound.at(-1).searchParams.get('models'), 'ecmwf_ifs');
  assert.equal(outbound.at(-1).searchParams.get('latitude'), '43.0621');
  assert.equal((await put(false,'fukuoka')).status, 204);
  const calls = outbound.length;
  assert.equal((await loadDay(today).then(r => r.json())).item, null);
  assert.deepEqual((await month(today)).items, []);
  assert.equal((await put(true,'tokyo')).status, 204);
  assert.equal((await loadDay(today).then(r => r.json())).item.payload.region, 'fukuoka');
  assert.equal(outbound.length, calls);
});
