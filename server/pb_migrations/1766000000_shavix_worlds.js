/// <reference path="../pb_data/types.d.ts" />
// =====================================================================
//  Shavix 5.0 – «جهان‌های زنده» (living worlds) on PocketBase 0.23+
//
//  world_presence   one row per signed-in user: the world + camp they
//                   are in right now (heartbeat every ~45 s)
//  world_requests   chat / study / duel / wave / friend requests between
//                   travellers (always need the other side to accept)
//  world_rooms      study pods, watch parties, team rooms, beacons (the
//                   question lantern of a world) and accepted 1:1 chats
//  world_messages   messages of a room
//  world_notes      «کپسول زمان» – tips left in a world for later travellers
//  world_reports    reports of bad behaviour (only superusers can read)
//
//  Every change that needs validation goes through the routes in
//  pb_hooks/shavix_worlds.pb.js; the API rules below only allow reading
//  (and posting messages into rooms you are a member of).
// =====================================================================

migrate((app) => {
  const users = app.findCollectionByNameOrId("users");
  const AUTH = "@request.auth.id != ''";

  // ------------------------------------------------------------ presence
  const presence = new Collection({
    type: "base",
    name: "world_presence",
    listRule: AUTH,
    viewRule: AUTH,
    createRule: null,
    updateRule: null,
    deleteRule: "@request.auth.id != '' && user = @request.auth.id",
    fields: [
      { name: "user", type: "relation", required: true, collectionId: users.id, maxSelect: 1, cascadeDelete: true },
      { name: "name", type: "text", max: 80 },
      { name: "username", type: "text", max: 24 },
      { name: "avatar", type: "text", max: 16 },
      { name: "level", type: "number", min: 0, max: 10, onlyInt: true },
      { name: "world", type: "text", max: 24 },
      { name: "spot", type: "number", min: 0, max: 20, onlyInt: true },
      { name: "status", type: "text", max: 60 },
      { name: "wxp", type: "number", min: 0, onlyInt: true },
      { name: "week", type: "number", min: 0, onlyInt: true },
      { name: "mentor", type: "bool" },
      { name: "created", type: "autodate", onCreate: true, onUpdate: false },
      { name: "updated", type: "autodate", onCreate: true, onUpdate: true },
    ],
    indexes: [
      "CREATE UNIQUE INDEX idx_wpres_user ON world_presence (user)",
      "CREATE INDEX idx_wpres_world_updated ON world_presence (world, updated)",
    ],
  });
  app.save(presence);

  // ------------------------------------------------------------ requests
  const requests = new Collection({
    type: "base",
    name: "world_requests",
    listRule: "@request.auth.id != '' && (from = @request.auth.id || to = @request.auth.id)",
    viewRule: "@request.auth.id != '' && (from = @request.auth.id || to = @request.auth.id)",
    createRule: null,
    updateRule: null,
    deleteRule: null,
    fields: [
      { name: "from", type: "relation", required: true, collectionId: users.id, maxSelect: 1, cascadeDelete: true },
      { name: "to", type: "relation", required: true, collectionId: users.id, maxSelect: 1, cascadeDelete: true },
      { name: "from_name", type: "text", max: 80 },
      { name: "from_avatar", type: "text", max: 16 },
      { name: "to_name", type: "text", max: 80 },
      { name: "kind", type: "select", required: true, maxSelect: 1, values: ["chat", "study", "duel", "wave", "friend"] },
      { name: "world", type: "text", max: 24 },
      { name: "status", type: "select", required: true, maxSelect: 1, values: ["pending", "accepted", "declined", "cancelled", "done"] },
      { name: "note", type: "text", max: 200 },
      { name: "payload", type: "json", maxSize: 20000 },
      { name: "room", type: "text", max: 20 },
      { name: "created", type: "autodate", onCreate: true, onUpdate: false },
      { name: "updated", type: "autodate", onCreate: true, onUpdate: true },
    ],
    indexes: [
      "CREATE INDEX idx_wreq_to_status ON world_requests (to, status)",
      "CREATE INDEX idx_wreq_from_status ON world_requests (from, status)",
    ],
  });
  app.save(requests);

  // ------------------------------------------------------------ rooms
  const rooms = new Collection({
    type: "base",
    name: "world_rooms",
    listRule: "@request.auth.id != '' && (kind != 'dm' || members ?= @request.auth.id)",
    viewRule: "@request.auth.id != '' && (kind != 'dm' || members ?= @request.auth.id)",
    createRule: null,
    updateRule: null,
    deleteRule: null,
    fields: [
      { name: "world", type: "text", max: 24 },
      { name: "kind", type: "select", required: true, maxSelect: 1, values: ["pod", "watch", "team", "dm", "beacon"] },
      { name: "title", type: "text", max: 80 },
      { name: "host", type: "relation", collectionId: users.id, maxSelect: 1, cascadeDelete: false },
      { name: "host_name", type: "text", max: 80 },
      { name: "members", type: "relation", collectionId: users.id, maxSelect: 50, cascadeDelete: false },
      { name: "names", type: "json", maxSize: 20000 },
      { name: "max", type: "number", min: 2, max: 50, onlyInt: true },
      { name: "english_only", type: "bool" },
      { name: "ends_at", type: "date" },
      { name: "status", type: "select", maxSelect: 1, values: ["open", "closed"] },
      { name: "chest", type: "json", maxSize: 20000 },
      { name: "created", type: "autodate", onCreate: true, onUpdate: false },
      { name: "updated", type: "autodate", onCreate: true, onUpdate: true },
    ],
    indexes: [
      "CREATE INDEX idx_wroom_world_status ON world_rooms (world, status)",
    ],
  });
  app.save(rooms);

  // ------------------------------------------------------------ messages
  const MEMBER = "@request.auth.id != '' && (room.members ?= @request.auth.id || room.kind = 'beacon')";
  const messages = new Collection({
    type: "base",
    name: "world_messages",
    listRule: MEMBER,
    viewRule: MEMBER,
    createRule: MEMBER + " && user = @request.auth.id",
    updateRule: null,
    deleteRule: "@request.auth.id != '' && (user = @request.auth.id || room.host = @request.auth.id)",
    fields: [
      { name: "room", type: "relation", required: true, collectionId: rooms.id, maxSelect: 1, cascadeDelete: true },
      { name: "user", type: "relation", required: true, collectionId: users.id, maxSelect: 1, cascadeDelete: true },
      { name: "name", type: "text", max: 80 },
      { name: "avatar", type: "text", max: 16 },
      { name: "mentor", type: "bool" },
      { name: "kind", type: "select", maxSelect: 1, values: ["text", "word", "question", "answer", "system"] },
      { name: "text", type: "text", required: true, max: 500 },
      { name: "reply_to", type: "text", max: 20 },
      { name: "created", type: "autodate", onCreate: true, onUpdate: false },
      { name: "updated", type: "autodate", onCreate: true, onUpdate: true },
    ],
    indexes: [
      "CREATE INDEX idx_wmsg_room_created ON world_messages (room, created)",
    ],
  });
  app.save(messages);

  // ------------------------------------------------------------ notes (time capsules)
  const notes = new Collection({
    type: "base",
    name: "world_notes",
    listRule: AUTH,
    viewRule: AUTH,
    createRule: null,
    updateRule: null,
    deleteRule: "@request.auth.id != '' && user = @request.auth.id",
    fields: [
      { name: "world", type: "text", required: true, max: 24 },
      { name: "spot", type: "number", min: 0, max: 20, onlyInt: true },
      { name: "user", type: "relation", required: true, collectionId: users.id, maxSelect: 1, cascadeDelete: true },
      { name: "name", type: "text", max: 80 },
      { name: "avatar", type: "text", max: 16 },
      { name: "text", type: "text", required: true, max: 280 },
      { name: "likes", type: "number", min: 0, onlyInt: true },
      { name: "liked", type: "relation", collectionId: users.id, maxSelect: 5000, cascadeDelete: false },
      { name: "created", type: "autodate", onCreate: true, onUpdate: false },
      { name: "updated", type: "autodate", onCreate: true, onUpdate: true },
    ],
    indexes: [
      "CREATE INDEX idx_wnote_world ON world_notes (world, created)",
    ],
  });
  app.save(notes);

  // ------------------------------------------------------------ reports
  const reports = new Collection({
    type: "base",
    name: "world_reports",
    listRule: null,
    viewRule: null,
    createRule: null,
    updateRule: null,
    deleteRule: null,
    fields: [
      { name: "reporter", type: "relation", required: true, collectionId: users.id, maxSelect: 1, cascadeDelete: true },
      { name: "target", type: "relation", required: true, collectionId: users.id, maxSelect: 1, cascadeDelete: true },
      { name: "reason", type: "text", max: 300 },
      { name: "context", type: "text", max: 1000 },
      { name: "created", type: "autodate", onCreate: true, onUpdate: false },
    ],
  });
  app.save(reports);
}, (app) => {
  for (const name of ["world_reports", "world_notes", "world_messages", "world_rooms", "world_requests", "world_presence"]) {
    try { app.delete(app.findCollectionByNameOrId(name)); } catch (_) {}
  }
});
