#!/usr/bin/env node
// Sets up or updates a self-hosted Fogdrop from the prebuilt server bundle
// (fogdrop-server-<version>.zip on GitHub Releases). Needs Node.js 22 and a
// Cloudflare account; no Rust or Flutter.
//
// What it does, in order:
//   1. Signs in to Cloudflare with Wrangler (opens the browser the first time).
//   2. Finds or creates the D1 database and the R2 bucket.
//   3. Writes wrangler.jsonc next to this file.
//   4. Backs up D1 (when it already existed) and applies the D1 migrations.
//   5. Deploys the prebuilt Worker and Web app.
//   6. On a new install, sets a one-time setup code and prints it, for /setup.
//
// Your answers are kept in fogdrop-settings.json. To update, unzip the new
// version, copy fogdrop-settings.json into it and run this again.
//
// Usage: npm ci && npm run setup -- [options]   (run with --help for the options)

import { spawn } from 'node:child_process';
import { randomBytes } from 'node:crypto';
import { existsSync, mkdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { createInterface } from 'node:readline/promises';
import { fileURLToPath } from 'node:url';
import { parseArgs } from 'node:util';

const HERE = dirname(fileURLToPath(import.meta.url));
export const SETTINGS_FILE = 'fogdrop-settings.json';
export const CONFIG_FILE = 'wrangler.jsonc';
export const DEFAULTS = Object.freeze({ name: 'fogdrop', d1: 'fogdrop', r2: 'fogdrop-images' });
// Any namespace_id works as long as it doesn't clash with another one in the account.
export const RATE_LIMITS = Object.freeze([
  { name: 'LOGIN_LIMIT', namespace_id: '1001', simple: { limit: 10, period: 60 } },
  { name: 'DEVICE_PAIR_LIMIT', namespace_id: '1002', simple: { limit: 12, period: 60 } },
  { name: 'DEVICE_API_LIMIT', namespace_id: '1003', simple: { limit: 120, period: 60 } },
]);

const HELP = `Fogdrop self-hosting setup

  npm run setup -- [options]

Options:
  --origin <url>      The address you will open, such as https://notes.example.org.
                      Leave it out to use the Worker's workers.dev address.
  --name <name>       Worker name (default: ${DEFAULTS.name})
  --d1 <name>         D1 database name (default: ${DEFAULTS.d1})
  --r2 <name>         R2 bucket name (default: ${DEFAULTS.r2})
  --account <id>      Cloudflare account ID, if you have more than one
  --new-setup-code    Set a new setup code, for example if you forgot your password
  --check             Only check that the bundle deploys (wrangler deploy --dry-run); needs no account
  --help              Show this help
`;

// ---- Pure helpers (tested in tests/setup.test.mjs) ----

/** Worker and D1 names: lowercase letters, digits and dashes. */
export function isValidName(value) {
  return typeof value === 'string' && /^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$/.test(value);
}

/** R2 bucket names: 3 to 63 lowercase letters, digits and dashes. */
export function isValidBucket(value) {
  return typeof value === 'string' && /^[a-z0-9][a-z0-9-]{1,61}[a-z0-9]$/.test(value);
}

/**
 * Turns what the user typed into an origin like https://notes.example.org,
 * or throws. Only https, and nothing after the host.
 */
export function normalizeOrigin(input) {
  let url;
  try {
    url = new URL(String(input).trim());
  } catch {
    throw new Error(`Not a URL: ${input}`);
  }
  if (url.protocol !== 'https:') throw new Error('The address must start with https://');
  if (url.username || url.password || url.search || url.hash || (url.pathname !== '/' && url.pathname !== '')) {
    throw new Error('Give only the address, such as https://notes.example.org (no path, query or trailing parts)');
  }
  return url.origin;
}

/** The Worker's workers.dev address from `wrangler deploy` output, or null. */
export function findWorkersDevOrigin(output, workerName) {
  const re = /https:\/\/([a-z0-9-]+)\.([a-z0-9-]+)\.workers\.dev\b/g;
  for (const match of String(output).matchAll(re)) {
    if (match[1] === workerName) return `https://${match[1]}.${match[2]}.workers.dev`;
  }
  return null;
}

/** The Wrangler config for the prebuilt bundle. */
export function buildConfig({ settings, databaseId, compatibilityDate }) {
  const config = {
    $schema: 'node_modules/wrangler/config-schema.json',
    name: settings.name,
    main: 'worker/index.js',
    compatibility_date: compatibilityDate,
    workers_dev: true,
    preview_urls: false,
    // Variables you add in the dashboard (such as Mastodon) stay after each deploy.
    keep_vars: true,
    vars: {
      FOGDROP_AUTH_MODE: 'session',
      FOGDROP_DEVICE_INGRESS: 'combined_path',
      FOGDROP_UNIFIED_API: '1',
    },
    assets: { directory: 'web', binding: 'WEB', run_worker_first: true },
    d1_databases: [
      { binding: 'DB', database_name: settings.d1, database_id: databaseId, migrations_dir: 'migrations' },
    ],
    r2_buckets: [{ binding: 'IMAGES', bucket_name: settings.r2 }],
    ratelimits: RATE_LIMITS.map(limit => ({ ...limit, simple: { ...limit.simple } })),
  };
  if (settings.account_id) config.account_id = settings.account_id;
  if (settings.origin) {
    config.vars.FOGDROP_ORIGIN = settings.origin;
    const host = new URL(settings.origin).hostname;
    if (!host.endsWith('.workers.dev')) config.routes = [{ pattern: host, custom_domain: true }];
  }
  return config;
}

/** A setup code of 24 characters (letters, digits, - and _). */
export function newSetupCode() {
  return randomBytes(18).toString('base64url');
}

/** Whether a new setup code is needed, from what the account already holds. */
export function needsSetupCode({ ownerCount, secretNames, forced }) {
  if (forced) return true;
  if (ownerCount > 0) return false;
  return !secretNames.includes('FOGDROP_SETUP_CODE') && !secretNames.includes('FOGDROP_OWNER_PASSWORD_HASH');
}

// ---- Wrangler ----

const WRANGLER = join(HERE, 'node_modules', 'wrangler', 'bin', 'wrangler.js');

function wranglerEnv(accountId) {
  const env = { ...process.env, WRANGLER_SEND_METRICS: 'false' };
  if (accountId) env.CLOUDFLARE_ACCOUNT_ID = accountId;
  return env;
}

/**
 * Runs Wrangler. mode 'capture' keeps the output quiet and returns it,
 * 'show' prints it as it comes and also returns it, 'inherit' hands over the terminal.
 */
function wrangler(args, { mode = 'capture', accountId, input } = {}) {
  return new Promise((resolvePromise, reject) => {
    const stdio = mode === 'inherit' ? 'inherit' : [input === undefined ? 'inherit' : 'pipe', 'pipe', 'pipe'];
    const child = spawn(process.execPath, [WRANGLER, ...args], { cwd: HERE, env: wranglerEnv(accountId), stdio });
    let stdout = '';
    let stderr = '';
    if (mode !== 'inherit') {
      child.stdout.on('data', chunk => {
        stdout += chunk;
        if (mode === 'show') process.stdout.write(chunk);
      });
      child.stderr.on('data', chunk => {
        stderr += chunk;
        if (mode === 'show') process.stderr.write(chunk);
      });
      if (input !== undefined) child.stdin.end(input);
    }
    child.on('error', reject);
    child.on('close', code => resolvePromise({ code, stdout, stderr }));
  });
}

async function wranglerOk(args, options, what) {
  const result = await wrangler(args, options);
  if (result.code !== 0) {
    if (options?.mode === 'capture') process.stderr.write(result.stdout + result.stderr);
    throw new Error(`${what} failed (wrangler exit ${result.code}).`);
  }
  return result;
}

function parseJson(text, what) {
  const start = text.search(/[[{]/);
  try {
    return JSON.parse(start < 0 ? text : text.slice(start));
  } catch {
    throw new Error(`Could not read the answer of ${what}.`);
  }
}

// ---- Steps ----

function readManifest() {
  const file = join(HERE, 'bundle.json');
  if (!existsSync(file)) throw new Error('bundle.json is missing. Run this from the unzipped fogdrop-server folder.');
  return JSON.parse(readFileSync(file, 'utf8'));
}

function readSettings() {
  const file = join(HERE, SETTINGS_FILE);
  return existsSync(file) ? JSON.parse(readFileSync(file, 'utf8')) : {};
}

function writeJson(name, value) {
  writeFileSync(join(HERE, name), `${JSON.stringify(value, null, 2)}\n`);
}

async function ask(rl, question, fallback) {
  const answer = (await rl.question(fallback ? `${question} [${fallback}]: ` : `${question}: `)).trim();
  return answer || fallback || '';
}

async function signIn() {
  let result = await wrangler(['whoami', '--json']);
  if (result.code !== 0) {
    console.log('\nSigning in to Cloudflare. A browser window opens.');
    await wranglerOk(['login'], { mode: 'inherit' }, 'Signing in');
    result = await wranglerOk(['whoami', '--json'], {}, 'Reading your Cloudflare account');
  }
  return parseJson(result.stdout, 'wrangler whoami');
}

async function chooseAccount(rl, user, settings, flag) {
  const chosen = flag || process.env.CLOUDFLARE_ACCOUNT_ID || settings.account_id;
  if (chosen) return chosen;
  const accounts = user.accounts ?? [];
  if (accounts.length <= 1) return accounts[0]?.id;
  console.log('\nYour Cloudflare accounts:');
  accounts.forEach((account, i) => console.log(`  ${i + 1}. ${account.name} (${account.id})`));
  for (;;) {
    const pick = Number(await ask(rl, 'Which account should Fogdrop use? Number', '1'));
    if (Number.isInteger(pick) && pick >= 1 && pick <= accounts.length) return accounts[pick - 1].id;
  }
}

async function askName(rl, question, current, valid, rule) {
  for (;;) {
    const value = await ask(rl, question, current);
    if (valid(value)) return value;
    console.log(`  ${rule}`);
  }
}

async function findDatabase(name, accountId) {
  const { stdout } = await wranglerOk(['d1', 'list', '--json'], { accountId }, 'Listing D1 databases');
  const list = parseJson(stdout, 'wrangler d1 list');
  return list.find(db => db.name === name)?.uuid ?? null;
}

async function ensureDatabase(name, accountId) {
  const existing = await findDatabase(name, accountId);
  if (existing) {
    console.log(`D1 database "${name}" found.`);
    return { id: existing, created: false };
  }
  console.log(`Creating the D1 database "${name}"...`);
  await wranglerOk(['d1', 'create', name, '--update-config=false'], { accountId }, 'Creating the D1 database');
  const id = await findDatabase(name, accountId);
  if (!id) throw new Error(`The D1 database "${name}" was created but can't be found.`);
  return { id, created: true };
}

async function ensureBucket(name, accountId) {
  const info = await wrangler(['r2', 'bucket', 'info', name], { accountId });
  if (info.code === 0) {
    console.log(`R2 bucket "${name}" found.`);
    return;
  }
  console.log(`Creating the R2 bucket "${name}"...`);
  await wranglerOk(['r2', 'bucket', 'create', name, '--update-config=false'], { accountId }, 'Creating the R2 bucket');
}

async function backUp(settings, accountId) {
  mkdirSync(join(HERE, 'backups'), { recursive: true });
  const stamp = new Date().toISOString().replace(/[:.]/g, '-');
  const file = join('backups', `${settings.d1}-${stamp}.sql`);
  console.log(`Backing up D1 to ${file}...`);
  await wranglerOk(['d1', 'export', settings.d1, '--remote', '--output', file, '--config', CONFIG_FILE],
    { accountId }, 'Backing up D1 (nothing was changed)');
}

async function countOwners(settings, accountId) {
  const { stdout } = await wranglerOk(
    ['d1', 'execute', settings.d1, '--remote', '--json', '--config', CONFIG_FILE,
      '--command', 'SELECT COUNT(*) AS n FROM users'],
    { accountId }, 'Checking for an owner account');
  const rows = parseJson(stdout, 'wrangler d1 execute');
  return Number(rows?.[0]?.results?.[0]?.n ?? 0);
}

async function secretNames(accountId) {
  const result = await wrangler(['secret', 'list', '--format', 'json', '--config', CONFIG_FILE], { accountId });
  if (result.code !== 0) return [];
  return parseJson(result.stdout, 'wrangler secret list').map(secret => secret.name);
}

async function deploy(accountId) {
  const { stdout, stderr } = await wranglerOk(['deploy', '--config', CONFIG_FILE], { mode: 'show', accountId },
    'Deploying');
  return stdout + stderr;
}

// ---- Check mode (CI and a quick look before signing in) ----

async function check(manifest) {
  const name = 'wrangler.check.jsonc';
  const outdir = join(tmpdir(), `fogdrop-check-${process.pid}`);
  const settings = { ...DEFAULTS, origin: 'https://fogdrop.example.workers.dev' };
  writeJson(name, buildConfig({ settings, databaseId: '00000000-0000-0000-0000-000000000000',
    compatibilityDate: manifest.compatibility_date }));
  try {
    for (const required of ['worker/index.js', 'worker/index_bg.wasm', 'web/index.html', 'web/main.dart.js', 'migrations']) {
      if (!existsSync(join(HERE, required))) throw new Error(`${required} is missing from the bundle.`);
    }
    await wranglerOk(['deploy', '--dry-run', '--outdir', outdir, '--config', name], { mode: 'show' }, 'The dry run');
    console.log(`\nThe bundle for Fogdrop ${manifest.version} deploys.`);
  } finally {
    rmSync(join(HERE, name), { force: true });
    rmSync(outdir, { recursive: true, force: true });
  }
}

// ---- Main ----

async function main() {
  const { values: flags } = parseArgs({
    options: {
      origin: { type: 'string' },
      name: { type: 'string' },
      d1: { type: 'string' },
      r2: { type: 'string' },
      account: { type: 'string' },
      'new-setup-code': { type: 'boolean', default: false },
      check: { type: 'boolean', default: false },
      help: { type: 'boolean', default: false },
    },
  });
  if (flags.help) {
    console.log(HELP);
    return;
  }
  if (!existsSync(WRANGLER)) throw new Error('Wrangler is not installed here yet. Run "npm ci" first.');
  const manifest = readManifest();
  if (flags.check) return check(manifest);

  console.log(`Fogdrop ${manifest.version} self-hosting setup\n`);
  const saved = readSettings();
  const rl = createInterface({ input: process.stdin, output: process.stdout });
  let settings;
  let accountId;
  try {
    const user = await signIn();
    accountId = await chooseAccount(rl, user, saved, flags.account);
    settings = {
      account_id: accountId,
      name: flags.name ?? saved.name ?? await askName(rl, 'Worker name', DEFAULTS.name, isValidName,
        'Use lowercase letters, digits and dashes.'),
      d1: flags.d1 ?? saved.d1 ?? await askName(rl, 'D1 database name', DEFAULTS.d1, isValidName,
        'Use lowercase letters, digits and dashes.'),
      r2: flags.r2 ?? saved.r2 ?? await askName(rl, 'R2 bucket name', DEFAULTS.r2, isValidBucket,
        'Use 3 to 63 lowercase letters, digits and dashes.'),
      origin: saved.origin,
    };
    if (flags.origin) settings.origin = flags.origin;
    else if (!settings.origin) {
      console.log('\nThe address you will open Fogdrop at. Leave it empty to use the workers.dev address,');
      console.log('which this setup finds for you. For your own domain, its zone must be on this account.');
      settings.origin = await ask(rl, 'Address (https://...)', '');
    }
  } finally {
    rl.close();
  }
  if (!isValidName(settings.name) || !isValidName(settings.d1)) throw new Error('Names use lowercase letters, digits and dashes.');
  if (!isValidBucket(settings.r2)) throw new Error('The R2 bucket name uses 3 to 63 lowercase letters, digits and dashes.');
  settings.origin = settings.origin ? normalizeOrigin(settings.origin) : undefined;

  console.log('');
  const database = await ensureDatabase(settings.d1, accountId);
  await ensureBucket(settings.r2, accountId);
  const write = () => writeJson(CONFIG_FILE, buildConfig({ settings, databaseId: database.id,
    compatibilityDate: manifest.compatibility_date }));
  write();

  if (!database.created) await backUp(settings, accountId);
  console.log('\nApplying D1 migrations...');
  await wranglerOk(['d1', 'migrations', 'apply', settings.d1, '--remote', '--config', CONFIG_FILE],
    { mode: 'inherit', accountId }, 'Applying D1 migrations');

  console.log('\nDeploying the Worker and the Web app...');
  const output = await deploy(accountId);
  if (!settings.origin) {
    settings.origin = findWorkersDevOrigin(output, settings.name);
    if (!settings.origin) throw new Error('Could not find the workers.dev address. Run again with --origin https://...');
    console.log(`\nUsing ${settings.origin}. Deploying again with that address...`);
    write();
    await deploy(accountId);
  }
  writeJson(SETTINGS_FILE, settings);

  const ownerCount = await countOwners(settings, accountId);
  let setupCode;
  if (needsSetupCode({ ownerCount, secretNames: await secretNames(accountId), forced: flags['new-setup-code'] })) {
    setupCode = newSetupCode();
    await wranglerOk(['secret', 'put', 'FOGDROP_SETUP_CODE', '--config', CONFIG_FILE],
      { accountId, input: setupCode }, 'Setting the setup code');
  }

  console.log(`\nFogdrop ${manifest.version} is running at ${settings.origin}`);
  if (setupCode) {
    console.log(`\nOpen ${settings.origin}/setup and enter this setup code with your new password:\n`);
    console.log(`    ${setupCode}\n`);
    console.log('The code works once. After that you can delete FOGDROP_SETUP_CODE in the dashboard.');
  }
  console.log(`\nYour answers are in ${SETTINGS_FILE}. Keep it: to update, unzip the new version,`);
  console.log(`copy ${SETTINGS_FILE} into it and run "npm ci && npm run setup" there.`);
}

if (process.argv[1] && fileURLToPath(import.meta.url) === process.argv[1]) {
  main().catch(error => {
    console.error(`\n${error.message}`);
    process.exit(1);
  });
}
