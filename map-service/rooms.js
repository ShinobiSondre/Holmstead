// Online play: a relay between one host phone and the phones that join it.
// The host phone runs the game (as over Bluetooth); this only passes messages
// along. One Durable Object per room, named by its join code. WebSockets use
// the hibernation API, so idle rooms cost nothing.
//
// Host:   WebSocket  /host?name=<game name>[&code=XXXXX&key=<secret>]
//         <- {"t":"code","code":"K7P2Q","key":"..."}
//         <- {"t":"join","p":"<peer>"} / {"t":"msg","p":"<peer>","d":"<text>"} / {"t":"leave","p":"<peer>"}
//         -> {"t":"msg","p":"<peer>","d":"<text>"} / {"t":"kick","p":"<peer>"}
// Joiner: GET /room/<code>  -> {"name": "..."} or 404
//         WebSocket  /room/<code>/join   (plain text messages both ways)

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

/** Routes online-play requests; returns null for other paths. */
export async function roomsFetch(request, env) {
  const url = new URL(request.url);
  const room = (code) => env.ROOMS.get(env.ROOMS.idFromName(code));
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
  }

  host() {
    return this.state.getWebSockets('host').find((w) => w.readyState === 1) || null;
  }

  peer(id) {
    return this.state.getWebSockets('p:' + id)[0] || null;
  }

  async fetch(request) {
    const url = new URL(request.url);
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
      await this.state.storage.put({
        key: newKey,
        name: String(url.searchParams.get('name') || 'Holmstead game').slice(0, 40),
        code,
      });
      const pair = new WebSocketPair();
      this.state.acceptWebSocket(pair[1], ['host']);
      pair[1].send(JSON.stringify({ t: 'code', code, key: newKey }));
      return new Response(null, { status: 101, webSocket: pair[0] });
    }

    const join = url.pathname.endsWith('/join');
    if (!join) {
      const host = this.host();
      if (!host) return new Response(JSON.stringify({ error: 'No such game' }), { status: 404 });
      return new Response(JSON.stringify({ name: await this.state.storage.get('name') }), {
        headers: { 'content-type': 'application/json' },
      });
    }
    if (!upgrade) return new Response('Expected a WebSocket', { status: 426 });
    const host = this.host();
    if (!host) return new Response('No such game', { status: 404 });
    if (this.state.getWebSockets('peer').length >= MAX_PLAYERS) return new Response('The game is full', { status: 403 });
    const id = [...crypto.getRandomValues(new Uint8Array(6))].map((b) => b.toString(16).padStart(2, '0')).join('');
    const pair = new WebSocketPair();
    this.state.acceptWebSocket(pair[1], ['peer', 'p:' + id]);
    pair[1].serializeAttachment({ id });
    host.send(JSON.stringify({ t: 'join', p: id }));
    return new Response(null, { status: 101, webSocket: pair[0] });
  }

  async webSocketMessage(ws, message) {
    if (typeof message !== 'string' || message.length > MAX_MESSAGE) return;
    const tags = this.state.getTags(ws);
    if (tags.includes('host')) {
      let m;
      try {
        m = JSON.parse(message);
      } catch {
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
    this.gone(ws);
  }

  async webSocketError(ws) {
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
      return;
    }
    const a = ws.deserializeAttachment();
    const host = this.host();
    if (a && host) host.send(JSON.stringify({ t: 'leave', p: a.id }));
  }

  // No host for 3 minutes: close the room.
  async alarm() {
    if (this.host()) return;
    await this.state.storage.deleteAll();
  }
}
