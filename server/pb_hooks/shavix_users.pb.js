/// <reference path="../pb_data/types.d.ts" />
// =====================================================================
//  users: role lock, private email, unique username, teacher search
// =====================================================================

// A user can never give themselves a role (only superusers can).
onRecordCreateRequest((e) => {
  if (!e.hasSuperuserAuth()) {
    if (e.record.collection().fields.getByName("role")) e.record.set("role", "");
    e.record.set("emailVisibility", false);
    const u = String(e.record.getString("username") || "").trim().toLowerCase().replace(/^@/, "");
    e.record.set("username", u);
  }
  e.next();
}, "users");

onRecordUpdateRequest((e) => {
  if (!e.hasSuperuserAuth()) {
    const orig = e.record.original();
    if (e.record.collection().fields.getByName("role") && String(e.record.getString("role")) !== String(orig.getString("role"))) {
      throw new ForbiddenError("role_locked");
    }
    e.record.set("emailVisibility", false);
    const u = String(e.record.getString("username") || "").trim().toLowerCase().replace(/^@/, "");
    e.record.set("username", u);
  }
  e.next();
}, "users");

// every account gets a handle (also accounts created by the browser OAuth2 flow)
onRecordCreate((e) => {
  const lib = require(`${__hooks}/shavix_lib.js`);
  if (!e.record.getString("username")) e.record.set("username", lib.genUsername());
  e.next();
}, "users");

// GET /api/shavix/users/search?q=   (teachers only)  → [{id,name,username}]
// Matches name or username. Email is never searchable or returned.
routerAdd("GET", "/api/shavix/users/search", (e) => {
  const lib = require(`${__hooks}/shavix_lib.js`);
  const auth = e.auth;
  if (!auth) throw new UnauthorizedError();
  if (!lib.isTeacherRole(auth)) throw new ForbiddenError("teachers_only");
  const q = lib.query(e, "q").trim().replace(/^@/, "").slice(0, 40);
  if (q.length < 2) return e.json(200, { items: [] });
  const recs = e.app.findRecordsByFilter(
    "users",
    "(name ~ {:q} || username ~ {:q}) && id != {:me}",
    "name",
    20,
    0,
    { q: q, me: auth.id },
  );
  const items = [];
  for (let i = 0; i < recs.length; i++) items.push(lib.publicUser(recs[i]));
  return e.json(200, { items: items });
}, $apis.requireAuth("users"));

// GET /api/shavix/me/username-free?u=   → {free: bool}
routerAdd("GET", "/api/shavix/me/username-free", (e) => {
  const lib = require(`${__hooks}/shavix_lib.js`);
  const u = lib.query(e, "u").trim().toLowerCase().replace(/^@/, "");
  if (!/^[a-z0-9_]{3,24}$/.test(u)) return e.json(200, { free: false, valid: false });
  let taken = false;
  try {
    const r = e.app.findFirstRecordByData("users", "username", u);
    taken = !!r && r.id !== e.auth.id;
  } catch (_) {
    taken = false;
  }
  return e.json(200, { free: !taken, valid: true });
}, $apis.requireAuth("users"));
