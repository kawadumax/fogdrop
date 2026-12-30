// Sets the owner password for FOGDROP_AUTH_MODE=session.
//
//   node scripts/set-owner-password.mjs --worker fogdrop-example
//   node scripts/set-owner-password.mjs --print
//
// The password is read twice from the terminal without echo. Only a salted
// PBKDF2 hash leaves this process: it is piped to `wrangler secret put
// FOGDROP_OWNER_PASSWORD_HASH` (or printed with --print, for other hosts).
// Nothing is written to disk.
import { pbkdf2Sync, randomBytes } from 'node:crypto';
import { spawn } from 'node:child_process';
import { pathToFileURL } from 'node:url';

export const ITERATIONS = 100_000; // Workers' WebCrypto allows at most 100,000.
const MIN_LENGTH = 12;
const MAX_LENGTH = 512;

const b64url = (buf) => Buffer.from(buf).toString('base64url');

export function hashPassword(password, salt = randomBytes(16), iterations = ITERATIONS) {
  const hash = pbkdf2Sync(Buffer.from(password, 'utf8'), salt, iterations, 32, 'sha256');
  return `pbkdf2-sha256$${iterations}$${b64url(salt)}$${b64url(hash)}`;
}

function readHidden(prompt) {
  return new Promise((resolve, reject) => {
    const { stdin, stderr } = process;
    if (!stdin.isTTY) {
      reject(new Error('Run this in a terminal; the password is read without echo.'));
      return;
    }
    stderr.write(prompt);
    stdin.setRawMode(true);
    stdin.resume();
    stdin.setEncoding('utf8');
    let value = '';
    const done = (error) => {
      stdin.setRawMode(false);
      stdin.pause();
      stdin.off('data', onData);
      stderr.write('\n');
      if (error) reject(error); else resolve(value);
    };
    const onData = (chunk) => {
      for (const ch of chunk) {
        if (ch === '\r' || ch === '\n') return done();
        if (ch === '\u0003') return done(new Error('Cancelled.'));
        if (ch === '\u007f' || ch === '\b') value = value.slice(0, -1);
        else if (ch >= ' ') value += ch;
      }
    };
    stdin.on('data', onData);
  });
}

function parseArgs(argv) {
  const args = { worker: null, print: false };
  for (let i = 0; i < argv.length; i++) {
    if (argv[i] === '--print') args.print = true;
    else if (argv[i] === '--worker') args.worker = argv[++i];
    else throw new Error('Unknown argument: ' + argv[i]);
  }
  if (args.print === Boolean(args.worker)) {
    throw new Error('Use either --worker <name> or --print.');
  }
  if (args.worker && !/^fogdrop-[a-z0-9](?:[a-z0-9-]{0,38}[a-z0-9])?$/.test(args.worker)) {
    throw new Error('Worker names start with fogdrop- (lowercase letters, digits, hyphens).');
  }
  return args;
}

function putSecret(worker, value) {
  // The worker name is checked above, so a shell on Windows sees no user text.
  const windows = process.platform === 'win32';
  const child = spawn(windows ? 'npx.cmd' : 'npx',
    ['wrangler', 'secret', 'put', 'FOGDROP_OWNER_PASSWORD_HASH', '--name', worker],
    { stdio: ['pipe', 'inherit', 'inherit'], shell: windows });
  child.stdin.end(value + '\n');
  return new Promise((resolve, reject) => {
    child.on('error', reject);
    child.on('exit', (code) => code === 0 ? resolve() : reject(new Error('wrangler exited with ' + code)));
  });
}

async function main() {
  const args = parseArgs(process.argv.slice(2));
  const first = await readHidden('New owner password: ');
  if (first.length < MIN_LENGTH || first.length > MAX_LENGTH) {
    throw new Error(`Use ${MIN_LENGTH} to ${MAX_LENGTH} characters.`);
  }
  const second = await readHidden('Repeat it: ');
  if (first !== second) throw new Error('The two entries differ; nothing was changed.');
  const value = hashPassword(first);
  if (args.print) {
    process.stdout.write(value + '\n');
    return;
  }
  await putSecret(args.worker, value);
  console.error('Saved FOGDROP_OWNER_PASSWORD_HASH on ' + args.worker + '. Existing sessions stay valid until they expire or you log out.');
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  main().catch((error) => {
    console.error(error.message);
    process.exit(1);
  });
}
