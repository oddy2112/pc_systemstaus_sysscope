#!/usr/bin/env node
/* SysScope collector server — zero dependencies (Node stdlib only).
 * Serves index.html and feeds it live Windows metrics collected by
 * dyn.ps1 (fast, polled) and static.ps1 (slow hardware inventory, cached).
 * Binds to 127.0.0.1 only. Run: node server.js   (or double-click launch.bat)
 */
const http = require('http');
const fs = require('fs');
const path = require('path');
const { execFile } = require('child_process');

const PORT = process.env.PORT || 8917;
const HOST = '127.0.0.1';
const DIR = __dirname;
const DYN_CACHE_MS = 2000;          // dedupe rapid polls
const STATIC_CACHE_MS = 10 * 60 * 1000;

let dynCache = null, dynAt = 0, dynInFlight = null;
let staticCache = null, staticAt = 0, staticInFlight = null;

function runPs1(file, timeoutMs) {
  return new Promise((resolve, reject) => {
    execFile('powershell.exe',
      ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', path.join(DIR, file)],
      { timeout: timeoutMs, maxBuffer: 16 * 1024 * 1024, windowsHide: true },
      (err, stdout, stderr) => {
        if (err) return reject(new Error(stderr ? String(stderr).slice(0, 500) : err.message));
        try { resolve(JSON.parse(stdout)); }
        catch (e) { reject(new Error('bad JSON from ' + file + ': ' + String(stdout).slice(0, 300))); }
      });
  });
}

function getDynamic(force) {
  if (!force && dynCache && Date.now() - dynAt < DYN_CACHE_MS) return Promise.resolve(dynCache);
  if (dynInFlight) return dynInFlight;
  dynInFlight = runPs1('dyn.ps1', 30000)
    .then(d => { dynCache = d; dynAt = Date.now(); dynInFlight = null; return d; })
    .catch(e => { dynInFlight = null; throw e; });
  return dynInFlight;
}

function getStatic(force) {
  if (!force && staticCache && Date.now() - staticAt < STATIC_CACHE_MS) return Promise.resolve(staticCache);
  if (staticInFlight) return staticInFlight;
  staticInFlight = runPs1('static.ps1', 120000)
    .then(d => { staticCache = d; staticAt = Date.now(); staticInFlight = null; return d; })
    .catch(e => { staticInFlight = null; throw e; });
  return staticInFlight;
}

function sendJson(res, code, obj) {
  const body = JSON.stringify(obj);
  res.writeHead(code, {
    'Content-Type': 'application/json; charset=utf-8',
    'Cache-Control': 'no-store',
    'X-Content-Type-Options': 'nosniff'
  });
  res.end(body);
}

const MIME = { '.html': 'text/html; charset=utf-8', '.js': 'text/javascript; charset=utf-8', '.json': 'application/json' };
function serveFile(res, file) {
  const p = path.join(DIR, file);
  fs.readFile(p, (err, buf) => {
    if (err) { res.writeHead(404, { 'Content-Type': 'text/plain' }); return res.end('not found: ' + file); }
    res.writeHead(200, { 'Content-Type': MIME[path.extname(file)] || 'application/octet-stream', 'X-Content-Type-Options': 'nosniff' });
    res.end(buf);
  });
}

const server = http.createServer((req, res) => {
  const url = new URL(req.url, 'http://x');
  const route = url.pathname;

  // Only accept requests addressed to this exact local origin. This blocks
  // cross-site browser requests (including CSRF attempts against /api/kill)
  // and DNS-rebinding requests using an attacker-controlled Host header.
  const expectedHost = HOST + ':' + PORT;
  const origin = req.headers.origin;
  if (req.headers.host !== expectedHost || (origin && origin !== 'http://' + expectedHost)) {
    return sendJson(res, 403, { error: 'local requests only' });
  }
  if (req.method === 'OPTIONS') return sendJson(res, 403, { error: 'cross-origin requests are not allowed' });

  if (route === '/' || route === '/index.html') return serveFile(res, 'index.html');
  if (route === '/server.js' || route === '/dyn.ps1' || route === '/static.ps1') return serveFile(res, route.slice(1));

  if (route === '/api/health') return sendJson(res, 200, { ok: true, app: 'sysscope', port: PORT });

  if (route === '/api/dynamic') {
    return getDynamic(url.searchParams.has('force'))
      .then(d => sendJson(res, 200, d))
      .catch(e => sendJson(res, 500, { error: String(e.message || e) }));
  }

  if (route === '/api/static') {
    return getStatic(url.searchParams.has('force'))
      .then(d => sendJson(res, 200, d))
      .catch(e => sendJson(res, 500, { error: String(e.message || e) }));
  }

  if (route === '/api/system') {
    return Promise.all([
      getDynamic(false).catch(e => ({ error: String(e.message || e) })),
      Promise.resolve(staticCache) // static may still be collecting; return null then
    ]).then(([dyn, stat]) => sendJson(res, 200, { static: stat, dynamic: dyn }));
  }

  if (route === '/api/kill' && req.method === 'POST') {
    let body = '';
    req.on('data', c => { body += c; if (body.length > 4096) req.destroy(); });
    req.on('end', () => {
      let pid;
      try { pid = parseInt(JSON.parse(body || '{}').pid, 10); } catch { return sendJson(res, 400, { error: 'bad json' }); }
      if (!Number.isInteger(pid) || pid <= 0) return sendJson(res, 400, { error: 'invalid pid' });
      if (pid === process.pid) return sendJson(res, 400, { error: 'refusing to kill the collector server' });
      execFile('taskkill', ['/PID', String(pid), '/F'], { timeout: 10000, windowsHide: true }, (err, stdout, stderr) => {
        if (err) return sendJson(res, 500, { error: String((stderr || err.message || '')).slice(0, 400) });
        dynCache = null; dynAt = 0;
        sendJson(res, 200, { ok: true, output: String(stdout).trim() });
      });
    });
    return;
  }

  sendJson(res, 404, { error: 'unknown route', route });
});

server.listen(PORT, HOST, () => {
  console.log('SysScope listening on http://' + HOST + ':' + PORT + '  (Ctrl+C to stop)');
});
