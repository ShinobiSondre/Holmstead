// Holmstead service (Cloudflare Worker): the map library, and online play
// (see rooms.js).
//
// POST /upload  {map, token, platform}  Checks the Holmstead Plus purchase with
//               Google Play, checks the map, and saves it to the public maps
//               repo on GitHub (maps/<id>.json plus an entry in index.json).
// POST /report  {id, reason}            Opens a GitHub issue so the map can be
//               looked at (and removed by deleting it from the repo).
//
// Settings (wrangler.toml [vars] and secrets):
//   MAPS_REPO        e.g. "ShinobiSondre/holmstead-maps"
//   PACKAGE_NAME     "no.sondre.holmstead"
//   PRODUCT_ID       "holmstead_plus"
//   GITHUB_TOKEN     secret: fine-grained token, maps repo only,
//                    Contents: read and write, Issues: read and write
//   GOOGLE_SERVICE_ACCOUNT  secret: the service account's JSON key, with
//                    access to the app in Play Console (View financial data)

const MAX_TILES = 120;
const MAX_MAPS_PER_BUYER = 25;

import { roomsFetch, Room, Lobby } from './rooms.js';
import { friendsFetch, Player, Board } from './friends.js';

export { Room, Lobby, Player, Board };

export default {
  async fetch(request, env, ctx) {
    const url = new URL(request.url);
    try {
      if (request.method === 'GET' && url.pathname === '/') return json({ ok: true, service: 'holmstead' });
      if (request.method === 'GET' && url.pathname === '/gifs') return await gifs(url, env);
      const online = await roomsFetch(request, env);
      if (online) return online;
      const friends = await friendsFetch(request, env, ctx);
      if (friends) return friends;
      if (request.method !== 'POST') return json({ error: 'Not found' }, 404);
      const body = await request.json().catch(() => null);
      if (!body || typeof body !== 'object') return json({ error: 'Bad request' }, 400);
      if (url.pathname === '/upload') return await upload(body, env);
      if (url.pathname === '/report') return await report(body, env);
      return json({ error: 'Not found' }, 404);
    } catch (e) {
      return json({ error: String(e && e.message ? e.message : e) }, 500);
    }
  },
};

// GIFs for the game chat, from GIPHY. The key stays here on the server
// (set once with: npx wrangler secret put GIPHY_KEY), never in the app.
// Returns GIF ids; the app shows them from GIPHY's media server.
async function gifs(url, env) {
  if (!env.GIPHY_KEY) return json({ error: 'GIFs are not set up on the server yet.' }, 503);
  const q = (url.searchParams.get('q') || '').trim().slice(0, 50);
  const api = new URL(q ? 'https://api.giphy.com/v1/gifs/search' : 'https://api.giphy.com/v1/gifs/trending');
  api.searchParams.set('api_key', env.GIPHY_KEY);
  if (q) api.searchParams.set('q', q);
  api.searchParams.set('limit', '24');
  api.searchParams.set('rating', 'pg-13');
  const res = await fetch(api.toString(), { cf: { cacheTtl: 300 } });
  if (!res.ok) return json({ error: 'GIPHY did not answer.' }, 502);
  const data = await res.json();
  const ids = (data.data || []).map((g) => g.id).filter((id) => /^[A-Za-z0-9]+$/.test(id));
  return json({ ids });
}

function json(data, status = 200) {
  return new Response(JSON.stringify(data), { status, headers: { 'content-type': 'application/json' } });
}

// --- Checking maps -----------------------------------------------------------

function cleanText(s, max) {
  if (typeof s !== 'string') return '';
  // No links, no control characters, single spaces.
  return s.replace(/[\u0000-\u001f\u007f]/g, '').replace(/https?:\/\/\S+/gi, '').replace(/\s+/g, ' ').trim().slice(0, max);
}

function checkMap(m) {
  if (!m || typeof m !== 'object') throw new Error('No map');
  const id = String(m.id || '');
  if (!/^[a-z0-9]{4,40}$/.test(id)) throw new Error('Bad map id');
  const name = cleanText(m.name, 40);
  if (!name) throw new Error('The map needs a name');
  const by = cleanText(m.by || '', 24);
  const tiles = m.t;
  if (!Array.isArray(tiles) || tiles.length === 0 || tiles.length > MAX_TILES) throw new Error('Wrong number of tiles');
  const seen = new Set();
  const clean = [];
  const kinds = new Set();
  let land = 0;
  for (const t of tiles) {
    if (!Array.isArray(t) || t.length < 3) throw new Error('Bad tile');
    const [q, r, terrain, n = 0] = t.map(Number);
    if (![q, r, terrain, n].every(Number.isInteger)) throw new Error('Bad tile');
    if (q < -30 || q > 60 || r < -30 || r > 60) throw new Error('Tile out of range');
    if (terrain < 0 || terrain > 7) throw new Error('Unknown terrain'); // forest..gold (no special tiles)
    if (!(n === 0 || (n >= 2 && n <= 12 && n !== 7))) throw new Error('Bad number');
    const key = q + ',' + r;
    if (seen.has(key)) throw new Error('Two tiles share a spot');
    seen.add(key);
    if (terrain !== 6) { land++; kinds.add(terrain); } // 6 = sea
    clean.push([q, r, terrain, n]);
  }
  if (land < 7) throw new Error('A map needs at least 7 land tiles');
  for (const k of [0, 1, 2, 3, 4]) if (!kinds.has(k)) throw new Error('Every resource needs a tile');
  return { id, name, by, v: 1, t: clean, land };
}

// --- Google Play purchase check ----------------------------------------------

function b64url(bytes) {
  let s = btoa(String.fromCharCode(...new Uint8Array(bytes)));
  return s.replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

async function googleToken(env) {
  const sa = JSON.parse(env.GOOGLE_SERVICE_ACCOUNT);
  const now = Math.floor(Date.now() / 1000);
  const enc = new TextEncoder();
  const header = b64url(enc.encode(JSON.stringify({ alg: 'RS256', typ: 'JWT' })));
  const claims = b64url(enc.encode(JSON.stringify({
    iss: sa.client_email,
    scope: 'https://www.googleapis.com/auth/androidpublisher',
    aud: 'https://oauth2.googleapis.com/token',
    iat: now,
    exp: now + 3000,
  })));
  const pem = sa.private_key.replace(/-----[^-]+-----/g, '').replace(/\s+/g, '');
  const der = Uint8Array.from(atob(pem), (c) => c.charCodeAt(0));
  const key = await crypto.subtle.importKey('pkcs8', der, { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' }, false, ['sign']);
  const sig = await crypto.subtle.sign('RSASSA-PKCS1-v1_5', key, enc.encode(header + '.' + claims));
  const res = await fetch('https://oauth2.googleapis.com/token', {
    method: 'POST',
    headers: { 'content-type': 'application/x-www-form-urlencoded' },
    body: 'grant_type=urn%3Aietf%3Aparams%3Aoauth%3Agrant-type%3Ajwt-bearer&assertion=' + header + '.' + claims + '.' + b64url(sig),
  });
  const j = await res.json();
  if (!j.access_token) throw new Error('Could not sign in to Google Play');
  return j.access_token;
}

async function checkPurchase(token, platform, env) {
  if (platform !== 'android') throw new Error('Sharing maps works from Android for now');
  if (typeof token !== 'string' || token.length < 10 || token.length > 4000) throw new Error('No purchase');
  const access = await googleToken(env);
  const u = 'https://androidpublisher.googleapis.com/androidpublisher/v3/applications/' +
    encodeURIComponent(env.PACKAGE_NAME) + '/purchases/products/' + encodeURIComponent(env.PRODUCT_ID) +
    '/tokens/' + encodeURIComponent(token);
  const res = await fetch(u, { headers: { authorization: 'Bearer ' + access } });
  if (res.status !== 200) throw new Error('Holmstead Plus purchase not found');
  const p = await res.json();
  if (p.purchaseState !== 0) throw new Error('Holmstead Plus is not paid for');
}

async function sha256Hex(s) {
  const d = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(s));
  return [...new Uint8Array(d)].map((b) => b.toString(16).padStart(2, '0')).join('');
}

// --- GitHub ------------------------------------------------------------------

async function gh(env, path, init = {}) {
  const res = await fetch('https://api.github.com/repos/' + env.MAPS_REPO + path, {
    ...init,
    headers: {
      authorization: 'Bearer ' + env.GITHUB_TOKEN,
      accept: 'application/vnd.github+json',
      'user-agent': 'holmstead-map-service',
      ...(init.headers || {}),
    },
  });
  return res;
}

function toB64(text) {
  const bytes = new TextEncoder().encode(text);
  let s = '';
  for (const b of bytes) s += String.fromCharCode(b);
  return btoa(s);
}

function fromB64(b64) {
  const bin = atob(b64.replace(/\n/g, ''));
  return new TextDecoder().decode(Uint8Array.from(bin, (c) => c.charCodeAt(0)));
}

async function getFile(env, path) {
  const res = await gh(env, '/contents/' + path);
  if (res.status === 404) return { sha: undefined, text: null };
  if (!res.ok) throw new Error('GitHub: ' + res.status);
  const j = await res.json();
  return { sha: j.sha, text: fromB64(j.content) };
}

async function putFile(env, path, text, sha, message) {
  const res = await gh(env, '/contents/' + path, {
    method: 'PUT',
    body: JSON.stringify({ message, content: toB64(text), ...(sha ? { sha } : {}) }),
  });
  if (!res.ok) throw new Error('GitHub: ' + res.status);
}

async function upload(body, env) {
  const map = checkMap(body.map);
  await checkPurchase(body.token, body.platform, env);
  const owner = (await sha256Hex(String(body.token))).slice(0, 16);

  // Two tries, in case someone else changed the index at the same moment.
  for (let attempt = 0; attempt < 2; attempt++) {
    const idx = await getFile(env, 'index.json');
    const index = idx.text ? JSON.parse(idx.text) : { maps: [] };
    const existing = index.maps.find((m) => m.id === map.id);
    if (existing && existing.owner !== owner) return json({ error: 'That map belongs to someone else' }, 403);
    if (!existing && index.maps.filter((m) => m.owner === owner).length >= MAX_MAPS_PER_BUYER) {
      return json({ error: 'You have shared the most maps you can (' + MAX_MAPS_PER_BUYER + ')' }, 403);
    }
    const file = await getFile(env, 'maps/' + map.id + '.json');
    const { land, ...stored } = map;
    await putFile(env, 'maps/' + map.id + '.json', JSON.stringify(stored), file.sha, 'Map: ' + map.name);
    const entry = { id: map.id, name: map.name, by: map.by, land, owner, at: new Date().toISOString().slice(0, 10) };
    index.maps = [entry, ...index.maps.filter((m) => m.id !== map.id)];
    try {
      await putFile(env, 'index.json', JSON.stringify(index, null, 1), idx.sha, 'Index: ' + map.name);
      return json({ ok: true, id: map.id });
    } catch (e) {
      if (attempt === 1) throw e;
    }
  }
}

async function report(body, env) {
  const id = String(body.id || '');
  if (!/^[a-z0-9]{4,40}$/.test(id)) return json({ error: 'Bad map id' }, 400);
  const reason = ['offensive', 'spam', 'broken'].includes(body.reason) ? body.reason : 'other';
  const res = await gh(env, '/issues', {
    method: 'POST',
    body: JSON.stringify({
      title: 'Report: ' + id + ' (' + reason + ')',
      body: 'A player reported map `' + id + '` as **' + reason + '**.\n\n' +
        'To remove it, delete `maps/' + id + '.json` and its entry in `index.json`.',
      labels: ['report'],
    }),
  });
  if (!res.ok) throw new Error('GitHub: ' + res.status);
  return json({ ok: true });
}
