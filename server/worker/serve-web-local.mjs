import { createServer, request } from 'node:http';
import { readFile, realpath } from 'node:fs/promises';
import { extname, resolve, sep } from 'node:path';
import { fileURLToPath } from 'node:url';

const host = '127.0.0.1';
const port = Number(process.env.FOGDROP_WEB_PORT ?? 8799);
const upstream = Number(process.env.FOGDROP_API_PORT ?? 8787);
const token = process.env.FOGDROP_LOCAL_TOKEN;
if (!token || token.length < 32) {
  throw new Error('Set FOGDROP_LOCAL_TOKEN to the local Wrangler token. It remains server-side.');
}
for (const value of [port, upstream]) {
  if (!Number.isInteger(value) || value < 1024 || value > 65535) {
    throw new Error('A valid non-privileged loopback port is required.');
  }
}
if (port === upstream) throw new Error('Web and Worker ports must differ.');
const origin = 'http://' + host + ':' + port;
const root = await realpath(fileURLToPath(new URL('../../app/build/web/', import.meta.url)));
const mime = { '.html':'text/html; charset=utf-8', '.js':'text/javascript; charset=utf-8',
  '.json':'application/json', '.wasm':'application/wasm', '.png':'image/png',
  '.ico':'image/x-icon', '.svg':'image/svg+xml', '.ttf':'font/ttf', '.otf':'font/otf' };
const jsonError = (res, status, code) => res.writeHead(status, {
  'content-type': 'application/json', 'cache-control': 'no-store',
}).end(JSON.stringify({ error: { code, message: code } }));

createServer(async (req, res) => {
  const method = req.method;
  if (req.headers.host !== host + ':' + port) return jsonError(res, 403, 'invalid_host');
  try {
    const url = new URL(req.url, origin);
    if (url.origin !== origin) return jsonError(res, 403, 'invalid_origin');
    if (url.pathname.startsWith('/api/')) {
      if (req.headers['sec-fetch-site'] === 'cross-site' ||
          (req.headers.origin && req.headers.origin !== origin) ||
          (['POST', 'PATCH', 'DELETE'].includes(method) && req.headers.origin !== origin)) {
        return jsonError(res, 403, 'invalid_origin');
      }
      const headers = { authorization: 'Bearer ' + token };
      for (const key of ['content-type', 'content-length', 'if-match', 'accept']) {
        if (req.headers[key]) headers[key] = req.headers[key];
      }
      const upstreamRequest = request({ host, port: upstream,
        path: url.pathname + url.search, method, headers }, reply => {
        res.writeHead(reply.statusCode, reply.headers);
        reply.pipe(res);
      });
      upstreamRequest.setTimeout(12_000, () => upstreamRequest.destroy());
      upstreamRequest.on('error', () => {
        if (!res.headersSent) jsonError(res, 502, 'local_worker_unavailable');
        else res.destroy();
      });
      req.pipe(upstreamRequest);
      return;
    }
    if (method !== 'GET' && method !== 'HEAD') return jsonError(res, 405, 'not_allowed');
    const requested = url.pathname === '/' ? 'index.html' : decodeURIComponent(url.pathname).slice(1);
    const path = await realpath(resolve(root, requested));
    if (!path.startsWith(root + sep)) return jsonError(res, 404, 'not_found');
    const content = await readFile(path);
    res.writeHead(200, {
      'content-type': mime[extname(path)] ?? 'application/octet-stream',
      'content-length': content.length, 'cache-control': 'no-store',
      'x-content-type-options': 'nosniff',
    }).end(method === 'HEAD' ? undefined : content);
  } catch {
    if (!res.headersSent) jsonError(res, 404, 'not_found');
    else res.destroy();
  }
}).listen(port, host, () => console.log('Fogdrop Flutter + local D1: ' + origin + '/'));
