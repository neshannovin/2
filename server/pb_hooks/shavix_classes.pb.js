/// <reference path="../pb_data/types.d.ts" />
// =====================================================================
//  Shavix 4.2 – classes (server side rules that API rules cannot express)
//
//  Hooks
//   classes            create: teacher = me, members/muted empty
//                      update: only settings fields (never members/teacher)
//   class_messages     create: sender/name/role from the account, mute,
//                      allow_chat, allow_files, English-only, slow mode,
//                      teacher-only kinds; reactions/votes/pinned reset
//                      update: author may edit text (teacher: + payload)
//                      after create: class.last_at / last_preview
//   class_submissions  create: only for an «assignment» message of the
//                      same class; update: student → answer, teacher → grade
//  Routes (all need a signed-in user)
//   GET  /api/shavix/classes/find?q=          search a class by name/handle
//   POST /api/shavix/classes/{id}/join        student → join request
//   POST /api/shavix/classes/{id}/invite      teacher → invite {user}
//   POST /api/shavix/requests/{id}/respond    {accept:true|false}
//   POST /api/shavix/requests/{id}/cancel
//   POST /api/shavix/classes/{id}/member      teacher {user, action: kick|mute|unmute}
//   POST /api/shavix/classes/{id}/leave       student leaves
//   GET  /api/shavix/classes/{id}/members     names only (no email)
//   GET  /api/shavix/classes/{id}/board       class leaderboard
//   POST /api/shavix/messages/{id}/react      {emoji} toggle
//   POST /api/shavix/messages/{id}/vote       {option}
//   POST /api/shavix/messages/{id}/pin        teacher {pinned}
// =====================================================================

// ------------------------------------------------------------------ classes
onRecordCreateRequest((e) => {
  if (e.hasSuperuserAuth()) return e.next();
  const lib = require(`${__hooks}/shavix_lib.js`);
  const auth = e.auth;
  if (!lib.isTeacherRole(auth)) throw new ForbiddenError("teachers_only");
  e.record.set("teacher", auth.id);
  e.record.set("teacher_name", lib.displayName(auth));
  e.record.set("members", []);
  e.record.set("muted", []);
  e.record.set("handle", String(e.record.getString("handle") || "").trim().toLowerCase().replace(/^@/, ""));
  if (!e.record.getString("join_mode")) e.record.set("join_mode", "request");
  e.record.set("last_preview", "کلاس ساخته شد");
  e.next();
}, "classes");

onRecordUpdateRequest((e) => {
  if (e.hasSuperuserAuth()) return e.next();
  const lib = require(`${__hooks}/shavix_lib.js`);
  const allowed = ["name", "description", "emoji", "allow_chat", "allow_files", "allow_reactions", "english_only", "join_mode", "slow_mode", "live_at", "next_session", "next_topic", "handle"];
  const b = lib.body(e);
  for (const k in b) {
    if (!lib.has(allowed, k)) throw new ForbiddenError("field_locked_" + k);
  }
  if (b.handle !== undefined) e.record.set("handle", String(b.handle || "").trim().toLowerCase().replace(/^@/, ""));
  e.record.set("teacher_name", lib.displayName(e.auth));
  e.next();
}, "classes");

// ------------------------------------------------------------------ messages
onRecordCreateRequest((e) => {
  if (e.hasSuperuserAuth()) return e.next();
  const lib = require(`${__hooks}/shavix_lib.js`);
  const auth = e.auth;
  if (!auth) throw new UnauthorizedError();
  const cls = lib.mustClass(e.app, e.record.getString("class"));
  const role = lib.roleIn(cls, auth.id);
  if (!role) throw new ForbiddenError("not_member");
  const teacher = role === "teacher";
  const kind = String(e.record.getString("kind") || "text");
  const text = String(e.record.getString("text") || "");
  let files = [];
  try { files = e.record.getUnsavedFiles("file") || []; } catch (_) { files = []; }
  const hasFile = files.length > 0;

  if (teacher) {
    if (!lib.has(lib.TEACHER_KINDS, kind)) throw new BadRequestError("bad_kind");
  } else {
    if (!lib.has(lib.STUDENT_KINDS, kind)) throw new ForbiddenError("teacher_only_kind");
    if (lib.has(lib.slice(cls, "muted"), auth.id)) throw new ForbiddenError("muted");
    if (!cls.getBool("allow_chat")) throw new ForbiddenError("chat_closed");
    if ((hasFile || lib.has(lib.MEDIA_KINDS, kind)) && !cls.getBool("allow_files")) throw new ForbiddenError("files_closed");
    if (cls.getBool("english_only") && lib.hasPersian(text)) throw new BadRequestError("english_only");
    const slow = cls.getInt("slow_mode");
    if (slow > 0) {
      const last = e.app.findRecordsByFilter("class_messages", "class = {:c} && sender = {:s}", "-created", 1, 0, { c: cls.id, s: auth.id });
      if (last.length > 0) {
        const at = lib.millis(last[0], "created");
        if (at > 0 && Date.now() - at < slow * 1000) throw new TooManyrequestsError("slow_mode");
      }
    }
  }
  if (lib.has(lib.MEDIA_KINDS, kind) && !hasFile) throw new BadRequestError("file_required");
  if (!hasFile && !text.trim() && (kind === "text" || kind === "chain_line")) throw new BadRequestError("empty");

  // reply must point to a message of the same class
  const rt = e.record.getString("reply_to");
  if (rt) {
    const parent = lib.findOrNull(e.app, "class_messages", rt);
    if (!parent || parent.getString("class") !== cls.id) e.record.set("reply_to", "");
  }

  e.record.set("sender", auth.id);
  e.record.set("sender_name", lib.displayName(auth));
  e.record.set("sender_role", teacher ? "teacher" : "student");
  e.record.set("reactions", {});
  e.record.set("votes", {});
  e.record.set("pinned", false);
  e.record.set("edited", false);
  if (hasFile && !e.record.getString("file_name")) e.record.set("file_name", "file");
  e.next();
}, "class_messages");

onRecordUpdateRequest((e) => {
  if (e.hasSuperuserAuth()) return e.next();
  const lib = require(`${__hooks}/shavix_lib.js`);
  const auth = e.auth;
  const cls = lib.mustClass(e.app, e.record.getString("class"));
  const teacher = cls.getString("teacher") === auth.id;
  const allowed = teacher ? ["text", "payload"] : ["text"];
  const b = lib.body(e);
  for (const k in b) {
    if (!lib.has(allowed, k)) throw new ForbiddenError("field_locked_" + k);
  }
  let files = [];
  try { files = e.record.getUnsavedFiles("file") || []; } catch (_) { files = []; }
  if (files.length > 0) throw new ForbiddenError("file_locked");
  if (!teacher) {
    if (lib.has(lib.slice(cls, "muted"), auth.id)) throw new ForbiddenError("muted");
    if (cls.getBool("english_only") && lib.hasPersian(e.record.getString("text"))) throw new BadRequestError("english_only");
  }
  if (b.text !== undefined) e.record.set("edited", true);
  e.next();
}, "class_messages");

onRecordAfterCreateSuccess((e) => {
  try {
    const cls = e.app.findRecordById("classes", e.record.getString("class"));
    const kind = e.record.getString("kind");
    const labels = {
      image: "🖼 عکس", video: "🎬 ویدیو", file: "📎 فایل", audio: "🎙 پیام صوتی", lesson: "📚 درس",
      assignment: "📝 تکلیف", poll: "📊 نظرسنجی", word: "💎 واژه‌ی کلاس", fix: "✍️ اصلاح", chain: "🔗 داستان زنجیره‌ای",
      echo: "🎤 چالش تلفظ", dictation: "🎧 دیکته", live: "🔴 کلاس زنده", schedule: "🗓 جلسه‌ی بعد",
    };
    const t = String(e.record.getString("text") || "");
    const who = String(e.record.getString("sender_name") || "");
    const prev = (labels[kind] ? labels[kind] + (t ? " • " : "") : "") + t;
    cls.set("last_at", new DateTime());
    cls.set("last_preview", ((kind === "system" ? "" : who + ": ") + prev).slice(0, 150));
    e.app.saveNoValidate(cls);
  } catch (err) {
    console.log("shavix last_at", err);
  }
  e.next();
}, "class_messages");

// ------------------------------------------------------------------ submissions
onRecordCreateRequest((e) => {
  if (e.hasSuperuserAuth()) return e.next();
  const lib = require(`${__hooks}/shavix_lib.js`);
  const auth = e.auth;
  const msg = lib.findOrNull(e.app, "class_messages", e.record.getString("message"));
  if (!msg || msg.getString("kind") !== "assignment") throw new BadRequestError("not_an_assignment");
  if (msg.getString("class") !== e.record.getString("class")) throw new BadRequestError("class_mismatch");
  const cls = lib.mustClass(e.app, msg.getString("class"));
  if (lib.roleIn(cls, auth.id) !== "member") throw new ForbiddenError("not_member");
  e.record.set("student", auth.id);
  e.record.set("student_name", lib.displayName(auth));
  e.record.set("graded", false);
  e.record.set("feedback", null);
  e.next();
}, "class_submissions");

onRecordUpdateRequest((e) => {
  if (e.hasSuperuserAuth()) return e.next();
  const lib = require(`${__hooks}/shavix_lib.js`);
  const auth = e.auth;
  const cls = lib.mustClass(e.app, e.record.getString("class"));
  const teacher = cls.getString("teacher") === auth.id;
  const allowed = teacher ? ["feedback", "graded"] : ["score", "total", "result", "title", "aid"];
  const b = lib.body(e);
  for (const k in b) {
    if (!lib.has(allowed, k)) throw new ForbiddenError("field_locked_" + k);
  }
  if (!teacher) e.record.set("student_name", lib.displayName(auth));
  e.next();
}, "class_submissions");

// ------------------------------------------------------------------ routes
routerAdd("GET", "/api/shavix/classes/find", (e) => {
  const lib = require(`${__hooks}/shavix_lib.js`);
  const me = e.auth.id;
  const q = lib.query(e, "q").trim().slice(0, 60);
  const handle = q.toLowerCase().replace(/^@/, "");
  if (q.length < 2) return e.json(200, { items: [] });
  const recs = e.app.findRecordsByFilter("classes", "handle = {:h} || handle ~ {:h} || name ~ {:q}", "name", 20, 0, { h: handle, q: q });
  const items = [];
  for (let i = 0; i < recs.length; i++) {
    const c = recs[i];
    let status = lib.roleIn(c, me) || "none";
    if (status === "none") {
      const pend = e.app.findRecordsByFilter("class_requests", "class = {:c} && user = {:u} && status = 'pending'", "-created", 1, 0, { c: c.id, u: me });
      if (pend.length > 0) status = pend[0].getString("kind") === "invite" ? "invited" : "pending";
    }
    items.push({
      id: c.id,
      name: c.getString("name"),
      handle: c.getString("handle"),
      emoji: c.getString("emoji"),
      description: c.getString("description"),
      teacher_name: c.getString("teacher_name"),
      members: lib.slice(c, "members").length,
      join_mode: c.getString("join_mode") || "request",
      status: status,
    });
  }
  return e.json(200, { items: items });
}, $apis.requireAuth("users"));

routerAdd("POST", "/api/shavix/classes/{id}/join", (e) => {
  const lib = require(`${__hooks}/shavix_lib.js`);
  const me = e.auth;
  const cls = lib.mustClass(e.app, e.request.pathValue("id"));
  const role = lib.roleIn(cls, me.id);
  if (role === "teacher") throw new BadRequestError("you_are_teacher");
  if (role === "member") return e.json(200, { status: "member" });
  const pend = e.app.findRecordsByFilter("class_requests", "class = {:c} && user = {:u} && status = 'pending'", "-created", 5, 0, { c: cls.id, u: me.id });
  for (let i = 0; i < pend.length; i++) {
    if (pend[i].getString("kind") === "invite") {
      // the teacher already invited this student → join right away
      e.app.runInTransaction((tx) => {
        const c2 = tx.findRecordById("classes", cls.id);
        lib.addId(c2, "members", me.id);
        lib.removeId(c2, "muted", me.id);
        tx.save(c2);
        const r = tx.findRecordById("class_requests", pend[i].id);
        r.set("status", "accepted");
        tx.save(r);
      });
      lib.systemMessage(e.app, cls, lib.displayName(me) + " به کلاس پیوست 👋", me.id, lib.displayName(me));
      return e.json(200, { status: "member" });
    }
  }
  if (pend.length > 0) return e.json(200, { status: "pending", id: pend[0].id });
  if ((cls.getString("join_mode") || "request") === "closed") throw new ForbiddenError("class_closed");
  const b = lib.body(e);
  const col = e.app.findCollectionByNameOrId("class_requests");
  const r = new Record(col);
  r.set("class", cls.id);
  r.set("user", me.id);
  r.set("by", me.id);
  r.set("kind", "request");
  r.set("status", "pending");
  r.set("note", String(b.note || "").slice(0, 200));
  r.set("user_name", lib.displayName(me));
  r.set("user_username", me.getString("username"));
  r.set("class_name", cls.getString("name"));
  r.set("class_handle", cls.getString("handle"));
  r.set("teacher_name", cls.getString("teacher_name"));
  e.app.save(r);
  return e.json(200, { status: "pending", id: r.id });
}, $apis.requireAuth("users"), $apis.bodyLimit(4096));

routerAdd("POST", "/api/shavix/classes/{id}/invite", (e) => {
  const lib = require(`${__hooks}/shavix_lib.js`);
  const me = e.auth;
  const cls = lib.mustClass(e.app, e.request.pathValue("id"));
  if (cls.getString("teacher") !== me.id) throw new ForbiddenError("teacher_only");
  const b = lib.body(e);
  const target = lib.findOrNull(e.app, "users", String(b.user || ""));
  if (!target) throw new NotFoundError("user_not_found");
  if (target.id === me.id) throw new BadRequestError("self");
  if (lib.roleIn(cls, target.id)) return e.json(200, { status: "member" });
  const pend = e.app.findRecordsByFilter("class_requests", "class = {:c} && user = {:u} && status = 'pending'", "-created", 5, 0, { c: cls.id, u: target.id });
  for (let i = 0; i < pend.length; i++) {
    if (pend[i].getString("kind") === "request") {
      // the student already asked → approve
      e.app.runInTransaction((tx) => {
        const c2 = tx.findRecordById("classes", cls.id);
        lib.addId(c2, "members", target.id);
        tx.save(c2);
        const r = tx.findRecordById("class_requests", pend[i].id);
        r.set("status", "accepted");
        tx.save(r);
      });
      lib.systemMessage(e.app, cls, lib.displayName(target) + " به کلاس پیوست 👋", target.id, lib.displayName(target));
      return e.json(200, { status: "member" });
    }
  }
  if (pend.length > 0) return e.json(200, { status: "invited", id: pend[0].id });
  const col = e.app.findCollectionByNameOrId("class_requests");
  const r = new Record(col);
  r.set("class", cls.id);
  r.set("user", target.id);
  r.set("by", me.id);
  r.set("kind", "invite");
  r.set("status", "pending");
  r.set("note", String(b.note || "").slice(0, 200));
  r.set("user_name", lib.displayName(target));
  r.set("user_username", target.getString("username"));
  r.set("class_name", cls.getString("name"));
  r.set("class_handle", cls.getString("handle"));
  r.set("teacher_name", cls.getString("teacher_name"));
  e.app.save(r);
  return e.json(200, { status: "invited", id: r.id });
}, $apis.requireAuth("users"), $apis.bodyLimit(4096));

routerAdd("POST", "/api/shavix/requests/{id}/respond", (e) => {
  const lib = require(`${__hooks}/shavix_lib.js`);
  const me = e.auth;
  const req = lib.findOrNull(e.app, "class_requests", e.request.pathValue("id"));
  if (!req) throw new NotFoundError("request_not_found");
  if (req.getString("status") !== "pending") throw new BadRequestError("not_pending");
  const cls = lib.mustClass(e.app, req.getString("class"));
  const kind = req.getString("kind");
  if (kind === "request" && cls.getString("teacher") !== me.id) throw new ForbiddenError("teacher_only");
  if (kind === "invite" && req.getString("user") !== me.id) throw new ForbiddenError("not_yours");
  const accept = lib.body(e).accept === true;
  const uid = req.getString("user");
  e.app.runInTransaction((tx) => {
    const r = tx.findRecordById("class_requests", req.id);
    r.set("status", accept ? "accepted" : "declined");
    tx.save(r);
    if (accept) {
      const c2 = tx.findRecordById("classes", cls.id);
      lib.addId(c2, "members", uid);
      lib.removeId(c2, "muted", uid);
      tx.save(c2);
    }
  });
  if (accept) {
    const u = lib.findOrNull(e.app, "users", uid);
    lib.systemMessage(e.app, cls, lib.displayName(u) + " به کلاس پیوست 👋", uid, lib.displayName(u));
  }
  return e.json(200, { status: accept ? "accepted" : "declined" });
}, $apis.requireAuth("users"), $apis.bodyLimit(1024));

routerAdd("POST", "/api/shavix/requests/{id}/cancel", (e) => {
  const lib = require(`${__hooks}/shavix_lib.js`);
  const req = lib.findOrNull(e.app, "class_requests", e.request.pathValue("id"));
  if (!req) throw new NotFoundError("request_not_found");
  if (req.getString("by") !== e.auth.id) throw new ForbiddenError("not_yours");
  if (req.getString("status") !== "pending") return e.json(200, { status: req.getString("status") });
  req.set("status", "cancelled");
  e.app.save(req);
  return e.json(200, { status: "cancelled" });
}, $apis.requireAuth("users"));

routerAdd("POST", "/api/shavix/classes/{id}/member", (e) => {
  const lib = require(`${__hooks}/shavix_lib.js`);
  const me = e.auth;
  const cls = lib.mustClass(e.app, e.request.pathValue("id"));
  if (cls.getString("teacher") !== me.id) throw new ForbiddenError("teacher_only");
  const b = lib.body(e);
  const uid = String(b.user || "");
  const action = String(b.action || "");
  if (!lib.has(lib.slice(cls, "members"), uid)) throw new NotFoundError("not_member");
  if (action === "kick") {
    lib.removeId(cls, "members", uid);
    lib.removeId(cls, "muted", uid);
  } else if (action === "mute") {
    lib.addId(cls, "muted", uid);
  } else if (action === "unmute") {
    lib.removeId(cls, "muted", uid);
  } else {
    throw new BadRequestError("bad_action");
  }
  e.app.save(cls);
  if (action === "kick") {
    const u = lib.findOrNull(e.app, "users", uid);
    lib.systemMessage(e.app, cls, lib.displayName(u) + " از کلاس خارج شد", "", "");
  }
  return e.json(200, { ok: true, members: lib.slice(cls, "members"), muted: lib.slice(cls, "muted") });
}, $apis.requireAuth("users"), $apis.bodyLimit(1024));

routerAdd("POST", "/api/shavix/classes/{id}/leave", (e) => {
  const lib = require(`${__hooks}/shavix_lib.js`);
  const me = e.auth;
  const cls = lib.mustClass(e.app, e.request.pathValue("id"));
  if (lib.roleIn(cls, me.id) !== "member") throw new BadRequestError("not_member");
  lib.removeId(cls, "members", me.id);
  lib.removeId(cls, "muted", me.id);
  e.app.save(cls);
  lib.systemMessage(e.app, cls, lib.displayName(me) + " کلاس را ترک کرد", "", "");
  return e.json(200, { ok: true });
}, $apis.requireAuth("users"));

routerAdd("GET", "/api/shavix/classes/{id}/members", (e) => {
  const lib = require(`${__hooks}/shavix_lib.js`);
  const me = e.auth;
  const cls = lib.mustClass(e.app, e.request.pathValue("id"));
  const role = lib.roleIn(cls, me.id);
  if (!role) throw new ForbiddenError("not_member");
  const ids = lib.slice(cls, "members");
  const muted = lib.slice(cls, "muted");
  const items = [];
  const teacher = lib.findOrNull(e.app, "users", cls.getString("teacher"));
  if (teacher) items.push(Object.assign(lib.publicUser(teacher), { role: "teacher", muted: false }));
  const recs = ids.length ? e.app.findRecordsByIds("users", ids) : [];
  for (let i = 0; i < recs.length; i++) {
    const p = lib.publicUser(recs[i]);
    p.role = "student";
    p.muted = lib.has(muted, recs[i].id);
    items.push(p);
  }
  return e.json(200, { items: items, you: role });
}, $apis.requireAuth("users"));

routerAdd("GET", "/api/shavix/classes/{id}/board", (e) => {
  const lib = require(`${__hooks}/shavix_lib.js`);
  const me = e.auth;
  const cls = lib.mustClass(e.app, e.request.pathValue("id"));
  if (!lib.roleIn(cls, me.id)) throw new ForbiddenError("not_member");
  const ids = lib.slice(cls, "members").slice(0, 300);
  const recs = ids.length ? e.app.findRecordsByIds("users", ids) : [];
  const items = [];
  for (let i = 0; i < recs.length; i++) {
    const u = recs[i];
    let xp = 0, streak = 0;
    try {
      const row = e.app.findFirstRecordByFilter("user_data", "user = {:u}", { u: u.id });
      xp = row.getInt("xp");
      streak = row.getInt("streak");
    } catch (_) {}
    const subs = e.app.findRecordsByFilter("class_submissions", "class = {:c} && student = {:u}", "-created", 200, 0, { c: cls.id, u: u.id });
    let pct = 0, n = 0;
    for (let k = 0; k < subs.length; k++) {
      const t = subs[k].getFloat("total");
      if (t > 0) {
        pct += subs[k].getFloat("score") / t;
        n++;
      }
    }
    const msgs = e.app.countRecords("class_messages", $dbx.hashExp({ class: cls.id, sender: u.id }));
    items.push({
      id: u.id,
      name: lib.displayName(u),
      xp: xp,
      streak: streak,
      homework: subs.length,
      avg: n ? Math.round((pct / n) * 100) : -1,
      messages: msgs,
      me: u.id === me.id,
    });
  }
  items.sort((a, b) => b.xp - a.xp);
  return e.json(200, { items: items });
}, $apis.requireAuth("users"));

routerAdd("POST", "/api/shavix/messages/{id}/react", (e) => {
  const lib = require(`${__hooks}/shavix_lib.js`);
  const me = e.auth;
  const msg = lib.findOrNull(e.app, "class_messages", e.request.pathValue("id"));
  if (!msg) throw new NotFoundError("message_not_found");
  const cls = lib.mustClass(e.app, msg.getString("class"));
  const role = lib.roleIn(cls, me.id);
  if (!role) throw new ForbiddenError("not_member");
  if (role !== "teacher" && !cls.getBool("allow_reactions")) throw new ForbiddenError("reactions_closed");
  const emoji = String(lib.body(e).emoji || "");
  if (!lib.has(lib.REACTIONS, emoji)) throw new BadRequestError("bad_emoji");
  let out = null;
  e.app.runInTransaction((tx) => {
    const m = tx.findRecordById("class_messages", msg.id);
    const r = lib.readJSON(m, "reactions", {});
    const list = [];
    let had = false;
    const old = r[emoji] || [];
    for (let i = 0; i < old.length; i++) {
      if (old[i] === me.id) had = true;
      else list.push(old[i]);
    }
    if (!had) list.push(me.id);
    if (list.length) r[emoji] = list;
    else delete r[emoji];
    m.set("reactions", r);
    tx.save(m);
    out = r;
  });
  return e.json(200, { reactions: out });
}, $apis.requireAuth("users"), $apis.bodyLimit(512));

routerAdd("POST", "/api/shavix/messages/{id}/vote", (e) => {
  const lib = require(`${__hooks}/shavix_lib.js`);
  const me = e.auth;
  const msg = lib.findOrNull(e.app, "class_messages", e.request.pathValue("id"));
  if (!msg || msg.getString("kind") !== "poll") throw new NotFoundError("poll_not_found");
  const cls = lib.mustClass(e.app, msg.getString("class"));
  if (!lib.roleIn(cls, me.id)) throw new ForbiddenError("not_member");
  const p = lib.readJSON(msg, "payload", {});
  if (p.closed === true) throw new ForbiddenError("poll_closed");
  const n = (p.options || []).length;
  const opt = Number(lib.body(e).option);
  if (!(opt >= 0 && opt < n) || Math.floor(opt) !== opt) throw new BadRequestError("bad_option");
  let out = null;
  e.app.runInTransaction((tx) => {
    const m = tx.findRecordById("class_messages", msg.id);
    const v = lib.readJSON(m, "votes", {});
    v[me.id] = opt;
    m.set("votes", v);
    tx.save(m);
    out = v;
  });
  return e.json(200, { votes: out });
}, $apis.requireAuth("users"), $apis.bodyLimit(512));

routerAdd("POST", "/api/shavix/messages/{id}/pin", (e) => {
  const lib = require(`${__hooks}/shavix_lib.js`);
  const msg = lib.findOrNull(e.app, "class_messages", e.request.pathValue("id"));
  if (!msg) throw new NotFoundError("message_not_found");
  const cls = lib.mustClass(e.app, msg.getString("class"));
  if (cls.getString("teacher") !== e.auth.id) throw new ForbiddenError("teacher_only");
  msg.set("pinned", lib.body(e).pinned === true);
  e.app.save(msg);
  return e.json(200, { pinned: msg.getBool("pinned") });
}, $apis.requireAuth("users"), $apis.bodyLimit(512));
