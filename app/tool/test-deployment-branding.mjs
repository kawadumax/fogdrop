import { strict as assert } from 'node:assert';
import { readFileSync } from 'node:fs';
import { runInNewContext } from 'node:vm';
const asset = (path) => readFileSync(new URL('../web/' + path, import.meta.url));
const source = asset('deployment-branding.js').toString();
const html = asset('index.html').toString();
const baseline = JSON.parse(asset('manifest.json'));
const ids = ['fogdrop-manifest', 'fogdrop-touch-title', 'fogdrop-touch-icon', 'fogdrop-favicon'];
for (const id of ids) assert.ok(html.includes('id="' + id + '"'));
assert.ok(html.indexOf('deployment-branding.js') < html.indexOf('flutter_bootstrap.js'));
for (const [host, name, title] of [
  ['preview.example.com', 'preview', 'Fogdrop Preview'],
  ['dogfood.example.com', 'dogfood', 'dogdrop'],
  ['localhost', '', 'unchanged'],
  ['dogfood.example.com.example.net', '', 'unchanged'],
]) {
  const values = new Map(ids.map(id => [id, {}]));
  const document = {
    title: 'unchanged',
    documentElement: {dataset: {}},
    getElementById: (id) => ({
      setAttribute: (key, value) => values.get(id)[key] = value,
    }),
  };
  runInNewContext(source, {document, window:{location:{hostname:host}, fogdropDeployments:{
    'preview.example.com': ['preview', 'Fogdrop Preview', 'branding/preview-splash.png'],
    'dogfood.example.com': ['dogfood', 'dogdrop'],
  }}});
  assert.equal(document.title, title);
  if (!name) {
    assert.equal(values.get('fogdrop-manifest').href, undefined);
    continue;
  }
  assert.equal(values.get('fogdrop-touch-title').content, title);
  assert.equal(values.get('fogdrop-favicon').type, 'image/svg+xml');
  assert.match(asset(values.get('fogdrop-favicon').href).toString(), /<svg/);
  const manifest = JSON.parse(asset(values.get('fogdrop-manifest').href));
  assert.equal(manifest.name, title);
  assert.equal(manifest.start_url, baseline.start_url);
  assert.equal(manifest.display, baseline.display);
  for (const icon of manifest.icons) {
    assert.match(icon.purpose, /maskable/);
    const png = asset(icon.src);
    assert.equal(png.readUInt32BE(16) + 'x' + png.readUInt32BE(20), icon.sizes);
    assert.ok(icon.src.startsWith('branding/' + name + '-'));
  }
  assert.equal(values.get('fogdrop-touch-icon').href, manifest.icons[0].src);
}
console.log('Both PWA brands, tab metadata, PNG dimensions and stable install scope verified.');
