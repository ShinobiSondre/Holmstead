// Online play: a relay between one host phone and the phones that join it.
// The host phone runs the game (as over Bluetooth); this only passes messages
// along. One Durable Object per room, named by its join code. WebSockets use
// the hibernation API, so idle rooms cost nothing.
//
// Host:   WebSocket  /host?name=<game name>[&code=XXXXX&key=<secret>]
//         <- {"t":"code","code":"K7P2Q","key":"..."}
//         <- {"t":"join","p":"<peer>"} / {"t":"msg","p":"<peer>","d":"<text>"} / {"t":"leave","p":"<peer>"}
//         -> {"t":"msg","p":"<peer>","d":"<text>"} / {"t":"kick","p":"<peer>"}
//         -> {"t":"started"}  (the game began: off the Rooms list)
// Joiner: GET /room/<code>  -> {"name": "...", "locked": bool} or 404
//         WebSocket  /room/<code>/join[?pw=<password>]   (plain text both ways)
// Rooms:  GET /rooms  -> {"rooms": [{code, name, host, players, locked}]}
//
// A host can give the room a name, a password, and list it publicly
// (&room=<name>&pw=<password>&listed=1 on /host).

import { Table } from './table.js';

const ALPHABET = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
const MAX_PLAYERS = 8;
const MAX_MESSAGE = 512 * 1024;

function code5() {
  const b = crypto.getRandomValues(new Uint8Array(5));
  return [...b].map((x) => ALPHABET[x % ALPHABET.length]).join('');
}

function normalize(code) {
  const c = String(code || '').toUpperCase().replace(/[^A-Z0-9]/g, '');
  return /^[A-Z2-9]{5}$/.test(c) ? c : null;
}

async function sha(text) {
  const d = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(text));
  return [...new Uint8Array(d)].map((b) => b.toString(16).padStart(2, '0')).join('');
}

const lobby = (env) => env.LOBBY.get(env.LOBBY.idFromName('all'));

async function tellLobby(env, op, body) {
  try {
    await lobby(env).fetch('https://lobby/' + op, { method: 'POST', body: JSON.stringify(body) });
  } catch {}
}

/** Routes online-play requests; returns null for other paths. */
export async function roomsFetch(request, env) {
  const url = new URL(request.url);
  const room = (code) => env.ROOMS.get(env.ROOMS.idFromName(code));
  if (url.pathname === '/rooms') return lobby(env).fetch('https://lobby/list', { method: 'POST', body: '{}' });
  // A game kept on the server (see table.js): made here, then joined by code.
  if (url.pathname === '/create' && request.method === 'POST') {
    const body = await request.text();
    if (body.length > 64 * 1024) return new Response(JSON.stringify({ error: 'Too big' }), { status: 413 });
    for (let i = 0; i < 6; i++) {
      const code = code5();
      const res = await room(code).fetch('https://room/create?code=' + code, { method: 'POST', body });
      if (res.status !== 409) return res;
    }
    return new Response(JSON.stringify({ error: 'No free room code' }), { status: 503 });
  }
  if (url.pathname === '/host') {
    if (request.headers.get('Upgrade') !== 'websocket') return new Response('Expected a WebSocket', { status: 426 });
    // Coming back to the same room after the connection dropped.
    const again = normalize(url.searchParams.get('code'));
    if (again) return room(again).fetch(request);
    for (let i = 0; i < 6; i++) {
      const code = code5();
      const u = new URL(request.url);
      u.searchParams.set('code', code);
      const res = await room(code).fetch(new Request(u, request));
      if (res.status !== 409) return res;
    }
    return new Response('No free room code', { status: 503 });
  }
  const m = url.pathname.match(/^\/room\/([A-Za-z0-9]+)(\/join)?$/);
  if (m) {
    const code = normalize(m[1]);
    if (!code) return new Response(JSON.stringify({ error: 'No such game' }), { status: 404 });
    return room(code).fetch(request);
  }
  return null;
}

export class Room {
  constructor(state, env) {
    this.state = state;
    this.env = env;
    this.table = new Table(this);
  }

  async isTable() {
    return (await this.state.storage.get('mode')) === 'table';
  }

  async announceDown(code) {
    await tellLobby(this.env, 'down', { code });
  }

  host() {
    return this.state.getWebSockets('host').find((w) => w.readyState === 1) || null;
  }

  peer(id) {
    return this.state.getWebSockets('p:' + id)[0] || null;
  }

  async fetch(request) {
    const url = new URL(request.url);
    if (url.pathname === '/create') {
      let body;
      try {
        body = JSON.parse(await request.text());
      } catch {
        return new Response(JSON.stringify({ error: 'Bad request' }), { status: 400 });
      }
      return this.table.create(body || {}, normalize(url.searchParams.get('code')));
    }
    if (await this.isTable()) return this.table.fetch(request, url);
    const upgrade = request.headers.get('Upgrade') === 'websocket';

    if (url.pathname === '/host') {
      if (!upgrade) return new Response('Expected a WebSocket', { status: 426 });
      const code = normalize(url.searchParams.get('code'));
      const key = url.searchParams.get('key') || '';
      const savedKey = await this.state.storage.get('key');
      const existing = this.host();
      if (savedKey && key !== savedKey) return new Response('Room taken', { status: 409 });
      if (!savedKey && existing) return new Response('Room taken', { status: 409 });
      if (existing) existing.close(4001, 'Replaced');
      const newKey = savedKey || [...crypto.getRandomValues(new Uint8Array(16))].map((b) => b.toString(16).padStart(2, '0')).join('');
      const name = String(url.searchParams.get('room') || url.searchParams.get('name') || 'Holmstead game')
        .replace(/[\u0000-\u001f]/g, '').trim().slice(0, 32) || 'Holmstead game';
      const host = String(url.searchParams.get('name') || '').replace(/[\u0000-\u001f]/g, '').trim().slice(0, 24);
      const pw = url.searchParams.get('pw') || '';
      const listed = url.searchParams.get('listed') === '1';
      // A host coming back keeps the room's name and password.
      if (!savedKey) {
        await this.state.storage.put({
          name,
          host,
          code,
          listed,
          started: false,
          pw: pw ? await sha(code + ':' + pw) : '',
        });
      }
      await this.state.storage.put('key', newKey);
      const pair = new WebSocketPair();
      this.state.acceptWebSocket(pair[1], ['host']);
      pair[1].send(JSON.stringify({ t: 'code', code, key: newKey }));
      await this.announce();
      return new Response(null, { status: 101, webSocket: pair[0] });
    }

    const join = url.pathname.endsWith('/join');
    if (!join) {
      const host = this.host();
      if (!host) return new Response(JSON.stringify({ error: 'No such game' }), { status: 404 });
      return new Response(JSON.stringify({ name: await this.state.storage.get('name'), locked: !!(await this.state.storage.get('pw')) }), {
        headers: { 'content-type': 'application/json' },
      });
    }
    if (!upgrade) return new Response('Expected a WebSocket', { status: 426 });
    const host = this.host();
    if (!host) return new Response('No such game', { status: 404 });
    const pwHash = await this.state.storage.get('pw');
    if (pwHash) {
      const code = await this.state.storage.get('code');
      if ((await sha(code + ':' + (url.searchParams.get('pw') || ''))) !== pwHash) {
        return new Response('Wrong password', { status: 401 });
      }
    }
    if (this.state.getWebSockets('peer').length >= MAX_PLAYERS) return new Response('The game is full', { status: 403 });
    const id = [...crypto.getRandomValues(new Uint8Array(6))].map((b) => b.toString(16).padStart(2, '0')).join('');
    const pair = new WebSocketPair();
    this.state.acceptWebSocket(pair[1], ['peer', 'p:' + id]);
    pair[1].serializeAttachment({ id });
    host.send(JSON.stringify({ t: 'join', p: id }));
    await this.announce();
    return new Response(null, { status: 101, webSocket: pair[0] });
  }

  async webSocketMessage(ws, message) {
    if (typeof message !== 'string' || message.length > MAX_MESSAGE) return;
    const tags = this.state.getTags(ws);
    if (tags.includes('tp')) return this.table.message(ws, message);
    if (tags.includes('host')) {
      let m;
      try {
        m = JSON.parse(message);
      } catch {
        return;
      }
      if (m && m.t === 'started') {
        await this.state.storage.put('started', true);
        await this.announce();
        return;
      }
      const to = m && typeof m.p === 'string' ? this.peer(m.p) : null;
      if (!to) return;
      if (m.t === 'msg' && typeof m.d === 'string') to.send(m.d);
      if (m.t === 'kick') to.close(4002, 'Removed by the host');
      return;
    }
    const a = ws.deserializeAttachment();
    const host = this.host();
    if (a && host) host.send(JSON.stringify({ t: 'msg', p: a.id, d: message }));
  }

  async webSocketClose(ws) {
    if (this.state.getTags(ws).includes('tp')) return this.table.closed(ws);
    this.gone(ws);
  }

  async webSocketError(ws) {
    if (this.state.getTags(ws).includes('tp')) return this.table.closed(ws);
    this.gone(ws);
  }

  gone(ws) {
    const tags = this.state.getTags(ws);
    if (tags.includes('host')) {
      if (this.host()) return; // Replaced by a newer connection.
      // The phones reconnect by themselves once the host is back (with its
      // key, within 3 minutes) and the host sends them the whole game.
      for (const p of this.state.getWebSockets('peer')) p.close(4003, 'The host is reconnecting');
      this.state.storage.setAlarm(Date.now() + 3 * 60 * 1000);
      this.announce();
      return;
    }
    const a = ws.deserializeAttachment();
    const host = this.host();
    if (a && host) host.send(JSON.stringify({ t: 'leave', p: a.id }));
    this.announce();
  }

  /** Puts the room on the public Rooms list (or takes it off). */
  async announce() {
    if (await this.isTable()) {
      await this.table.load();
      const row = this.table.listing();
      const code = this.table.t?.code;
      if (!code) return;
      return row ? tellLobby(this.env, 'up', row) : tellLobby(this.env, 'down', { code });
    }
    const s = await this.state.storage.get(['code', 'name', 'host', 'listed', 'started', 'pw']);
    const code = s.get('code');
    if (!code) return;
    if (!s.get('listed') || s.get('started') || !this.host()) return tellLobby(this.env, 'down', { code });
    await tellLobby(this.env, 'up', {
      code,
      name: s.get('name'),
      host: s.get('host'),
      players: 1 + this.state.getWebSockets('peer').length,
      locked: !!s.get('pw'),
    });
  }

  // No host for 3 minutes: close the room.
  async alarm() {
    if (await this.isTable()) return this.table.alarm();
    if (this.host()) return;
    const code = await this.state.storage.get('code');
    if (code) await tellLobby(this.env, 'down', { code });
    await this.state.storage.deleteAll();
  }
}

/** The public list of open rooms (one object for everyone). */
export class Lobby {
  constructor(state) {
    this.state = state;
  }

  async fetch(request) {
    const op = new URL(request.url).pathname.slice(1);
    const b = await request.json().catch(() => ({}));
    const rooms = (await this.state.storage.get('rooms')) || {};
    const now = Date.now();
    if (op === 'up') {
      rooms[b.code] = { code: b.code, name: b.name, host: b.host, players: b.players, locked: b.locked, at: now };
    } else if (op === 'down') {
      delete rooms[b.code];
    }
    // Rooms nobody has touched in 6 hours are long gone.
    for (const [c, r] of Object.entries(rooms)) if (now - r.at > 6 * 3600 * 1000) delete rooms[c];
    if (op !== 'list') await this.state.storage.put('rooms', rooms);
    const list = Object.values(rooms)
      .sort((a, b) => b.at - a.at)
      .slice(0, 100)
      .map(({ at, ...r }) => r);
    return new Response(JSON.stringify({ rooms: list }), { headers: { 'content-type': 'application/json' } });
  }
}
