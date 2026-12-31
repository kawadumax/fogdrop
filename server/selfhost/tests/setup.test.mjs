// The parts of setup.mjs that need no Cloudflare account.
import { strict as assert } from 'node:assert';
import { test } from 'node:test';
import {
  DEFAULTS, buildConfig, findWorkersDevOrigin, isValidBucket, isValidName, needsSetupCode, newSetupCode,
  normalizeOrigin,
} from '../setup.mjs';

const DB_ID = '11111111-2222-3333-4444-555555555555';

test('names follow Cloudflare rules', () => {
  assert.ok(isValidName('fogdrop'));
  assert.ok(isValidName('my-notes-2'));
  assert.ok(!isValidName('Fogdrop'));
  assert.ok(!isValidName('-fogdrop'));
  assert.ok(!isValidName('fog_drop'));
  assert.ok(!isValidName(''));
  assert.ok(isValidBucket('fogdrop-images'));
  assert.ok(!isValidBucket('ab'));
  assert.ok(!isValidBucket('Images'));
});

test('origins are https with nothing after the host', () => {
  assert.equal(normalizeOrigin('https://Notes.Example.org/'), 'https://notes.example.org');
  assert.equal(normalizeOrigin(' https://fogdrop.me.workers.dev '), 'https://fogdrop.me.workers.dev');
  assert.throws(() => normalizeOrigin('http://notes.example.org'));
  assert.throws(() => normalizeOrigin('https://notes.example.org/app'));
  assert.throws(() => normalizeOrigin('https://notes.example.org/?a=1'));
  assert.throws(() => normalizeOrigin('https://user:pw@notes.example.org'));
  assert.throws(() => normalizeOrigin('notes.example.org'));
});

test('finds the workers.dev address of this Worker in deploy output', () => {
  const output = 'Uploaded fogdrop (3.1 sec)\nDeployed fogdrop triggers (0.9 sec)\n  https://fogdrop.someone.workers.dev\n';
  assert.equal(findWorkersDevOrigin(output, 'fogdrop'), 'https://fogdrop.someone.workers.dev');
  assert.equal(findWorkersDevOrigin('https://other.someone.workers.dev', 'fogdrop'), null);
  assert.equal(findWorkersDevOrigin('no address', 'fogdrop'), null);
});

test('the config deploys the prebuilt files with the bindings the Worker reads', () => {
  const settings = { ...DEFAULTS, origin: 'https://fogdrop.someone.workers.dev' };
  const config = buildConfig({ settings, databaseId: DB_ID, compatibilityDate: '2026-12-04' });
  assert.equal(config.main, 'worker/index.js');
  assert.equal(config.build, undefined, 'no build step: the bundle is prebuilt');
  assert.equal(config.keep_vars, true);
  assert.deepEqual(config.vars, {
    FOGDROP_AUTH_MODE: 'session',
    FOGDROP_DEVICE_INGRESS: 'combined_path',
    FOGDROP_UNIFIED_API: '1',
    FOGDROP_ORIGIN: 'https://fogdrop.someone.workers.dev',
  });
  assert.deepEqual(config.assets, { directory: 'web', binding: 'WEB', run_worker_first: true });
  assert.deepEqual(config.d1_databases, [
    { binding: 'DB', database_name: 'fogdrop', database_id: DB_ID, migrations_dir: 'migrations' },
  ]);
  assert.deepEqual(config.r2_buckets, [{ binding: 'IMAGES', bucket_name: 'fogdrop-images' }]);
  assert.deepEqual(config.ratelimits.map(l => l.name), ['LOGIN_LIMIT', 'DEVICE_PAIR_LIMIT', 'DEVICE_API_LIMIT']);
  assert.equal(config.routes, undefined);
  assert.equal(config.account_id, undefined);
});

test('a custom domain adds its route, and the account ID is kept', () => {
  const settings = { ...DEFAULTS, origin: 'https://notes.example.org', account_id: 'abc123' };
  const config = buildConfig({ settings, databaseId: DB_ID, compatibilityDate: '2026-12-04' });
  assert.deepEqual(config.routes, [{ pattern: 'notes.example.org', custom_domain: true }]);
  assert.equal(config.account_id, 'abc123');
});

test('without an origin yet, FOGDROP_ORIGIN is left out', () => {
  const config = buildConfig({ settings: { ...DEFAULTS }, databaseId: DB_ID, compatibilityDate: '2026-12-04' });
  assert.equal(config.vars.FOGDROP_ORIGIN, undefined);
});

test('a setup code is set only when nobody can sign in yet', () => {
  assert.ok(needsSetupCode({ ownerCount: 0, secretNames: [], forced: false }));
  assert.ok(!needsSetupCode({ ownerCount: 1, secretNames: [], forced: false }));
  assert.ok(!needsSetupCode({ ownerCount: 0, secretNames: ['FOGDROP_SETUP_CODE'], forced: false }));
  assert.ok(!needsSetupCode({ ownerCount: 0, secretNames: ['FOGDROP_OWNER_PASSWORD_HASH'], forced: false }));
  assert.ok(needsSetupCode({ ownerCount: 1, secretNames: ['FOGDROP_SETUP_CODE'], forced: true }));
});

test('setup codes are long enough for /setup', () => {
  const code = newSetupCode();
  assert.match(code, /^[A-Za-z0-9_-]{24}$/);
  assert.notEqual(code, newSetupCode());
});
