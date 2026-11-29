// Friends: each player has a friend code (8 letters/digits) and a secret
// key, kept on their phone. One Durable Object per player holds their name,
// friends, friend requests, game invites and push token (Firebase Cloud
// Messaging), so invites arrive as a notification when the app is closed.
//
// POST /p/register {name}                 -> {code, key}
// POST /p/update   {code,key,name?,push?} -> {ok}
// POST /p/state    {code,key}             -> {name, friends, requests, invites}
// POST /p/request  {code,key,to}          -> {ok, friends?}   (ask to be friends)
// POST /p/answer   {code,key,from,yes}    -> {ok}
// POST /p/remove   {code,key,friend}      -> {ok}
// POST /p/invite   {code,key,to,room}     -> {ok, pushed}
// POST /p/dismiss  {code,key,room}        -> {ok}
// POST /p/result   {code,key,won}         -> {wins, played}  (a finished online game)
// GET  /board                             -> {players: [{code,name,wins,played}]}  (top 100)
// POST /p/board    {code,key}             -> the same, for you and your friends

const ALPHABET = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
const INVITE_MINUTES = 30;
const MAX_FRIENDS = 200;

function newCode(n) {
  const b = crypto.getRandomValues(new Uint8Array(n));
  return [...b].map((x) => ALPHABET[x % ALPHABET.length]).join('');
}

function cleanCode(c) {
  const s = String(c || '').toUpperCase().replace(/[^A-Z0-9]/g, '');
  return /^[A-Z2-9]{8}$/.test(s) ? s : null;
}

function cleanName(n) {
  return String(n || '').replace(/[\u0000-\u001f\u007f]/g, '').replace(/\s+/g, ' ').trim().slice(0, 24) || 'Player';
}

function json(data, status = 200) {
  return new Response(JSON.stringify(data), { status, headers: { 'content-type': 'application/json' } });
}

const player = (env, code) => env.PLAYERS.get(env.PLAYERS.idFromName(code));

async function call(env, code, op, body) {
  const res = await player(env, code).fetch('https://player/' + op, { method: 'POST', body: JSON.stringify(body) });
  return { status: res.status, data: await res.json().catch(() => ({})) };
}

const board = (env) => env.BOARD.get(env.BOARD.idFromName('all'));

async function boardCall(env, op, body) {
  const res = await board(env).fetch('https://board/' + op, { method: 'POST', body: JSON.stringify(body) });
  return res.json();
}

/** Routes /p/... and /board requests; null for other paths. */
export async function friendsFetch(request, env, ctx) {
  const url = new URL(request.url);
  if (url.pathname === '/board') return json(await boardCall(env, 'top', {}));
  if (!url.pathname.startsWith('/p/')) return null;
  if (request.method !== 'POST') return json({ error: 'Not found' }, 404);
  const body = await request.json().catch(() => null);
  if (!body || typeof body !== 'object') return json({ error: 'Bad request' }, 400);
  const op = url.pathname.slice(3);

  if (op === 'register') {
    for (let i = 0; i < 5; i++) {
      const code = newCode(8);
      const key = newCode(24);
      const r = await call(env, code, 'create', { key, name: cleanName(body.name) });
      if (r.status === 200) return json({ code, key });
    }
    return json({ error: 'Try again' }, 503);
  }

  const code = cleanCode(body.code);
  if (!code || typeof body.key !== 'string') return json({ error: 'Not signed in' }, 401);
  const me = { code, key: body.key };

  switch (op) {
    case 'update': {
      const r = await call(env, code, 'update', { ...me, name: body.name, push: body.push });
      // A new name shows up in friends' lists too.
      if (r.status === 200 && r.data.renamed) {
        for (const f of r.data.friends) await call(env, f, 'rename', { system: true, friend: code, name: r.data.name });
        await boardCall(env, 'rename', { code, name: r.data.name });
      }
      return json({ ok: r.status === 200 }, r.status);
    }
    case 'state': {
      const r = await call(env, code, 'state', me);
      if (r.status !== 200) return relay(r);
      // Who's online: each open app says it's here (and in which room) when
      // it looks for invites, every 20 seconds; a closed one says it left.
      const room = typeof body.room === 'string' && /^[A-Z2-9]{5}$/.test(body.room.toUpperCase()) ? body.room.toUpperCase() : null;
      const went = await boardCall(env, body.here === false ? 'gone' : 'here', { code, room, open: body.open === true && !!room, playing: body.playing === true });
      const seen = await boardCall(env, 'seen', { codes: r.data.friends.map((f) => f.code) });
      // Just came online (after a while away): friends who aren't in the app
      // get a notification, at most once every two hours for this player.
      if (went && went.announce) {
        const tell = (async () => {
          for (const f of r.data.friends) {
            if (seen.online && seen.online[f.code]) continue;
            const t = await call(env, f.code, 'onlinefor', { system: true });
            if (t.status === 200 && t.data.push) {
              await push(env, t.data.push, r.data.name + ' is online', 'Open Holmstead to play together.', { type: 'online', sender: code });
            }
          }
        })();
        if (ctx) ctx.waitUntil(tell);
        else await tell;
      }
      return json({ ...r.data, online: seen.online || {} });
    }
    case 'dismiss':
      return relay(await call(env, code, 'dismiss', { ...me, room: body.room }));
    case 'testpush': {
      // Sends this phone a notification, to check they arrive.
      const mine = await call(env, code, 'pushtoken', me);
      if (mine.status !== 200) return relay(mine);
      if (!mine.data.push) return json({ ok: false, reason: 'no-token' });
      if (!env.FCM_SERVICE_ACCOUNT) return json({ ok: false, reason: 'no-server-key' });
      // Phones only show notifications while the app is closed, so it is
      // sent after a few seconds, once the player has left Holmstead. The
      // reply goes back straight away: leaving the app cuts the connection.
      const later = (async () => {
        await new Promise((r) => setTimeout(r, 7000));
        await push(env, mine.data.push, 'Holmstead', 'Notifications work! Invites will show up like this.', { type: 'test' });
      })();
      if (ctx) ctx.waitUntil(later);
      else await later;
      return json({ ok: true });
    }
    case 'result': {
      const r = await call(env, code, 'result', { ...me, won: body.won === true });
      if (r.status === 200) await boardCall(env, 'set', { code, name: r.data.name, wins: r.data.wins, played: r.data.played });
      return relay(r);
    }
    case 'board': {
      const mine = await call(env, code, 'whoami', me);
      if (mine.status !== 200) return relay(mine);
      return json(await boardCall(env, 'some', { codes: [code, ...mine.data.friends] }));
    }
    case 'remove': {
      const friend = cleanCode(body.friend);
      if (!friend) return json({ error: 'Bad friend code' }, 400);
      const r = await call(env, code, 'unfriend', { ...me, friend });
      if (r.status === 200) await call(env, friend, 'unfriend', { system: true, friend: code });
      return relay(r);
    }
    case 'request': {
      const to = cleanCode(body.to);
      if (!to) return json({ error: 'That friend code is not right: it is 8 letters and digits.' }, 400);
      if (to === code) return json({ error: "That's your own code." }, 400);
      const mine = await call(env, code, 'whoami', me);
      if (mine.status !== 200) return relay(mine);
      const r = await call(env, to, 'incoming', { system: true, from: code, name: mine.data.name });
      if (r.status !== 200) return relay(r);
      // They had already asked us: friends straight away.
      if (r.data.friends) await call(env, code, 'befriend', { system: true, friend: to, name: r.data.name });
      else await call(env, code, 'outgoing', { system: true, to, name: r.data.name });
      if (!r.data.friends) await push(env, r.data.push, mine.data.name + ' wants to be your friend', 'Open Holmstead to accept.', { type: 'friend', sender: code });
      return json({ ok: true, friends: !!r.data.friends, name: r.data.name });
    }
    case 'answer': {
      const from = cleanCode(body.from);
      if (!from) return json({ error: 'Bad friend code' }, 400);
      const r = await call(env, code, 'answer', { ...me, from, yes: !!body.yes });
      if (r.status !== 200) return relay(r);
      if (body.yes) await call(env, from, 'befriend', { system: true, friend: code, name: r.data.name });
      else await call(env, from, 'unfriend', { system: true, friend: code });
      return json({ ok: true });
    }
    case 'invite': {
      const to = cleanCode(body.to);
      const room = String(body.room || '').toUpperCase();
      if (!to || !/^[A-Z2-9]{5}$/.test(room)) return json({ error: 'Bad invite' }, 400);
      const mine = await call(env, code, 'whoami', me);
      if (mine.status !== 200) return relay(mine);
      if (!mine.data.friends.includes(to)) return json({ error: 'You can only invite friends.' }, 403);
      const r = await call(env, to, 'invited', { system: true, from: code, name: mine.data.name, room });
      if (r.status !== 200) return relay(r);
      const pushed = await push(env, r.data.push, mine.data.name + ' invites you to play', 'Tap to join their Holmstead game.', {
        type: 'invite',
        room,
        sender: mine.data.name,
      });
      return json({ ok: true, pushed });
    }
  }
  return json({ error: 'Not found' }, 404);
}

/** Sends player [code] a notification, if they let Holmstead notify them. */
export async function notifyCode(env, code, title, body, data) {
  try {
    const r = await call(env, code, 'tokenfor', { system: true });
    if (r.status !== 200 || !r.data.push) return false;
    return await push(env, r.data.push, title, body, data);
  } catch {
    return false;
  }
}

/** The friend code, if [key] really is that player's secret key. */
export async function verifyFriend(env, code, key) {
  const c = cleanCode(code);
  if (!c || typeof key !== 'string') return null;
  try {
    const r = await call(env, c, 'whoami', { code: c, key });
    return r.status === 200 ? c : null;
  } catch {
    return null;
  }
}

function relay(r) {
  return json(r.data, r.status);
}

// --- Push notifications (Firebase Cloud Messaging) ---------------------------

function b64url(bytes) {
  return btoa(String.fromCharCode(...new Uint8Array(bytes))).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

let cachedToken = null;

async function fcmAccess(env) {
  if (cachedToken && cachedToken.until > Date.now()) return cachedToken;
  const sa = JSON.parse(env.FCM_SERVICE_ACCOUNT);
  const now = Math.floor(Date.now() / 1000);
  const enc = new TextEncoder();
  const head = b64url(enc.encode(JSON.stringify({ alg: 'RS256', typ: 'JWT' })));
  const claims = b64url(enc.encode(JSON.stringify({
    iss: sa.client_email,
    scope: 'https://www.googleapis.com/auth/firebase.messaging',
    aud: 'https://oauth2.googleapis.com/token',
    iat: now,
    exp: now + 3000,
  })));
  const pem = sa.private_key.replace(/-----[^-]+-----/g, '').replace(/\s+/g, '');
  const der = Uint8Array.from(atob(pem), (c) => c.charCodeAt(0));
  const key = await crypto.subtle.importKey('pkcs8', der, { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' }, false, ['sign']);
  const sig = await crypto.subtle.sign('RSASSA-PKCS1-v1_5', key, enc.encode(head + '.' + claims));
  const res = await fetch('https://oauth2.googleapis.com/token', {
    method: 'POST',
    headers: { 'content-type': 'application/x-www-form-urlencoded' },
    body: 'grant_type=urn%3Aietf%3Aparams%3Aoauth%3Agrant-type%3Ajwt-bearer&assertion=' + head + '.' + claims + '.' + b64url(sig),
  });
  const j = await res.json();
  if (!j.access_token) throw new Error('FCM sign-in failed');
  cachedToken = { token: j.access_token, project: sa.project_id, until: Date.now() + 45 * 60 * 1000 };
  return cachedToken;
}

/** Sends a notification to a phone's push token. False if push is off. */
async function push(env, token, title, body, data) {
  if (!token || !env.FCM_SERVICE_ACCOUNT) return false;
  try {
    const { token: access, project } = await fcmAccess(env);
    const res = await fetch('https://fcm.googleapis.com/v1/projects/' + project + '/messages:send', {
      method: 'POST',
      headers: { authorization: 'Bearer ' + access, 'content-type': 'application/json' },
      body: JSON.stringify({
        message: {
          token,
          notification: { title, body },
          data,
          android: { priority: 'high', notification: { channel_id: 'invites', tag: data.room || data.sender || 'holmstead', default_sound: true } },
        },
      }),
    });
    return res.ok;
  } catch {
    return false;
  }
}

// --- One player --------------------------------------------------------------

export class Player {
  constructor(state, env) {
    this.state = state;
    this.env = env;
  }

  async load() {
    return (await this.state.storage.get('p')) || null;
  }

  async save(p) {
    await this.state.storage.put('p', p);
  }

  async fetch(request) {
    const op = new URL(request.url).pathname.slice(1);
    const b = await request.json();
    let p = await this.load();

    if (op === 'create') {
      if (p) return json({ error: 'taken' }, 409);
      await this.save({ key: b.key, name: b.name, push: null, friends: {}, requests: {}, sent: {}, invites: [] });
      return json({ ok: true });
    }
    if (!p) return json({ error: 'No player with that code.' }, 404);

    // Only the worker can reach this object. It marks calls it makes on
    // behalf of another player as system calls (players' own bodies are
    // never passed through with that flag); the player's own calls carry
    // their key.
    const system = b.system === true;
    const owner = b.key === p.key;
    const now = Date.now();
    p.invites = p.invites.filter((i) => now - i.at < INVITE_MINUTES * 60 * 1000);

    if (['update', 'state', 'whoami', 'dismiss', 'answer', 'result', 'pushtoken'].includes(op) || (op === 'unfriend' && !system)) {
      if (!owner) return json({ error: 'Not signed in' }, 401);
    } else if (!system) {
      return json({ error: 'Not allowed' }, 403);
    }

    switch (op) {
      case 'update': {
        const before = p.name;
        if (b.name !== undefined && b.name !== null) p.name = cleanName(b.name);
        if (b.push !== undefined) p.push = typeof b.push === 'string' && b.push.length < 4096 ? b.push : null;
        if (typeof b.quietOnline === 'boolean') p.quietOnline = b.quietOnline;
        await this.save(p);
        return json({ ok: true, renamed: p.name !== before, name: p.name, friends: Object.keys(p.friends) });
      }
      case 'rename':
        if (p.friends[b.friend] !== undefined) p.friends[b.friend] = cleanName(b.name);
        await this.save(p);
        return json({ ok: true });
      case 'whoami':
        return json({ name: p.name, friends: Object.keys(p.friends) });
      case 'pushtoken':
        return json({ push: p.push || null });
      case 'tokenfor':
        return json({ push: p.push || null });
      case 'onlinefor':
        return json({ push: p.quietOnline ? null : p.push || null });
      case 'result': {
        // One result every few minutes at most: no game is quicker.
        if (p.lastResult && now - p.lastResult < 4 * 60 * 1000) return json({ error: 'Too soon' }, 429);
        p.lastResult = now;
        p.played = (p.played || 0) + 1;
        if (b.won) p.wins = (p.wins || 0) + 1;
        await this.save(p);
        return json({ name: p.name, wins: p.wins || 0, played: p.played });
      }
      case 'state':
        await this.save(p);
        return json({
          name: p.name,
          friends: Object.entries(p.friends).map(([code, name]) => ({ code, name })),
          requests: Object.entries(p.requests).map(([code, name]) => ({ code, name })),
          sent: Object.entries(p.sent).map(([code, name]) => ({ code, name })),
          invites: p.invites,
          push: !!p.push,
        });
      case 'dismiss':
        p.invites = p.invites.filter((i) => i.room !== b.room);
        await this.save(p);
        return json({ ok: true });
      case 'incoming': {
        if (p.friends[b.from]) return json({ ok: true, friends: true, name: p.name, push: null });
        if (p.sent[b.from]) {
          // We had asked them: now we're friends.
          delete p.sent[b.from];
          p.friends[b.from] = cleanName(b.name);
          await this.save(p);
          return json({ ok: true, friends: true, name: p.name });
        }
        if (Object.keys(p.requests).length >= MAX_FRIENDS) return json({ error: 'They have too many requests.' }, 429);
        p.requests[b.from] = cleanName(b.name);
        await this.save(p);
        return json({ ok: true, name: p.name, push: p.push });
      }
      case 'outgoing':
        p.sent[b.to] = cleanName(b.name);
        await this.save(p);
        return json({ ok: true });
      case 'answer': {
        const name = p.requests[b.from];
        if (name === undefined) return json({ error: 'No such request' }, 404);
        delete p.requests[b.from];
        if (b.yes && Object.keys(p.friends).length < MAX_FRIENDS) p.friends[b.from] = name;
        await this.save(p);
        return json({ ok: true, name: p.name });
      }
      case 'befriend':
        delete p.sent[b.friend];
        delete p.requests[b.friend];
        p.friends[b.friend] = cleanName(b.name);
        await this.save(p);
        return json({ ok: true });
      case 'unfriend':
        delete p.friends[b.friend];
        delete p.sent[b.friend];
        delete p.requests[b.friend];
        await this.save(p);
        return json({ ok: true });
      case 'invited':
        if (!p.friends[b.from]) return json({ error: 'You can only invite friends.' }, 403);
        p.invites = [{ from: b.from, name: cleanName(b.name), room: b.room, at: now }, ...p.invites.filter((i) => i.from !== b.from)].slice(0, 20);
        await this.save(p);
        return json({ ok: true, push: p.push });
    }
    return json({ error: 'Not found' }, 404);
  }
}

// --- The ranking: wins in online games ----------------------------------------

export class Board {
  constructor(state) {
    this.state = state;
    // Who's online right now: friend code -> when last seen, and where. Kept
    // in memory only: if this is ever reset, apps fill it again within 20 seconds.
    this.live = new Map();
    // When each player's "is online" was last sent to their friends.
    this.announced = new Map();
  }

  async fetch(request) {
    const op = new URL(request.url).pathname.slice(1);
    const b = await request.json().catch(() => ({}));
    const all = (await this.state.storage.get('b')) || {};
    const row = ([code, r]) => ({ code, name: r.n, wins: r.w, played: r.p });
    const rank = (rows) => rows.sort((x, y) => y.wins - x.wins || x.played - y.played || x.name.localeCompare(y.name));
    const ONLINE_MS = 70 * 1000;
    switch (op) {
      case 'here': {
        const now = Date.now();
        const before = this.live.get(b.code);
        // Back after being away (or gone) for ten minutes or more, and not
        // announced in the last two hours: friends are told.
        const back = !before || now - before.t > 10 * 60 * 1000;
        const announce = back && now - (this.announced.get(b.code) || 0) > 2 * 60 * 60 * 1000;
        if (announce) this.announced.set(b.code, now);
        this.live.set(b.code, { t: now, room: b.room || null, open: !!b.open, playing: !!b.playing });
        if (this.live.size > 5000) {
          for (const [c, v] of this.live) if (now - v.t > ONLINE_MS) this.live.delete(c);
        }
        return json({ ok: true, announce });
      }
      case 'gone':
        this.live.delete(b.code);
        return json({ ok: true });
      case 'seen': {
        const online = {};
        for (const c of b.codes || []) {
          const v = this.live.get(c);
          if (v && Date.now() - v.t < ONLINE_MS) online[c] = { room: v.room, open: v.open, playing: v.playing };
        }
        return json({ online });
      }
      case 'set':
        all[b.code] = { n: b.name, w: b.wins, p: b.played };
        await this.state.storage.put('b', all);
        return json({ ok: true });
      case 'rename':
        if (all[b.code]) {
          all[b.code].n = b.name;
          await this.state.storage.put('b', all);
        }
        return json({ ok: true });
      case 'top':
        return json({ players: rank(Object.entries(all).map(row)).slice(0, 100) });
      case 'some': {
        const codes = new Set(b.codes || []);
        return json({ players: rank(Object.entries(all).filter(([c]) => codes.has(c)).map(row)) });
      }
    }
    return json({ error: 'Not found' }, 404);
  }
}
