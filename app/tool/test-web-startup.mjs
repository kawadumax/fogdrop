import { strict as assert } from 'node:assert';
import { readFileSync } from 'node:fs';
import { test } from 'node:test';
import { runInNewContext } from 'node:vm';

const index = readFileSync(new URL('../web/index.html', import.meta.url), 'utf8');
const script = index.match(/<script id="fogdrop-startup-script">([\s\S]+?)<\/script>/)[1];

function boot(language = 'ja-JP', title = 'dogdrop') {
  const events = new Map();
  const afterFrame = [];
  let timer;
  let removed = false;
  let reloads = 0;
  let inserted;
  const retry = { hidden: true, addEventListener: (name, callback) => events.set(name, callback) };
  const elements = {
    'fogdrop-startup': { remove: () => { removed = true; } },
    'fogdrop-startup-title': {},
    'fogdrop-startup-status': {},
    'fogdrop-startup-retry': retry,
  };
  const document = {
    title, documentElement: {}, getElementById: id => elements[id],
    createElement: () => ({ addEventListener: (name, callback) => events.set(name, callback) }),
    body: { append: script => {
      assert.ok(events.has('flutter-first-frame'), 'listen before requiring Flutter');
      inserted = script;
    } },
  };
  const window = {
    location: { reload: () => { reloads += 1; } },
    addEventListener: (name, callback) => events.set(name, callback),
    setTimeout: callback => { timer = callback; return 1; },
    clearTimeout: () => { timer = undefined; },
    requestAnimationFrame: callback => afterFrame.push(callback),
  };
  runInNewContext(script, { document, window, navigator: { language } });
  return { events, elements, afterFrame, document, retry, inserted,
    get timer() { return timer; },
    get removed() { return removed; },
    get reloads() { return reloads; },
  };
}

test('localized first paint and immediate handoff to Flutter', () => {
  assert.ok(index.includes('branding/fogdrop-splash.png'));
  assert.ok(index.includes('role="status"'));
  const b = boot();
  assert.equal(b.inserted.src, 'flutter_bootstrap.js');
  assert.equal(b.elements['fogdrop-startup-title'].textContent, 'dogdrop');
  assert.equal(b.elements['fogdrop-startup-status'].textContent, '読み込み中…');
  assert.equal(b.document.documentElement.lang, 'ja');
  assert.equal(b.retry.hidden, true);
  assert.equal(b.removed, false);
  b.events.get('flutter-first-frame')();
  assert.equal(b.timer, undefined);
  b.afterFrame.shift()();
  b.afterFrame.shift()();
  assert.equal(b.removed, true);
});

test('slow or failed startup offers a manual reload without clearing data', () => {
  const b = boot('en-US', 'Fogdrop');
  b.timer();
  assert.equal(b.elements['fogdrop-startup-status'].textContent, 'This is taking longer than usual.');
  assert.equal(b.retry.hidden, false);
  assert.equal(b.reloads, 0);
  b.events.get('click')();
  assert.equal(b.reloads, 1);
  const f = boot();
  f.events.get('error')();
  assert.equal(f.timer, undefined);
  assert.equal(f.elements['fogdrop-startup-status'].textContent, '読み込めませんでした。');
  assert.equal(f.retry.hidden, false);
});
