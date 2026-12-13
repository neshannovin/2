// =====================================================================
//  Shavix – shared helpers for pb_hooks (loaded with
//  require(`${__hooks}/shavix_lib.js`) INSIDE every handler, because
//  PocketBase JSVM handlers do not share the file-level scope).
// =====================================================================

// Google «Web application» OAuth client (it is not a secret). The Android
// app asks Credential Manager for an ID token whose audience is this id.
const WEB_CLIENT_ID = "572264697200-lg5frf8nvtrb031vhkrb9hr1r4lb1179.apps.googleusercontent.com";

const REACTIONS = ["👍", "❤️", "😂", "😮", "👏", "🔥", "🎉", "💯", "🤔", "🙏"];

// kinds a student may post (everything else is teacher-only)
const STUDENT_KINDS = ["text", "image", "video", "file", "audio", "lesson", "chain_line", "echo_result", "dictation_result"];
const MEDIA_KINDS = ["image", "video", "file", "audio"];
const TEACHER_KINDS = [
  "text", "image", "video", "file", "audio", "lesson",
  "assignment", "poll", "word", "fix", "chain", "echo", "dictation",
  "live", "schedule", "system",
];

function has(arr, v) {
  if (!arr) return false;
  for (let i = 0; i < arr.length; i++) if (arr[i] === v) return true;
  return false;
}

/** Go []string → plain JS array (goja slices are not real arrays). */
function slice(rec, field) {
  const out = [];
  let s = null;
  try { s = rec.getStringSlice(field); } catch (_) { s = null; }
  if (!s) return out;
  for (let i = 0; i < s.length; i++) if (s[i]) out.push(String(s[i]));
  return out;
}

function addId(rec, field, id) {
  const a = slice(rec, field);
  if (!has(a, id)) a.push(id);
  rec.set(field, a);
}

function removeId(rec, field, id) {
  const a = slice(rec, field);
  const out = [];
  for (let i = 0; i < a.length; i++) if (a[i] !== id) out.push(a[i]);
  rec.set(field, out);
}

function readJSON(rec, field, def) {
  try {
    const raw = rec.getString(field);
    if (!raw || raw === "null") return def;
    const v = JSON.parse(raw);
    return v === null || v === undefined ? def : v;
  } catch (_) {
    return def;
  }
}

function body(e) {
  try { return e.requestInfo().body || {}; } catch (_) { return {}; }
}

function query(e, k) {
  try { return String(e.request.url.query().get(k) || ""); } catch (_) { return ""; }
}

function displayName(u) {
  if (!u) return "کاربر";
  const n = String(u.getString("name") || "").trim();
  if (n) return n.slice(0, 80);
  const h = String(u.getString("username") || "").trim();
  return h ? "@" + h : "کاربر شاوکس";
}

/** Public part of a user – NEVER the email. */
function publicUser(u) {
  return {
    id: u.id,
    name: displayName(u),
    username: String(u.getString("username") || ""),
    teacher: u.getString("role") === "teacher",
  };
}

function isTeacherRole(u) {
  return !!u && u.getString("role") === "teacher";
}

function findOrNull(app, col, id) {
  if (!id) return null;
  try { return app.findRecordById(col, id); } catch (_) { return null; }
}

function mustClass(app, id) {
  const c = findOrNull(app, "classes", id);
  if (!c) throw new NotFoundError("class_not_found");
  return c;
}

function roleIn(cls, uid) {
  if (!cls || !uid) return "";
  if (cls.getString("teacher") === uid) return "teacher";
  if (has(slice(cls, "members"), uid)) return "member";
  return "";
}

function hasPersian(s) {
  return /[\u0600-\u06FF\u0750-\u077F\uFB50-\uFDFF\uFE70-\uFEFF]/.test(String(s || ""));
}

function millis(rec, field) {
  try {
    const dt = rec.getDateTime(field);
    if (dt && !dt.isZero()) return dt.time().unixMilli();
  } catch (_) {}
  try {
    const s = String(rec.getString(field) || "");
    if (!s) return 0;
    const t = Date.parse(s.replace(" ", "T"));
    return isNaN(t) ? 0 : t;
  } catch (_) {
    return 0;
  }
}

function genUsername() {
  return "u" + $security.randomStringWithAlphabet(7, "abcdefghijkmnpqrstuvwxyz23456789");
}

function systemMessage(app, cls, text, userId, userName) {
  try {
    const col = app.findCollectionByNameOrId("class_messages");
    const m = new Record(col);
    m.set("class", cls.id);
    if (userId) m.set("sender", userId);
    m.set("sender_name", userName || "");
    m.set("sender_role", "student");
    m.set("kind", "system");
    m.set("text", String(text).slice(0, 400));
    app.save(m);
  } catch (err) {
    console.log("shavix system message failed", err);
  }
}

// Shavix 5.0 – a room of the living worlds (pod / watch / team / dm / beacon)
function newWorldRoom(app, world, kind, title, host, memberIds, names, max, englishOnly, minutes) {
  const col = app.findCollectionByNameOrId("world_rooms");
  const room = new Record(col);
  room.set("world", world);
  room.set("kind", kind);
  room.set("title", String(title || "").slice(0, 80));
  if (host) {
    room.set("host", host.id);
    room.set("host_name", displayName(host));
  }
  room.set("members", memberIds);
  room.set("names", names);
  room.set("max", max);
  room.set("english_only", !!englishOnly);
  room.set("status", "open");
  room.set("chest", []);
  if (minutes > 0) room.set("ends_at", new Date(Date.now() + minutes * 60000).toISOString().replace("T", " "));
  app.save(room);
  return room;
}

module.exports = {
  newWorldRoom,
  WEB_CLIENT_ID,
  REACTIONS,
  STUDENT_KINDS,
  MEDIA_KINDS,
  TEACHER_KINDS,
  has,
  slice,
  addId,
  removeId,
  readJSON,
  body,
  query,
  displayName,
  publicUser,
  isTeacherRole,
  findOrNull,
  mustClass,
  roleIn,
  hasPersian,
  millis,
  genUsername,
  systemMessage,
};
