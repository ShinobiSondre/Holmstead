// Online games kept on the server ("tables"). The server holds the game's
// seed, settings, seats and the ordered list of moves, so nobody's phone has
// to stay open: each player moves when it's their turn, and whoever is
// waiting gets a notification.
//
// The server doesn't know the rules. Every phone has the same game engine
// and starts from the same seed; a phone checks a move against its own copy
// of the game before sending it, together with the move number it expects
// (`n`). The server takes the first move for each number and passes it to
// everyone, so all phones apply the same moves in the same order. A move
// sent for a number that's already taken (someone was quicker) is turned
// away, and that phone gets the whole game again.
//
// Messages are the app's own protocol (see lib/net/protocol.dart):
//   phone -> server: hello, color, settings, want, resync, undo, again, hurry, emote, chat, ph,
//                    away, here, and from the room's creator: addbot, rmbot, go, end
//   server -> phone: lobby, start, did, photo, hurried, emoted, said, err, refuse,
//                    bye, keeper

import { notifyCode, verifyFriend } from './friends.js';

export const TABLE_PROTOCOL = 16;
const MAX_PLAYERS = 6;
const FREE_COLORS = 6;
const ALL_COLORS = 24;
const BOT_NAMES = ['Ada', 'Bjørn', 'Cleo', 'Dag', 'Eira', 'Finn', 'Gro', 'Hugo'];
const HOUR = 3600 * 1000;
const DAY = 24 * HOUR;
const MAX_MESSAGE = 512 * 1024;

function json(data, status = 200) {
  return new Response(JSON.stringify(data), { status, headers: { 'content-type': 'application/json' } });
}

async function sha(text) {
  const d = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(text));
  return [...new Uint8Array(d)].map((b) => b.toString(16).padStart(2, '0')).join('');
}

const clean = (s, max) => String(s || '').replace(/[\u0000-\u001f]/g, '').trim().slice(0, max);
const entryKey = (n) => 'e:' + String(n).padStart(6, '0');

/** One game table, living inside a Room Durable Object. */
export class Table {
  constructor(room) {
    this.room = room;
    this.state = room.state;
    this.env = room.env;
    this.t = null; // meta: everything but the moves
    this.log = null; // the moves, [player, action]
    this.photos = new Map(); // token -> picture (kept in memory only: they can be big)
    this.lastHurry = new Map();
    this.lastChat = new Map();
    this.lastEmote = new Map();
    this.lastPhoto = new Map();
  }

  async load() {
    if (this.t) return;
    this.t = (await this.state.storage.get('meta')) || null;
    const entries = await this.state.storage.list({ prefix: 'e:' });
    this.log = [...entries.entries()].sort((a, b) => (a[0] < b[0] ? -1 : 1)).map(([, v]) => v);
  }

  async save() {
    await this.state.storage.put('meta', this.t);
  }

  // --- Creating -------------------------------------------------------------

  async create(body, code) {
    if ((await this.state.storage.get('mode')) || (await this.state.storage.get('code'))) return json({ error: 'taken' }, 409);
    const pw = typeof body.pw === 'string' ? body.pw : '';
    this.t = {
      code,
      name: clean(body.name, 32) || 'Holmstead game',
      host: clean(body.host, 24),
      pw: pw ? await sha(code + ':' + pw) : '',
      listed: body.listed === true,
      set: body.set && typeof body.set === 'object' ? body.set : {},
      tracker: body.tracker === true,
      owner: typeof body.owner === 'string' ? body.owner : '',
      seats: [],
      started: false,
      seed: 0,
      over: false,
      wait: [],
    };
    this.log = [];
    await this.state.storage.put({ mode: 'table', code });
    await this.save();
    await this.touch();
    return json({ code });
  }

  // --- HTTP and joining -------------------------------------------------------

  async fetch(request, url) {
    await this.load();
    if (!this.t) return json({ error: 'No such game' }, 404);
    const join = url.pathname.endsWith('/join');
    if (!join) {
      const info = { name: this.t.name, locked: !!this.t.pw, started: this.t.started, table: true };
      // A player asking about a game they're in (from another game): is it
      // waiting for them?
      if (request.method === 'POST') {
        let token = '';
        try {
          token = String((JSON.parse(await request.text()) || {}).token || '');
        } catch {}
        const i = token ? this.t.seats.findIndex((s) => s.token === token && !s.bot) : -1;
        info.seated = i >= 0;
        info.over = !!this.t.over;
        info.mine = i >= 0 && this.t.started && !this.t.over && (this.t.wait || []).includes(i);
        info.moves = this.log.length;
        if (i >= 0) {
          // Who is in the game, their points, whose turn: for the cards in
          // the list of your games (with the seed and settings, the phone
          // draws a little picture of the board).
          info.you = i;
          info.names = this.t.seats.map((s) => s.name);
          info.colors = this.t.seats.map((s) => s.color);
          info.pts = this.t.pts || [];
          info.round = this.t.round || 0;
          info.wait = this.t.wait || [];
          info.seed = this.t.seed;
          info.set = this.t.set;
        }
      }
      return json(info);
    }
    if (request.headers.get('Upgrade') !== 'websocket') return new Response('Expected a WebSocket', { status: 426 });
    if (this.t.pw && (await sha(this.t.code + ':' + (url.searchParams.get('pw') || ''))) !== this.t.pw) {
      return new Response('Wrong password', { status: 401 });
    }
    const pair = new WebSocketPair();
    this.state.acceptWebSocket(pair[1], ['tp']);
    pair[1].serializeAttachment({});
    return new Response(null, { status: 101, webSocket: pair[0] });
  }

  // --- Who is who ---------------------------------------------------------------

  sockets() {
    return this.state.getWebSockets('tp').filter((w) => w.readyState === 1);
  }

  att(ws) {
    return ws.deserializeAttachment() || {};
  }

  seatOf(ws) {
    const token = this.att(ws).token;
    return token ? this.t.seats.findIndex((s) => s.token === token && !s.bot) : -1;
  }

  socketsFor(token) {
    return this.sockets().filter((w) => this.att(w).token === token);
  }

  /** Whether the player is looking at the game right now (connected, app open). */
  present(token) {
    return this.socketsFor(token).some((w) => !this.att(w).away);
  }

  send(ws, msg) {
    try {
      ws.send(JSON.stringify(msg));
    } catch {}
  }

  toSeat(i, msg) {
    for (const w of this.socketsFor(this.t.seats[i].token)) this.send(w, msg);
  }

  everyone(msg, except) {
    for (const w of this.sockets()) if (w !== except && this.att(w).token) this.send(w, msg);
  }

  // --- What the phones are told ---------------------------------------------------

  botSeats() {
    return this.t.seats.map((s, i) => (s.bot ? i : -1)).filter((i) => i >= 0);
  }

  lobbyFor(i) {
    return {
      t: 'lobby',
      names: this.t.seats.map((s) => s.name),
      you: i,
      colors: this.t.seats.map((s) => s.color),
      set: this.t.set,
      bots: this.botSeats(),
      owner: this.t.seats.findIndex((s) => s.token === this.t.owner),
    };
  }

  startFor(i) {
    return {
      chat: this.t.chat || [],
      t: 'start',
      seed: this.t.seed,
      set: this.t.set,
      names: this.t.seats.map((s) => s.name),
      colors: this.t.seats.map((s) => s.color),
      you: i,
      tracker: this.t.tracker,
      log: this.log,
      bots: this.botSeats(),
    };
  }

  tellLobby() {
    this.t.seats.forEach((s, i) => !s.bot && this.toSeat(i, this.lobbyFor(i)));
  }

  tellStart() {
    this.t.seats.forEach((s, i) => !s.bot && this.toSeat(i, this.startFor(i)));
  }

  /** One phone runs the computer players: the first player who is here. */
  tellKeeper() {
    const humans = this.t.seats.filter((s) => !s.bot);
    const keeper =
      humans.find((s) => this.present(s.token))?.token ?? humans.find((s) => this.socketsFor(s.token).length)?.token ?? null;
    for (const w of this.sockets()) {
      const a = this.att(w);
      if (!a.token) continue;
      const on = a.token === keeper;
      if (a.keeper !== on) {
        w.serializeAttachment({ ...a, keeper: on });
        this.send(w, { t: 'keeper', on });
      }
    }
  }

  // --- Messages ---------------------------------------------------------------------

  async message(ws, text) {
    if (typeof text !== 'string' || text.length > MAX_MESSAGE) return;
    let m;
    try {
      m = JSON.parse(text);
    } catch {
      return;
    }
    if (!m || typeof m !== 'object') return;
    await this.load();
    if (!this.t) return;
    if (m.t === 'hello') return this.hello(ws, m);
    const i = this.seatOf(ws);
    if (i < 0) return;
    const me = this.t.seats[i];
    const owner = me.token === this.t.owner;
    switch (m.t) {
      case 'color': {
        const c = Number(m.c);
        if (this.t.started || !Number.isInteger(c) || c < 0 || c >= ALL_COLORS) return;
        if (this.t.seats.some((s, j) => j !== i && s.color === c)) return;
        me.color = c;
        await this.save();
        return this.tellLobby();
      }
      case 'settings': {
        // The room's creator changes the rules before the game starts.
        if (!owner || this.t.started || !m.set || typeof m.set !== 'object' || Array.isArray(m.set)) return;
        if (JSON.stringify(m.set).length > 20000) return;
        this.t.set = m.set;
        await this.save();
        await this.touch();
        return this.tellLobby();
      }
      case 'addbot': {
        if (!owner || this.t.started || this.t.seats.length >= MAX_PLAYERS) return;
        const used = new Set(this.t.seats.map((s) => s.name));
        const name = BOT_NAMES.find((n) => !used.has(n)) || 'Bot ' + this.t.seats.length;
        this.t.seats.push({ name, token: 'bot', color: this.freeColor(), bot: true });
        await this.save();
        await this.touch();
        return this.tellLobby();
      }
      case 'rmbot': {
        const j = Number(m.i);
        if (!owner || this.t.started || !this.t.seats[j]?.bot) return;
        this.t.seats.splice(j, 1);
        await this.save();
        return this.tellLobby();
      }
      case 'go': {
        if (!owner || this.t.started) return;
        // Players who left the lobby don't get a seat.
        this.t.seats = this.t.seats.filter((s) => s.bot || s.token === this.t.owner || this.socketsFor(s.token).length);
        if (this.t.seats.length < 2) return;
        this.t.started = true;
        this.t.seed = this.newSeed();
        this.t.over = false;
        this.t.wait = [];
        await this.clearLog();
        await this.save();
        await this.touch();
        this.tellStart();
        this.tellKeeper();
        return this.room.announce();
      }
      case 'want':
        return this.want(i, m);
      case 'resync':
        if (this.t.started) this.toSeat(i, this.startFor(i));
        return;
      case 'undo': {
        if (!this.t.started || Number(m.n) !== this.log.length) return;
        const last = this.log[this.log.length - 1];
        if (!last || last[0] !== i) return;
        this.log.pop();
        await this.state.storage.delete(entryKey(this.log.length));
        this.t.over = false;
        await this.save();
        await this.touch();
        return this.tellStart();
      }
      case 'again': {
        if (!this.t.started || !this.t.over) return;
        // The room's creator can choose another kind of game for the next round.
        if (owner && m.set && typeof m.set === 'object' && JSON.stringify(m.set).length < 20000) this.t.set = m.set;
        this.t.seed = this.newSeed();
        this.t.over = false;
        this.t.wait = [];
        await this.clearLog();
        await this.save();
        await this.touch();
        return this.tellStart();
      }
      case 'hurry': {
        if (!this.t.started || this.t.over) return;
        // Who to hurry: who the sender's phone sees the game waiting for (the
        // server only learns that after a move, so not at the start, after an
        // undo or a rematch), else who the last move said.
        const human = (w) => Number.isInteger(w) && w !== i && w >= 0 && w < this.t.seats.length && !this.t.seats[w].bot;
        const said = Array.isArray(m.w) ? m.w.filter(human) : [];
        const to = said.length ? said[0] : this.t.wait.find(human);
        if (to === undefined) return;
        const now = Date.now();
        // A little under the app's own 15 seconds, so a hurry it allows is never dropped.
        if (now - (this.lastHurry.get(i) || 0) < 12000) return;
        this.lastHurry.set(i, now);
        this.everyone({ t: 'hurried', from: i, to });
        const them = this.t.seats[to];
        if (!this.present(them.token) && them.fc) {
          await notifyCode(this.env, them.fc, me.name + ' says hurry up!', 'It is your turn in ' + this.t.name + '.', {
            type: 'turn',
            room: this.t.code,
          });
        }
        return;
      }
      case 'emote': {
        const e = Number(m.e);
        const now = Date.now();
        if (!Number.isInteger(e) || now - (this.lastEmote.get(i) || 0) < 900) return;
        this.lastEmote.set(i, now);
        return this.everyone({ t: 'emoted', from: i, e });
      }
      case 'ph': {
        // A new picture (with a new house style) during the game.
        if (typeof m.ph !== 'string' || m.ph.length >= MAX_MESSAGE) return;
        const last = this.lastPhoto.get(me.token) || 0;
        if (Date.now() - last < 1500) return;
        this.lastPhoto.set(me.token, Date.now());
        this.photos.set(me.token, m.ph);
        this.everyone({ t: 'photo', name: me.name, ph: m.ph }, ws);
        return;
      }
      case 'chat': {
        // The game's chat: passed on to everyone, kept for a while for whoever
        // comes back to the game.
        const text = String(m.m || '').replace(/[\u0000-\u001f]/g, ' ').trim().slice(0, 200);
        const now = Date.now();
        if (!text || !this.t.started || now - (this.lastChat.get(i) || 0) < 400) return;
        this.lastChat.set(i, now);
        this.t.chat = [...(this.t.chat || []), [i, text]].slice(-60);
        await this.save();
        this.everyone({ t: 'said', from: i, m: text });
        // Players who aren't looking get it as a notification.
        for (let w = 0; w < this.t.seats.length; w++) {
          const s = this.t.seats[w];
          if (w === i || s.bot || !s.fc || this.present(s.token)) continue;
          const shown = text.startsWith('gif:') ? 'Sent a GIF' : text;
          await notifyCode(this.env, s.fc, me.name + ' in ' + this.t.name, shown, { type: 'turn', room: this.t.code });
        }
        return;
      }
      case 'away':
      case 'here': {
        ws.serializeAttachment({ ...this.att(ws), away: m.t === 'away' });
        return this.tellKeeper();
      }
      case 'end': {
        if (!owner) return;
        this.everyone({ t: 'bye', p: false });
        for (const w of this.sockets()) w.close(4004, 'The game was ended');
        await this.room.announceDown(this.t.code);
        await this.state.storage.deleteAll();
        this.t = null;
        this.log = [];
        return;
      }
    }
  }

  async hello(ws, m) {
    if (m.v !== TABLE_PROTOCOL) {
      return this.send(ws, { t: 'refuse', m: 'The other phone has a different version of Holmstead. Install the same version on both.' });
    }
    const token = typeof m.token === 'string' ? m.token.slice(0, 80) : '';
    if (!token || token === 'bot') return;
    let i = this.t.seats.findIndex((s) => s.token === token && !s.bot);
    if (i < 0) {
      // A phone that lost its player ID (a reinstall, lost storage) gets its
      // seat back by name, if that seat is empty right now.
      const name = clean(m.name, 24).toLowerCase();
      const empty = this.t.seats.map((s, j) => j).filter((j) => {
        const s = this.t.seats[j];
        return !s.bot && s.name.toLowerCase() === name && !this.socketsFor(s.token).length;
      });
      if (name && empty.length === 1) {
        i = empty[0];
        const old = this.t.seats[i].token;
        this.t.seats[i].token = token;
        if (this.t.owner === old) this.t.owner = token;
        const ph = this.photos.get(old);
        if (ph) this.photos.set(token, ph);
      }
    }
    if (i < 0) {
      if (this.t.started) return this.send(ws, { t: 'refuse', m: 'That game has already started.' });
      if (this.t.seats.length >= MAX_PLAYERS) return this.send(ws, { t: 'refuse', m: 'That game is full.' });
      this.t.seats.push({ name: this.uniqueName(clean(m.name, 24)), token, color: this.freeColor(), bot: false });
      i = this.t.seats.length - 1;
    }
    ws.serializeAttachment({ token, away: false });
    const seat = this.t.seats[i];
    // Who to notify when it's this player's turn: their friend code, if it's theirs.
    if (m.fc && m.fk) {
      const fc = await verifyFriend(this.env, m.fc, m.fk);
      if (fc) seat.fc = fc;
    }
    await this.save();
    await this.touch();
    // Pictures: everyone else's to this phone, this one to everyone else.
    if (typeof m.ph === 'string' && m.ph.length < MAX_MESSAGE) this.photos.set(token, m.ph);
    for (const s of this.t.seats) {
      const ph = this.photos.get(s.token);
      if (!s.bot && s.token !== token && ph) this.send(ws, { t: 'photo', name: s.name, ph });
    }
    const mine = this.photos.get(token);
    if (mine) this.everyone({ t: 'photo', name: seat.name, ph: mine }, ws);
    if (this.t.started) this.send(ws, this.startFor(i));
    else this.tellLobby();
    this.tellKeeper();
    await this.room.announce();
  }

  async want(i, m) {
    if (!this.t.started || !m.a || typeof m.a !== 'object') return;
    const p = Number.isInteger(m.p) ? m.p : i;
    const player = this.t.seats[p];
    // Your own moves, and the computer players' (any phone may run them).
    if (!player || (p !== i && !player.bot)) return;
    if (Number(m.n) !== this.log.length) {
      // Someone moved first: this phone was behind. Bots just try again.
      if (p === i) {
        this.toSeat(i, { t: 'err', m: 'Someone else moved first. Have a look and try again.' });
        this.toSeat(i, this.startFor(i));
      }
      return;
    }
    const n = this.log.length;
    const entry = [p, m.a];
    this.log.push(entry);
    await this.state.storage.put(entryKey(n), entry);
    this.everyone({ t: 'did', n, a: entry, h: typeof m.h === 'string' ? m.h : '' });
    this.t.over = m.o === true;
    const wait = Array.isArray(m.w) ? m.w.filter((x) => Number.isInteger(x) && x >= 0 && x < this.t.seats.length) : [];
    const before = new Set(this.t.wait);
    this.t.wait = wait;
    // Points and round, for players looking at the list of their games.
    if (Array.isArray(m.v)) this.t.pts = m.v.slice(0, this.t.seats.length).map((v) => (Number.isInteger(v) ? v : 0));
    if (Number.isInteger(m.r)) this.t.round = m.r;
    await this.save();
    await this.touch();
    // Tell whoever's turn it now is, if they aren't looking.
    for (const w of wait) {
      const s = this.t.seats[w];
      if (before.has(w) || w === p || s.bot || !s.fc || this.present(s.token)) continue;
      await notifyCode(this.env, s.fc, 'Your turn in ' + this.t.name, this.t.seats[p].name + ' is waiting for you.', {
        type: 'turn',
        room: this.t.code,
      });
    }
  }

  async closed(ws) {
    await this.load();
    if (!this.t) return;
    const token = this.att(ws).token;
    // Leaving the lobby gives up the seat (the room's creator keeps theirs).
    if (!this.t.started && token && token !== this.t.owner && !this.socketsFor(token).some((w) => w !== ws)) {
      const i = this.t.seats.findIndex((s) => s.token === token && !s.bot);
      if (i >= 0) {
        this.t.seats.splice(i, 1);
        await this.save();
        this.tellLobby();
      }
    }
    this.tellKeeper();
    await this.room.announce();
  }

  // --- Upkeep -------------------------------------------------------------------------

  freeColor() {
    for (let c = 0; c < FREE_COLORS; c++) if (!this.t.seats.some((s) => s.color === c)) return c;
    for (let c = FREE_COLORS; c < ALL_COLORS; c++) if (!this.t.seats.some((s) => s.color === c)) return c;
    return 0;
  }

  uniqueName(name) {
    const base = name || 'Player ' + (this.t.seats.length + 1);
    let n = base;
    for (let k = 2; this.t.seats.some((s) => s.name === n); k++) n = base + ' ' + k;
    return n;
  }

  newSeed() {
    return crypto.getRandomValues(new Uint32Array(1))[0] & 0x7fffffff;
  }

  async clearLog() {
    const keys = [...(await this.state.storage.list({ prefix: 'e:' })).keys()];
    for (let k = 0; k < keys.length; k += 128) await this.state.storage.delete(keys.slice(k, k + 128));
    this.log = [];
  }

  /** A game nobody has touched for two weeks (a lobby: a day) is cleared away. */
  async touch() {
    await this.state.storage.setAlarm(Date.now() + (this.t?.started ? 14 * DAY : DAY));
  }

  async alarm() {
    await this.load();
    if (this.t && this.sockets().length) return this.touch();
    if (this.t) await this.room.announceDown(this.t.code);
    await this.state.storage.deleteAll();
    this.t = null;
    this.log = [];
  }

  /** What the public Rooms list shows, or null to leave it off. */
  listing() {
    if (!this.t || !this.t.listed || this.t.started) return null;
    if (!this.sockets().some((w) => this.att(w).token)) return null;
    return { code: this.t.code, name: this.t.name, host: this.t.host, players: this.t.seats.length, locked: !!this.t.pw };
  }
}
