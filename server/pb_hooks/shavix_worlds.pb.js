/// <reference path="../pb_data/types.d.ts" />
// =====================================================================
//  Shavix 5.0 – living worlds (server side)
//
//  Routes (all need a signed-in user; e-mails are never returned)
//   POST /api/shavix/world/presence              {world, spot, status, avatar, level, wxp, week, hidden}
//   GET  /api/shavix/world/here/{world}          travellers in a world (last 3 min)
//   GET  /api/shavix/world/stats                 live counts + governor of every world
//   POST /api/shavix/world/request               {to, kind, world, note, payload}
//   POST /api/shavix/world/requests/{id}/respond {accept}
//   POST /api/shavix/world/requests/{id}/cancel
//   POST /api/shavix/world/requests/{id}/score   {score}            (duels)
//   POST /api/shavix/world/rooms                 {world, kind, title, english_only, minutes, max}
//   POST /api/shavix/world/rooms/{id}/join
//   POST /api/shavix/world/rooms/{id}/leave
//   POST /api/shavix/world/rooms/{id}/chest      {en, fa}           shared word chest
//   POST /api/shavix/world/beacon/{world}        the question lantern room of a world
//   POST /api/shavix/world/notes                 {world, spot, text}
//   POST /api/shavix/world/notes/{id}/like
//   POST /api/shavix/world/report                {target, reason, context}
//  Hooks
//   world_messages create: name/avatar/mentor from the server, room must
//   be open, English-only rooms reject Persian letters, 1 msg / 1.5 s
// =====================================================================

// ------------------------------------------------------------------ presence
routerAdd("POST", "/api/shavix/world/presence", (e) => {
  const lib = require(`${__hooks}/shavix_lib.js`);
  const me = e.auth;
  const b = lib.body(e);
  const found = e.app.findRecordsByFilter("world_presence", "user = {:u}", "", 1, 0, { u: me.id });
  if (b.hidden === true) {
    if (found.length > 0) e.app.delete(found[0]);
    return e.json(200, { status: "hidden" });
  }
  const col = e.app.findCollectionByNameOrId("world_presence");
  const r = found.length > 0 ? found[0] : new Record(col);
  const level = Math.max(0, Math.min(10, parseInt(b.level || 0, 10) || 0));
  r.set("user", me.id);
  r.set("name", lib.displayName(me));
  r.set("username", me.getString("username"));
  r.set("avatar", String(b.avatar || "🚀").slice(0, 16));
  r.set("level", level);
  r.set("world", String(b.world || "").replace(/[^a-z_]/g, "").slice(0, 24));
  r.set("spot", Math.max(0, Math.min(20, parseInt(b.spot || 0, 10) || 0)));
  r.set("status", String(b.status || "").slice(0, 60));
  r.set("wxp", Math.max(0, Math.min(100000, parseInt(b.wxp || 0, 10) || 0)));
  r.set("week", Math.max(0, parseInt(b.week || 0, 10) || 0));
  r.set("mentor", level >= 4 || lib.isTeacherRole(me));
  e.app.save(r);
  return e.json(200, { status: "ok", id: r.id });
}, $apis.requireAuth("users"), $apis.bodyLimit(2048));

routerAdd("GET", "/api/shavix/world/here/{world}", (e) => {
  const world = String(e.request.pathValue("world") || "").replace(/[^a-z_]/g, "");
  const t = new Date(Date.now() - 3 * 60000).toISOString().replace("T", " ");
  const recs = e.app.findRecordsByFilter("world_presence", "world = {:w} && updated >= {:t}", "-updated", 60, 0, { w: world, t: t });
  const items = [];
  for (let i = 0; i < recs.length; i++) {
    if (recs[i].getString("user") === e.auth.id) continue;
    items.push({
      user: recs[i].getString("user"),
      name: recs[i].getString("name"),
      username: recs[i].getString("username"),
      avatar: recs[i].getString("avatar"),
      level: recs[i].getInt("level"),
      world: recs[i].getString("world"),
      spot: recs[i].getInt("spot"),
      status: recs[i].getString("status"),
      wxp: recs[i].getInt("wxp"),
      mentor: recs[i].getBool("mentor"),
    });
  }
  return e.json(200, { items: items });
}, $apis.requireAuth("users"));

routerAdd("GET", "/api/shavix/world/stats", (e) => {
  const live = new Date(Date.now() - 3 * 60000).toISOString().replace("T", " ");
  const weekAgo = new Date(Date.now() - 7 * 86400000).toISOString().replace("T", " ");
  const recs = e.app.findRecordsByFilter("world_presence", "updated >= {:t}", "-updated", 3000, 0, { t: weekAgo });
  const counts = {};
  const gov = {};
  let week = 0;
  for (let i = 0; i < recs.length; i++) week = Math.max(week, recs[i].getInt("week"));
  for (let i = 0; i < recs.length; i++) {
    const r = recs[i];
    const w = r.getString("world");
    if (!w) continue;
    if (String(r.getString("updated")) >= live) counts[w] = (counts[w] || 0) + 1;
    if (r.getInt("week") !== week) continue;
    const x = r.getInt("wxp");
    if (x > 0 && (!gov[w] || gov[w].wxp < x)) gov[w] = { name: r.getString("name"), avatar: r.getString("avatar"), wxp: x, user: r.getString("user") };
  }
  return e.json(200, { counts: counts, governors: gov });
}, $apis.requireAuth("users"));

// ------------------------------------------------------------------ requests
routerAdd("POST", "/api/shavix/world/request", (e) => {
  const lib = require(`${__hooks}/shavix_lib.js`);
  const me = e.auth;
  const b = lib.body(e);
  const to = String(b.to || "");
  const kind = String(b.kind || "");
  if (["chat", "study", "duel", "wave", "friend"].indexOf(kind) < 0) throw new BadRequestError("bad_kind");
  if (!to || to === me.id) throw new BadRequestError("bad_target");
  const target = lib.findOrNull(e.app, "users", to);
  if (!target) throw new NotFoundError("user_not_found");
  // one open request of the same kind to the same person
  const dup = e.app.findRecordsByFilter("world_requests", "from = {:f} && to = {:t} && kind = {:k} && status = 'pending'", "-created", 1, 0, { f: me.id, t: to, k: kind });
  if (dup.length > 0) return e.json(200, { status: "pending", id: dup[0].id });
  // flood protection: at most 15 open requests and 40 per hour
  const open = e.app.findRecordsByFilter("world_requests", "from = {:f} && status = 'pending'", "", 16, 0, { f: me.id });
  if (open.length >= 15) throw new BadRequestError("too_many_requests");
  const hour = e.app.findRecordsByFilter("world_requests", "from = {:f} && created >= {:t}", "", 41, 0, { f: me.id, t: new Date(Date.now() - 3600000).toISOString().replace("T", " ") });
  if (hour.length >= 40) throw new BadRequestError("too_many_requests");
  const col = e.app.findCollectionByNameOrId("world_requests");
  const r = new Record(col);
  r.set("from", me.id);
  r.set("to", to);
  r.set("from_name", lib.displayName(me));
  r.set("from_avatar", String(b.avatar || "🚀").slice(0, 16));
  r.set("to_name", lib.displayName(target));
  r.set("kind", kind);
  r.set("world", String(b.world || "").replace(/[^a-z_]/g, "").slice(0, 24));
  r.set("status", kind === "wave" ? "done" : "pending");
  r.set("note", String(b.note || "").slice(0, 200));
  let payload = {};
  if (b.payload && typeof b.payload === "object") payload = b.payload;
  if (kind === "duel") {
    payload = { seed: parseInt(payload.seed || 0, 10) || Math.floor(Math.random() * 1000000), world: r.getString("world"), scores: {} };
    const s = parseInt((b.payload || {}).score, 10);
    if (!isNaN(s)) payload.scores[me.id] = Math.max(0, Math.min(100, s));
  }
  if (kind === "study" && b.payload && b.payload.room) payload = { room: String(b.payload.room).slice(0, 20) };
  r.set("payload", payload);
  e.app.save(r);
  return e.json(200, { status: r.getString("status"), id: r.id });
}, $apis.requireAuth("users"), $apis.bodyLimit(4096));

routerAdd("POST", "/api/shavix/world/requests/{id}/respond", (e) => {
  const lib = require(`${__hooks}/shavix_lib.js`);
  const me = e.auth;
  const req = lib.findOrNull(e.app, "world_requests", e.request.pathValue("id"));
  if (!req) throw new NotFoundError("request_not_found");
  if (req.getString("to") !== me.id) throw new ForbiddenError("not_yours");
  if (req.getString("status") !== "pending") throw new BadRequestError("not_pending");
  const accept = lib.body(e).accept === true;
  if (!accept) {
    req.set("status", "declined");
    e.app.save(req);
    return e.json(200, { status: "declined" });
  }
  const kind = req.getString("kind");
  const from = lib.findOrNull(e.app, "users", req.getString("from"));
  if (!from) throw new NotFoundError("user_not_found");
  const names = {};
  names[from.id] = lib.displayName(from);
  names[me.id] = lib.displayName(me);
  let roomId = "";
  if (kind === "chat") {
    // reuse an existing 1:1 room of the two
    const old = e.app.findRecordsByFilter("world_rooms", "kind = 'dm' && members ?= {:a} && members ?= {:b}", "-created", 1, 0, { a: from.id, b: me.id });
    if (old.length > 0) {
      old[0].set("status", "open");
      e.app.save(old[0]);
      roomId = old[0].id;
    } else {
      roomId = lib.newWorldRoom(e.app, req.getString("world"), "dm", names[from.id] + " و " + names[me.id], null, [from.id, me.id], names, 2, false, 0).id;
    }
  } else if (kind === "study") {
    const p = lib.readJSON(req, "payload", {});
    const room = p && p.room ? lib.findOrNull(e.app, "world_rooms", p.room) : null;
    if (room && room.getString("status") === "open") {
      lib.addId(room, "members", me.id);
      const n = lib.readJSON(room, "names", {});
      n[me.id] = lib.displayName(me);
      room.set("names", n);
      e.app.save(room);
      roomId = room.id;
    } else {
      roomId = lib.newWorldRoom(e.app, req.getString("world"), "pod", "مطالعه‌ی " + names[from.id] + " و " + names[me.id], from, [from.id, me.id], names, 6, false, 25).id;
    }
  }
  req.set("status", "accepted");
  req.set("room", roomId);
  e.app.save(req);
  return e.json(200, { status: "accepted", room: roomId });
}, $apis.requireAuth("users"), $apis.bodyLimit(1024));

routerAdd("POST", "/api/shavix/world/requests/{id}/cancel", (e) => {
  const lib = require(`${__hooks}/shavix_lib.js`);
  const req = lib.findOrNull(e.app, "world_requests", e.request.pathValue("id"));
  if (!req) throw new NotFoundError("request_not_found");
  if (req.getString("from") !== e.auth.id) throw new ForbiddenError("not_yours");
  if (req.getString("status") === "pending") {
    req.set("status", "cancelled");
    e.app.save(req);
  }
  return e.json(200, { status: req.getString("status") });
}, $apis.requireAuth("users"));

routerAdd("POST", "/api/shavix/world/requests/{id}/score", (e) => {
  const lib = require(`${__hooks}/shavix_lib.js`);
  const me = e.auth.id;
  const req = lib.findOrNull(e.app, "world_requests", e.request.pathValue("id"));
  if (!req) throw new NotFoundError("request_not_found");
  if (req.getString("kind") !== "duel") throw new BadRequestError("not_duel");
  if (req.getString("from") !== me && req.getString("to") !== me) throw new ForbiddenError("not_yours");
  const s = Math.max(0, Math.min(100, parseInt(lib.body(e).score, 10) || 0));
  const p = lib.readJSON(req, "payload", {});
  if (!p.scores) p.scores = {};
  if (p.scores[me] === undefined) p.scores[me] = s;
  req.set("payload", p);
  if (p.scores[req.getString("from")] !== undefined && p.scores[req.getString("to")] !== undefined) req.set("status", "done");
  e.app.save(req);
  return e.json(200, { status: req.getString("status"), payload: p });
}, $apis.requireAuth("users"), $apis.bodyLimit(1024));

// ------------------------------------------------------------------ rooms
routerAdd("POST", "/api/shavix/world/rooms", (e) => {
  const lib = require(`${__hooks}/shavix_lib.js`);
  const me = e.auth;
  const b = lib.body(e);
  const kind = String(b.kind || "pod");
  if (["pod", "watch", "team"].indexOf(kind) < 0) throw new BadRequestError("bad_kind");
  // one open room per host
  const mine = e.app.findRecordsByFilter("world_rooms", "host = {:h} && status = 'open' && kind != 'dm' && kind != 'beacon'", "-created", 5, 0, { h: me.id });
  for (let i = 0; i < mine.length; i++) {
    mine[i].set("status", "closed");
    e.app.save(mine[i]);
  }
  const names = {};
  names[me.id] = lib.displayName(me);
  const minutes = Math.max(0, Math.min(180, parseInt(b.minutes || 25, 10) || 25));
  const max = Math.max(2, Math.min(8, parseInt(b.max || 6, 10) || 6));
  const world = String(b.world || "").replace(/[^a-z_]/g, "").slice(0, 24);
  const room = lib.newWorldRoom(e.app, world, kind, String(b.title || "").trim() || ("اتاق " + lib.displayName(me)), me, [me.id], names, max, b.english_only === true, minutes);
  return e.json(200, { id: room.id });
}, $apis.requireAuth("users"), $apis.bodyLimit(2048));

routerAdd("POST", "/api/shavix/world/rooms/{id}/join", (e) => {
  const lib = require(`${__hooks}/shavix_lib.js`);
  const me = e.auth;
  const room = lib.findOrNull(e.app, "world_rooms", e.request.pathValue("id"));
  if (!room) throw new NotFoundError("room_not_found");
  if (room.getString("kind") === "dm") throw new ForbiddenError("private_room");
  if (room.getString("status") !== "open") throw new BadRequestError("room_closed");
  const members = lib.slice(room, "members");
  if (lib.has(members, me.id)) return e.json(200, { status: "member" });
  if (room.getString("kind") !== "beacon" && members.length >= room.getInt("max")) throw new BadRequestError("room_full");
  lib.addId(room, "members", me.id);
  const n = lib.readJSON(room, "names", {});
  n[me.id] = lib.displayName(me);
  room.set("names", n);
  e.app.save(room);
  return e.json(200, { status: "member" });
}, $apis.requireAuth("users"));

routerAdd("POST", "/api/shavix/world/rooms/{id}/leave", (e) => {
  const lib = require(`${__hooks}/shavix_lib.js`);
  const me = e.auth;
  const room = lib.findOrNull(e.app, "world_rooms", e.request.pathValue("id"));
  if (!room) throw new NotFoundError("room_not_found");
  lib.removeId(room, "members", me.id);
  if (room.getString("host") === me.id && room.getString("kind") !== "beacon") room.set("status", "closed");
  if (room.getString("kind") === "dm") room.set("status", "closed");
  e.app.save(room);
  return e.json(200, { status: "left" });
}, $apis.requireAuth("users"));

routerAdd("POST", "/api/shavix/world/rooms/{id}/chest", (e) => {
  const lib = require(`${__hooks}/shavix_lib.js`);
  const me = e.auth;
  const room = lib.findOrNull(e.app, "world_rooms", e.request.pathValue("id"));
  if (!room) throw new NotFoundError("room_not_found");
  if (!lib.has(lib.slice(room, "members"), me.id)) throw new ForbiddenError("not_member");
  const b = lib.body(e);
  const en = String(b.en || "").trim().slice(0, 60);
  const fa = String(b.fa || "").trim().slice(0, 80);
  if (!en) throw new BadRequestError("empty");
  const chest = lib.readJSON(room, "chest", []);
  for (let i = 0; i < chest.length; i++) if (String(chest[i].en).toLowerCase() === en.toLowerCase()) return e.json(200, { chest: chest });
  chest.push({ en: en, fa: fa, by: lib.displayName(me) });
  while (chest.length > 100) chest.shift();
  room.set("chest", chest);
  e.app.save(room);
  return e.json(200, { chest: chest });
}, $apis.requireAuth("users"), $apis.bodyLimit(1024));

routerAdd("POST", "/api/shavix/world/beacon/{world}", (e) => {
  const lib = require(`${__hooks}/shavix_lib.js`);
  const world = String(e.request.pathValue("world") || "").replace(/[^a-z_]/g, "").slice(0, 24);
  if (!world) throw new BadRequestError("bad_world");
  const found = e.app.findRecordsByFilter("world_rooms", "kind = 'beacon' && world = {:w}", "created", 1, 0, { w: world });
  if (found.length > 0) return e.json(200, { id: found[0].id });
  const room = lib.newWorldRoom(e.app, world, "beacon", "فانوس سؤال", null, [], {}, 50, false, 0);
  return e.json(200, { id: room.id });
}, $apis.requireAuth("users"));

// ------------------------------------------------------------------ messages
onRecordCreateRequest((e) => {
  if (e.hasSuperuserAuth()) return e.next();
  const lib = require(`${__hooks}/shavix_lib.js`);
  const auth = e.auth;
  if (!auth) throw new UnauthorizedError();
  const room = lib.findOrNull(e.app, "world_rooms", e.record.getString("room"));
  if (!room) throw new NotFoundError("room_not_found");
  if (room.getString("status") !== "open") throw new ForbiddenError("room_closed");
  const isBeacon = room.getString("kind") === "beacon";
  if (!isBeacon && !lib.has(lib.slice(room, "members"), auth.id)) throw new ForbiddenError("not_member");
  const text = String(e.record.getString("text") || "").trim();
  if (!text) throw new BadRequestError("empty");
  if (room.getBool("english_only") && lib.hasPersian(text)) throw new ForbiddenError("english_only");
  const last = e.app.findRecordsByFilter("world_messages", "room = {:r} && user = {:u}", "-created", 1, 0, { r: room.id, u: auth.id });
  if (last.length > 0 && Date.now() - lib.millis(last[0], "created") < 1500) throw new BadRequestError("slow_mode");
  const kind = String(e.record.getString("kind") || "text");
  if (["text", "word", "question", "answer"].indexOf(kind) < 0) throw new BadRequestError("bad_kind");
  const pres = e.app.findRecordsByFilter("world_presence", "user = {:u}", "", 1, 0, { u: auth.id });
  e.record.set("user", auth.id);
  e.record.set("name", lib.displayName(auth));
  e.record.set("avatar", pres.length > 0 ? pres[0].getString("avatar") : "🚀");
  e.record.set("mentor", (pres.length > 0 && pres[0].getBool("mentor")) || lib.isTeacherRole(auth));
  e.record.set("text", text.slice(0, 500));
  e.next();
}, "world_messages");

// ------------------------------------------------------------------ notes
routerAdd("POST", "/api/shavix/world/notes", (e) => {
  const lib = require(`${__hooks}/shavix_lib.js`);
  const me = e.auth;
  const b = lib.body(e);
  const text = String(b.text || "").trim().slice(0, 280);
  if (text.length < 3) throw new BadRequestError("empty");
  const world = String(b.world || "").replace(/[^a-z_]/g, "").slice(0, 24);
  const recent = e.app.findRecordsByFilter("world_notes", "user = {:u} && created >= {:t}", "", 11, 0, { u: me.id, t: new Date(Date.now() - 86400000).toISOString().replace("T", " ") });
  if (recent.length >= 10) throw new BadRequestError("too_many_notes");
  const pres = e.app.findRecordsByFilter("world_presence", "user = {:u}", "", 1, 0, { u: me.id });
  const col = e.app.findCollectionByNameOrId("world_notes");
  const r = new Record(col);
  r.set("world", world);
  r.set("spot", Math.max(0, Math.min(20, parseInt(b.spot || 0, 10) || 0)));
  r.set("user", me.id);
  r.set("name", lib.displayName(me));
  r.set("avatar", pres.length > 0 ? pres[0].getString("avatar") : "🚀");
  r.set("text", text);
  r.set("likes", 0);
  r.set("liked", []);
  e.app.save(r);
  return e.json(200, { id: r.id });
}, $apis.requireAuth("users"), $apis.bodyLimit(2048));

routerAdd("POST", "/api/shavix/world/notes/{id}/like", (e) => {
  const lib = require(`${__hooks}/shavix_lib.js`);
  const me = e.auth.id;
  const r = lib.findOrNull(e.app, "world_notes", e.request.pathValue("id"));
  if (!r) throw new NotFoundError("note_not_found");
  const liked = lib.slice(r, "liked");
  if (lib.has(liked, me)) {
    lib.removeId(r, "liked", me);
  } else {
    lib.addId(r, "liked", me);
  }
  r.set("likes", lib.slice(r, "liked").length);
  e.app.save(r);
  return e.json(200, { likes: r.getInt("likes"), liked: !lib.has(liked, me) });
}, $apis.requireAuth("users"));

// ------------------------------------------------------------------ reports
routerAdd("POST", "/api/shavix/world/report", (e) => {
  const lib = require(`${__hooks}/shavix_lib.js`);
  const b = lib.body(e);
  const target = lib.findOrNull(e.app, "users", String(b.target || ""));
  if (!target) throw new NotFoundError("user_not_found");
  const col = e.app.findCollectionByNameOrId("world_reports");
  const r = new Record(col);
  r.set("reporter", e.auth.id);
  r.set("target", target.id);
  r.set("reason", String(b.reason || "").slice(0, 300));
  r.set("context", String(b.context || "").slice(0, 1000));
  e.app.save(r);
  // a reported user can no longer reach the reporter: decline open requests
  const open = e.app.findRecordsByFilter("world_requests", "from = {:t} && to = {:m} && status = 'pending'", "", 50, 0, { t: target.id, m: e.auth.id });
  for (let i = 0; i < open.length; i++) {
    open[i].set("status", "declined");
    e.app.save(open[i]);
  }
  return e.json(200, { status: "reported" });
}, $apis.requireAuth("users"), $apis.bodyLimit(4096));
