// The web process: pages, API and live updates on one port.
import { createReadStream } from 'node:fs';
import { stat } from 'node:fs/promises';
import { createServer } from 'node:http';
import { extname, join, normalize } from 'node:path';
import pg from 'pg';
import { PgBoss } from 'pg-boss';
import { WebSocketServer } from 'ws';
import { CHANNEL, connectionString, QUEUE } from './settings.js';

const PUBLIC = join(import.meta.dirname, 'public');
const TYPES = { '.html': 'text/html; charset=utf-8', '.js': 'text/javascript', '.css': 'text/css', '.svg': 'image/svg+xml' };
const MAX_BODY = 10_000;

const db = new pg.Pool({ connectionString, max: 5 });
db.on('error', (error) => console.error('database connection lost:', error.message));
const boss = new PgBoss({ connectionString, supervise: false, schedule: false });
boss.on('error', (error) => console.error('queue:', error.message));
await boss.start();

const json = (response, status, body) => {
  response.writeHead(status, { 'content-type': 'application/json' });
  response.end(JSON.stringify(body));
};

async function readText(request) {
  let body = '';
  for await (const chunk of request) {
    body += chunk;
    if (body.length > MAX_BODY) return null;
  }
  try {
    const { text } = JSON.parse(body);
    return typeof text === 'string' && text.trim() !== '' && text.length <= 200 ? text.trim() : null;
  } catch {
    return null;
  }
}

async function api(request, response, path) {
  if (path !== '/api/messages') return json(response, 404, { error: 'Not found' });
  if (request.method === 'GET') {
    const { rows } = await db.query('select id, text, result from messages order by id desc limit 20');
    return json(response, 200, rows);
  }
  if (request.method !== 'POST') return json(response, 405, { error: 'Use GET or POST' });
  const text = await readText(request);
  if (text === null) return json(response, 422, { error: 'Send {"text": "..."} with 1 to 200 characters' });
  const { rows } = await db.query('insert into messages (text) values ($1) returning id, text, result', [text]);
  await boss.send(QUEUE, { id: rows[0].id }); // The worker does the slow part.
  return json(response, 202, rows[0]);
}

async function page(response, path) {
  const wanted = join(PUBLIC, normalize(path));
  const found = wanted.startsWith(PUBLIC) && (await stat(wanted).catch(() => null))?.isFile();
  const file = found ? wanted : join(PUBLIC, 'index.html'); // Any other page address is the front end's to answer.
  response.writeHead(200, {
    'content-type': TYPES[extname(file)] ?? 'application/octet-stream',
    'cache-control': path.startsWith('/assets/') && found ? 'public, max-age=31536000, immutable' : 'no-cache',
  });
  createReadStream(file).pipe(response);
}

const server = createServer(async (request, response) => {
  try {
    const path = decodeURIComponent(new URL(request.url, 'http://localhost').pathname);
    if (path === '/up') {
      await db.query('select 1');
      return json(response, 200, { ok: true });
    }
    if (path === '/api' || path.startsWith('/api/')) return await api(request, response, path);
    return await page(response, path);
  } catch (error) {
    console.error(request.method, request.url, error.message);
    if (!response.headersSent) json(response, error instanceof URIError ? 400 : 500, { error: 'Something went wrong' });
  }
});

// Live updates on /ws. The worker is another process, so it tells this one through the database.
const sockets = new WebSocketServer({ server, path: '/ws' });

async function listen() {
  const listener = new pg.Client({ connectionString });
  let lost = false;
  const again = (error) => {
    if (lost) return;
    lost = true;
    console.error('live updates lost the database:', error.message);
    listener.end().catch(() => {});
    setTimeout(listen, 2_000);
  };
  listener.on('error', again);
  listener.on('notification', ({ payload }) => {
    for (const socket of sockets.clients) socket.send(payload);
  });
  await listener.connect().then(() => listener.query(`listen ${CHANNEL}`)).catch(again);
}
await listen();

const port = Number(process.env.PORT ?? 3000);
server.listen(port, () => console.log(`listening on ${port}`));

process.once('SIGTERM', () => {
  for (const socket of sockets.clients) socket.close(1001);
  server.close(() => process.exit(0));
});
