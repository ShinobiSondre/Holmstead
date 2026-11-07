var __defProp = Object.defineProperty;
var __name = (target, value) => __defProp(target, "name", { value, configurable: true });

// rooms.js
var ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789";
var MAX_PLAYERS = 8;
var MAX_MESSAGE = 512 * 1024;
function code5() {
  const b = crypto.getRandomValues(new Uint8Array(5));
  return [...b].map((x) => ALPHABET[x % ALPHABET.length]).join("");
}
__name(code5, "code5");
function normalize(code) {
  const c = String(code || "").toUpperCase().replace(/[^A-Z0-9]/g, "");
  return /^[A-Z2-9]{5}$/.test(c) ? c : null;
}
__name(normalize, "normalize");
async function roomsFetch(request, env) {
  const url = new URL(request.url);
  const room = /* @__PURE__ */ __name((code) => env.ROOMS.get(env.ROOMS.idFromName(code)), "room");
  if (url.pathname === "/host") {
    if (request.headers.get("Upgrade") !== "websocket") return new Response("Expected a WebSocket", { status: 426 });
    const again = normalize(url.searchParams.get("code"));
    if (again) return room(again).fetch(request);
    for (let i = 0; i < 6; i++) {
      const code = code5();
      const u = new URL(request.url);
      u.searchParams.set("code", code);
      const res = await room(code).fetch(new Request(u, request));
      if (res.status !== 409) return res;
    }
    return new Response("No free room code", { status: 503 });
  }
  const m = url.pathname.match(/^\/room\/([A-Za-z0-9]+)(\/join)?$/);
  if (m) {
    const code = normalize(m[1]);
    if (!code) return new Response(JSON.stringify({ error: "No such game" }), { status: 404 });
    return room(code).fetch(request);
  }
  return null;
}
__name(roomsFetch, "roomsFetch");
var Room = class {
  static {
    __name(this, "Room");
  }
  constructor(state, env) {
    this.state = state;
    this.env = env;
  }
  host() {
    return this.state.getWebSockets("host").find((w) => w.readyState === 1) || null;
  }
  peer(id) {
    return this.state.getWebSockets("p:" + id)[0] || null;
  }
  async fetch(request) {
    const url = new URL(request.url);
    const upgrade = request.headers.get("Upgrade") === "websocket";
    if (url.pathname === "/host") {
      if (!upgrade) return new Response("Expected a WebSocket", { status: 426 });
      const code = normalize(url.searchParams.get("code"));
      const key = url.searchParams.get("key") || "";
      const savedKey = await this.state.storage.get("key");
      const existing = this.host();
      if (savedKey && key !== savedKey) return new Response("Room taken", { status: 409 });
      if (!savedKey && existing) return new Response("Room taken", { status: 409 });
      if (existing) existing.close(4001, "Replaced");
      const newKey = savedKey || [...crypto.getRandomValues(new Uint8Array(16))].map((b) => b.toString(16).padStart(2, "0")).join("");
      await this.state.storage.put({
        key: newKey,
        name: String(url.searchParams.get("name") || "Holmstead game").slice(0, 40),
        code
      });
      const pair2 = new WebSocketPair();
      this.state.acceptWebSocket(pair2[1], ["host"]);
      pair2[1].send(JSON.stringify({ t: "code", code, key: newKey }));
      return new Response(null, { status: 101, webSocket: pair2[0] });
    }
    const join = url.pathname.endsWith("/join");
    if (!join) {
      const host2 = this.host();
      if (!host2) return new Response(JSON.stringify({ error: "No such game" }), { status: 404 });
      return new Response(JSON.stringify({ name: await this.state.storage.get("name") }), {
        headers: { "content-type": "application/json" }
      });
    }
    if (!upgrade) return new Response("Expected a WebSocket", { status: 426 });
    const host = this.host();
    if (!host) return new Response("No such game", { status: 404 });
    if (this.state.getWebSockets("peer").length >= MAX_PLAYERS) return new Response("The game is full", { status: 403 });
    const id = [...crypto.getRandomValues(new Uint8Array(6))].map((b) => b.toString(16).padStart(2, "0")).join("");
    const pair = new WebSocketPair();
    this.state.acceptWebSocket(pair[1], ["peer", "p:" + id]);
    pair[1].serializeAttachment({ id });
    host.send(JSON.stringify({ t: "join", p: id }));
    return new Response(null, { status: 101, webSocket: pair[0] });
  }
  async webSocketMessage(ws, message) {
    if (typeof message !== "string" || message.length > MAX_MESSAGE) return;
    const tags = this.state.getTags(ws);
    if (tags.includes("host")) {
      let m;
      try {
        m = JSON.parse(message);
      } catch {
        return;
      }
      const to = m && typeof m.p === "string" ? this.peer(m.p) : null;
      if (!to) return;
      if (m.t === "msg" && typeof m.d === "string") to.send(m.d);
      if (m.t === "kick") to.close(4002, "Removed by the host");
      return;
    }
    const a = ws.deserializeAttachment();
    const host = this.host();
    if (a && host) host.send(JSON.stringify({ t: "msg", p: a.id, d: message }));
  }
  async webSocketClose(ws) {
    this.gone(ws);
  }
  async webSocketError(ws) {
    this.gone(ws);
  }
  gone(ws) {
    const tags = this.state.getTags(ws);
    if (tags.includes("host")) {
      if (this.host()) return;
      for (const p of this.state.getWebSockets("peer")) p.close(4003, "The host is reconnecting");
      this.state.storage.setAlarm(Date.now() + 3 * 60 * 1e3);
      return;
    }
    const a = ws.deserializeAttachment();
    const host = this.host();
    if (a && host) host.send(JSON.stringify({ t: "leave", p: a.id }));
  }
  // No host for 3 minutes: close the room.
  async alarm() {
    if (this.host()) return;
    await this.state.storage.deleteAll();
  }
};

// worker.js
var MAX_TILES = 120;
var MAX_MAPS_PER_BUYER = 25;
var worker_default = {
  async fetch(request, env) {
    const url = new URL(request.url);
    try {
      if (request.method === "GET" && url.pathname === "/") return json({ ok: true, service: "holmstead" });
      const online = await roomsFetch(request, env);
      if (online) return online;
      if (request.method !== "POST") return json({ error: "Not found" }, 404);
      const body = await request.json().catch(() => null);
      if (!body || typeof body !== "object") return json({ error: "Bad request" }, 400);
      if (url.pathname === "/upload") return await upload(body, env);
      if (url.pathname === "/report") return await report(body, env);
      return json({ error: "Not found" }, 404);
    } catch (e) {
      return json({ error: String(e && e.message ? e.message : e) }, 500);
    }
  }
};
function json(data, status = 200) {
  return new Response(JSON.stringify(data), { status, headers: { "content-type": "application/json" } });
}
__name(json, "json");
function cleanText(s, max) {
  if (typeof s !== "string") return "";
  return s.replace(/[\u0000-\u001f\u007f]/g, "").replace(/https?:\/\/\S+/gi, "").replace(/\s+/g, " ").trim().slice(0, max);
}
__name(cleanText, "cleanText");
function checkMap(m) {
  if (!m || typeof m !== "object") throw new Error("No map");
  const id = String(m.id || "");
  if (!/^[a-z0-9]{4,40}$/.test(id)) throw new Error("Bad map id");
  const name = cleanText(m.name, 40);
  if (!name) throw new Error("The map needs a name");
  const by = cleanText(m.by || "", 24);
  const tiles = m.t;
  if (!Array.isArray(tiles) || tiles.length === 0 || tiles.length > MAX_TILES) throw new Error("Wrong number of tiles");
  const seen = /* @__PURE__ */ new Set();
  const clean = [];
  const kinds = /* @__PURE__ */ new Set();
  let land = 0;
  for (const t of tiles) {
    if (!Array.isArray(t) || t.length < 3) throw new Error("Bad tile");
    const [q, r, terrain, n = 0] = t.map(Number);
    if (![q, r, terrain, n].every(Number.isInteger)) throw new Error("Bad tile");
    if (q < -30 || q > 60 || r < -30 || r > 60) throw new Error("Tile out of range");
    if (terrain < 0 || terrain > 7) throw new Error("Unknown terrain");
    if (!(n === 0 || n >= 2 && n <= 12 && n !== 7)) throw new Error("Bad number");
    const key = q + "," + r;
    if (seen.has(key)) throw new Error("Two tiles share a spot");
    seen.add(key);
    if (terrain !== 6) {
      land++;
      kinds.add(terrain);
    }
    clean.push([q, r, terrain, n]);
  }
  if (land < 7) throw new Error("A map needs at least 7 land tiles");
  for (const k of [0, 1, 2, 3, 4]) if (!kinds.has(k)) throw new Error("Every resource needs a tile");
  return { id, name, by, v: 1, t: clean, land };
}
__name(checkMap, "checkMap");
function b64url(bytes) {
  let s = btoa(String.fromCharCode(...new Uint8Array(bytes)));
  return s.replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}
__name(b64url, "b64url");
async function googleToken(env) {
  const sa = JSON.parse(env.GOOGLE_SERVICE_ACCOUNT);
  const now = Math.floor(Date.now() / 1e3);
  const enc = new TextEncoder();
  const header = b64url(enc.encode(JSON.stringify({ alg: "RS256", typ: "JWT" })));
  const claims = b64url(enc.encode(JSON.stringify({
    iss: sa.client_email,
    scope: "https://www.googleapis.com/auth/androidpublisher",
    aud: "https://oauth2.googleapis.com/token",
    iat: now,
    exp: now + 3e3
  })));
  const pem = sa.private_key.replace(/-----[^-]+-----/g, "").replace(/\s+/g, "");
  const der = Uint8Array.from(atob(pem), (c) => c.charCodeAt(0));
  const key = await crypto.subtle.importKey("pkcs8", der, { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" }, false, ["sign"]);
  const sig = await crypto.subtle.sign("RSASSA-PKCS1-v1_5", key, enc.encode(header + "." + claims));
  const res = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "content-type": "application/x-www-form-urlencoded" },
    body: "grant_type=urn%3Aietf%3Aparams%3Aoauth%3Agrant-type%3Ajwt-bearer&assertion=" + header + "." + claims + "." + b64url(sig)
  });
  const j = await res.json();
  if (!j.access_token) throw new Error("Could not sign in to Google Play");
  return j.access_token;
}
__name(googleToken, "googleToken");
async function checkPurchase(token, platform, env) {
  if (platform !== "android") throw new Error("Sharing maps works from Android for now");
  if (typeof token !== "string" || token.length < 10 || token.length > 4e3) throw new Error("No purchase");
  const access = await googleToken(env);
  const u = "https://androidpublisher.googleapis.com/androidpublisher/v3/applications/" + encodeURIComponent(env.PACKAGE_NAME) + "/purchases/products/" + encodeURIComponent(env.PRODUCT_ID) + "/tokens/" + encodeURIComponent(token);
  const res = await fetch(u, { headers: { authorization: "Bearer " + access } });
  if (res.status !== 200) throw new Error("Holmstead Plus purchase not found");
  const p = await res.json();
  if (p.purchaseState !== 0) throw new Error("Holmstead Plus is not paid for");
}
__name(checkPurchase, "checkPurchase");
async function sha256Hex(s) {
  const d = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(s));
  return [...new Uint8Array(d)].map((b) => b.toString(16).padStart(2, "0")).join("");
}
__name(sha256Hex, "sha256Hex");
async function gh(env, path, init = {}) {
  const res = await fetch("https://api.github.com/repos/" + env.MAPS_REPO + path, {
    ...init,
    headers: {
      authorization: "Bearer " + env.GITHUB_TOKEN,
      accept: "application/vnd.github+json",
      "user-agent": "holmstead-map-service",
      ...init.headers || {}
    }
  });
  return res;
}
__name(gh, "gh");
function toB64(text) {
  const bytes = new TextEncoder().encode(text);
  let s = "";
  for (const b of bytes) s += String.fromCharCode(b);
  return btoa(s);
}
__name(toB64, "toB64");
function fromB64(b64) {
  const bin = atob(b64.replace(/\n/g, ""));
  return new TextDecoder().decode(Uint8Array.from(bin, (c) => c.charCodeAt(0)));
}
__name(fromB64, "fromB64");
async function getFile(env, path) {
  const res = await gh(env, "/contents/" + path);
  if (res.status === 404) return { sha: void 0, text: null };
  if (!res.ok) throw new Error("GitHub: " + res.status);
  const j = await res.json();
  return { sha: j.sha, text: fromB64(j.content) };
}
__name(getFile, "getFile");
async function putFile(env, path, text, sha, message) {
  const res = await gh(env, "/contents/" + path, {
    method: "PUT",
    body: JSON.stringify({ message, content: toB64(text), ...sha ? { sha } : {} })
  });
  if (!res.ok) throw new Error("GitHub: " + res.status);
}
__name(putFile, "putFile");
async function upload(body, env) {
  const map = checkMap(body.map);
  await checkPurchase(body.token, body.platform, env);
  const owner = (await sha256Hex(String(body.token))).slice(0, 16);
  for (let attempt = 0; attempt < 2; attempt++) {
    const idx = await getFile(env, "index.json");
    const index = idx.text ? JSON.parse(idx.text) : { maps: [] };
    const existing = index.maps.find((m) => m.id === map.id);
    if (existing && existing.owner !== owner) return json({ error: "That map belongs to someone else" }, 403);
    if (!existing && index.maps.filter((m) => m.owner === owner).length >= MAX_MAPS_PER_BUYER) {
      return json({ error: "You have shared the most maps you can (" + MAX_MAPS_PER_BUYER + ")" }, 403);
    }
    const file = await getFile(env, "maps/" + map.id + ".json");
    const { land, ...stored } = map;
    await putFile(env, "maps/" + map.id + ".json", JSON.stringify(stored), file.sha, "Map: " + map.name);
    const entry = { id: map.id, name: map.name, by: map.by, land, owner, at: (/* @__PURE__ */ new Date()).toISOString().slice(0, 10) };
    index.maps = [entry, ...index.maps.filter((m) => m.id !== map.id)];
    try {
      await putFile(env, "index.json", JSON.stringify(index, null, 1), idx.sha, "Index: " + map.name);
      return json({ ok: true, id: map.id });
    } catch (e) {
      if (attempt === 1) throw e;
    }
  }
}
__name(upload, "upload");
async function report(body, env) {
  const id = String(body.id || "");
  if (!/^[a-z0-9]{4,40}$/.test(id)) return json({ error: "Bad map id" }, 400);
  const reason = ["offensive", "spam", "broken"].includes(body.reason) ? body.reason : "other";
  const res = await gh(env, "/issues", {
    method: "POST",
    body: JSON.stringify({
      title: "Report: " + id + " (" + reason + ")",
      body: "A player reported map `" + id + "` as **" + reason + "**.\n\nTo remove it, delete `maps/" + id + ".json` and its entry in `index.json`.",
      labels: ["report"]
    })
  });
  if (!res.ok) throw new Error("GitHub: " + res.status);
  return json({ ok: true });
}
__name(report, "report");

// ../../../../tmp/claude-0/-home-claude/20956629-8427-55e7-9d1c-1885f29830fc/scratchpad/wr/node_modules/wrangler/templates/middleware/middleware-ensure-req-body-drained.ts
var drainBody = /* @__PURE__ */ __name(async (request, env, _ctx, middlewareCtx) => {
  try {
    return await middlewareCtx.next(request, env);
  } finally {
    try {
      if (request.body !== null && !request.bodyUsed) {
        const reader = request.body.getReader();
        while (!(await reader.read()).done) {
        }
      }
    } catch (e) {
      console.error("Failed to drain the unused request body.", e);
    }
  }
}, "drainBody");
var middleware_ensure_req_body_drained_default = drainBody;

// ../../../../tmp/claude-0/-home-claude/20956629-8427-55e7-9d1c-1885f29830fc/scratchpad/wr/node_modules/wrangler/templates/middleware/middleware-miniflare3-json-error.ts
function reduceError(e) {
  return {
    name: e?.name,
    message: e?.message ?? String(e),
    stack: e?.stack,
    cause: e?.cause === void 0 ? void 0 : reduceError(e.cause)
  };
}
__name(reduceError, "reduceError");
var jsonError = /* @__PURE__ */ __name(async (request, env, _ctx, middlewareCtx) => {
  try {
    return await middlewareCtx.next(request, env);
  } catch (e) {
    const error = reduceError(e);
    const body = JSON.stringify(error);
    const headers = {
      "Content-Type": "application/json",
      "MF-Experimental-Error-Stack": "true"
    };
    const encoded = encodeURIComponent(body);
    if (encoded.length <= 8192) {
      headers["MF-Experimental-Error-Stack-Payload"] = encoded;
    }
    return new Response(body, { status: 500, headers });
  }
}, "jsonError");
var middleware_miniflare3_json_error_default = jsonError;

// .wrangler/tmp/bundle-wq9zSK/middleware-insertion-facade.js
var __INTERNAL_WRANGLER_MIDDLEWARE__ = [
  middleware_ensure_req_body_drained_default,
  middleware_miniflare3_json_error_default
];
var middleware_insertion_facade_default = worker_default;

// ../../../../tmp/claude-0/-home-claude/20956629-8427-55e7-9d1c-1885f29830fc/scratchpad/wr/node_modules/wrangler/templates/middleware/common.ts
var __facade_middleware__ = [];
function __facade_register__(...args) {
  __facade_middleware__.push(...args.flat());
}
__name(__facade_register__, "__facade_register__");
function __facade_invokeChain__(request, env, ctx, dispatch, middlewareChain) {
  const [head, ...tail] = middlewareChain;
  const middlewareCtx = {
    dispatch,
    next(newRequest, newEnv) {
      return __facade_invokeChain__(newRequest, newEnv, ctx, dispatch, tail);
    }
  };
  return head(request, env, ctx, middlewareCtx);
}
__name(__facade_invokeChain__, "__facade_invokeChain__");
function __facade_invoke__(request, env, ctx, dispatch, finalMiddleware) {
  return __facade_invokeChain__(request, env, ctx, dispatch, [
    ...__facade_middleware__,
    finalMiddleware
  ]);
}
__name(__facade_invoke__, "__facade_invoke__");

// .wrangler/tmp/bundle-wq9zSK/middleware-loader.entry.ts
var __Facade_ScheduledController__ = class ___Facade_ScheduledController__ {
  constructor(scheduledTime, cron, noRetry) {
    this.scheduledTime = scheduledTime;
    this.cron = cron;
    this.#noRetry = noRetry;
  }
  scheduledTime;
  cron;
  static {
    __name(this, "__Facade_ScheduledController__");
  }
  #noRetry;
  noRetry() {
    if (!(this instanceof ___Facade_ScheduledController__)) {
      throw new TypeError("Illegal invocation");
    }
    this.#noRetry();
  }
};
function wrapExportedHandler(worker) {
  if (__INTERNAL_WRANGLER_MIDDLEWARE__ === void 0 || __INTERNAL_WRANGLER_MIDDLEWARE__.length === 0) {
    return worker;
  }
  for (const middleware of __INTERNAL_WRANGLER_MIDDLEWARE__) {
    __facade_register__(middleware);
  }
  const fetchDispatcher = /* @__PURE__ */ __name(function(request, env, ctx) {
    if (worker.fetch === void 0) {
      throw new Error("Handler does not export a fetch() function.");
    }
    return worker.fetch(request, env, ctx);
  }, "fetchDispatcher");
  return {
    ...worker,
    fetch(request, env, ctx) {
      const dispatcher = /* @__PURE__ */ __name(function(type, init) {
        if (type === "scheduled" && worker.scheduled !== void 0) {
          const controller = new __Facade_ScheduledController__(
            Date.now(),
            init.cron ?? "",
            () => {
            }
          );
          return worker.scheduled(controller, env, ctx);
        }
      }, "dispatcher");
      return __facade_invoke__(request, env, ctx, dispatcher, fetchDispatcher);
    }
  };
}
__name(wrapExportedHandler, "wrapExportedHandler");
function wrapWorkerEntrypoint(klass) {
  if (__INTERNAL_WRANGLER_MIDDLEWARE__ === void 0 || __INTERNAL_WRANGLER_MIDDLEWARE__.length === 0) {
    return klass;
  }
  for (const middleware of __INTERNAL_WRANGLER_MIDDLEWARE__) {
    __facade_register__(middleware);
  }
  return class extends klass {
    #fetchDispatcher = /* @__PURE__ */ __name((request, env, ctx) => {
      this.env = env;
      this.ctx = ctx;
      if (super.fetch === void 0) {
        throw new Error("Entrypoint class does not define a fetch() function.");
      }
      return super.fetch(request);
    }, "#fetchDispatcher");
    #dispatcher = /* @__PURE__ */ __name((type, init) => {
      if (type === "scheduled" && super.scheduled !== void 0) {
        const controller = new __Facade_ScheduledController__(
          Date.now(),
          init.cron ?? "",
          () => {
          }
        );
        return super.scheduled(controller);
      }
    }, "#dispatcher");
    fetch(request) {
      return __facade_invoke__(
        request,
        this.env,
        this.ctx,
        this.#dispatcher,
        this.#fetchDispatcher
      );
    }
  };
}
__name(wrapWorkerEntrypoint, "wrapWorkerEntrypoint");
var WRAPPED_ENTRY;
if (typeof middleware_insertion_facade_default === "object") {
  WRAPPED_ENTRY = wrapExportedHandler(middleware_insertion_facade_default);
} else if (typeof middleware_insertion_facade_default === "function") {
  WRAPPED_ENTRY = wrapWorkerEntrypoint(middleware_insertion_facade_default);
}
var middleware_loader_entry_default = WRAPPED_ENTRY;
export {
  Room,
  __INTERNAL_WRANGLER_MIDDLEWARE__,
  middleware_loader_entry_default as default
};
//# sourceMappingURL=worker.js.map
