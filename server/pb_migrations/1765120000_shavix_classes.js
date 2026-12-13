/// <reference path="../pb_data/types.d.ts" />
// =====================================================================
//  Shavix 4.2 – «کلاس‌ها» (Telegram-like classes) on PocketBase 0.23+
//
//  users            + username (unique, optional, a-z 0-9 _)
//  classes          one class (teacher, members, muted, permissions)
//  class_messages   chat + special class cards (word, poll, fix …)
//  class_requests   invites (teacher → student) and join requests
//  class_submissions homework answers of class assignments
//
//  Access rules are deliberately narrow; everything that changes
//  membership (invite / approve / kick / mute / react / vote / pin)
//  goes through the custom routes in pb_hooks/shavix_classes.pb.js,
//  which run with full validation on the server.
// =====================================================================

migrate((app) => {
  // (kept inside the callback: JSVM callbacks do not share file-level scope)
  const MEMBER_OF_CLASS = "@request.auth.id != '' && (class.teacher = @request.auth.id || class.members ?= @request.auth.id)";
  const users = app.findCollectionByNameOrId("users");

  // ------------------------------------------------------------ users.username
  if (!users.fields.getByName("username")) {
    users.fields.add(new TextField({
      name: "username",
      max: 24,
      pattern: "^[a-z0-9_]{3,24}$",
    }));
  }
  users.addIndex("idx_users_username_unique", true, "username", "username != ''");
  app.save(users);

  // give every existing account a random handle (they can change it later)
  const alphabet = "abcdefghijkmnpqrstuvwxyz23456789";
  const existing = app.findAllRecords("users");
  for (let i = 0; i < existing.length; i++) {
    const u = existing[i];
    if (u.getString("username")) continue;
    u.set("username", "u" + $security.randomStringWithAlphabet(7, alphabet));
    try { app.save(u); } catch (err) { console.log("username backfill failed for", u.id, err); }
  }

  // ------------------------------------------------------------ classes
  const classes = new Collection({
    type: "base",
    name: "classes",
    listRule: "@request.auth.id != '' && (teacher = @request.auth.id || members ?= @request.auth.id)",
    viewRule: "@request.auth.id != '' && (teacher = @request.auth.id || members ?= @request.auth.id)",
    createRule: "@request.auth.id != '' && @request.auth.role = 'teacher' && teacher = @request.auth.id",
    updateRule: "@request.auth.id != '' && teacher = @request.auth.id",
    deleteRule: "@request.auth.id != '' && teacher = @request.auth.id",
    fields: [
      { name: "name", type: "text", required: true, min: 2, max: 60 },
      { name: "handle", type: "text", required: true, min: 4, max: 24, pattern: "^[a-z][a-z0-9_]{3,23}$" },
      { name: "description", type: "text", max: 500 },
      { name: "emoji", type: "text", max: 16 },
      { name: "teacher", type: "relation", required: true, collectionId: users.id, maxSelect: 1, cascadeDelete: true },
      { name: "teacher_name", type: "text", max: 80 },
      { name: "members", type: "relation", collectionId: users.id, maxSelect: 2000, cascadeDelete: false },
      { name: "muted", type: "relation", collectionId: users.id, maxSelect: 2000, cascadeDelete: false },
      { name: "allow_chat", type: "bool" },
      { name: "allow_files", type: "bool" },
      { name: "allow_reactions", type: "bool" },
      { name: "english_only", type: "bool" },
      { name: "join_mode", type: "select", maxSelect: 1, values: ["request", "closed"] },
      { name: "slow_mode", type: "number", min: 0, max: 600, onlyInt: true },
      { name: "live_at", type: "date" },
      { name: "next_session", type: "date" },
      { name: "next_topic", type: "text", max: 120 },
      { name: "last_at", type: "date" },
      { name: "last_preview", type: "text", max: 160 },
      { name: "created", type: "autodate", onCreate: true, onUpdate: false },
      { name: "updated", type: "autodate", onCreate: true, onUpdate: true },
    ],
    indexes: [
      "CREATE UNIQUE INDEX idx_classes_handle ON classes (handle)",
      "CREATE INDEX idx_classes_teacher ON classes (teacher)",
    ],
  });
  app.save(classes);

  // ------------------------------------------------------------ class_messages
  const messages = new Collection({
    type: "base",
    name: "class_messages",
    listRule: MEMBER_OF_CLASS,
    viewRule: MEMBER_OF_CLASS,
    // membership is checked here; mute, chat/file permissions, English-only,
    // slow mode and allowed kinds are enforced by the create hook
    createRule: MEMBER_OF_CLASS,
    // only the author can edit (the hook limits WHICH fields)
    updateRule: "@request.auth.id != '' && sender = @request.auth.id",
    deleteRule: "@request.auth.id != '' && (sender = @request.auth.id || class.teacher = @request.auth.id)",
    fields: [
      { name: "class", type: "relation", required: true, collectionId: classes.id, maxSelect: 1, cascadeDelete: true },
      { name: "sender", type: "relation", collectionId: users.id, maxSelect: 1, cascadeDelete: false },
      { name: "sender_name", type: "text", max: 80 },
      { name: "sender_avatar", type: "text", max: 16 },
      { name: "sender_role", type: "select", maxSelect: 1, values: ["teacher", "student"] },
      {
        name: "kind", type: "select", maxSelect: 1, required: true, values: [
          "text", "image", "video", "file", "audio", "lesson",
          "assignment", "poll", "word", "fix", "chain", "chain_line",
          "echo", "echo_result", "dictation", "dictation_result",
          "live", "schedule", "system",
        ],
      },
      { name: "text", type: "text", max: 4000 },
      {
        name: "file", type: "file", maxSelect: 1, maxSize: 52428800, protected: true,
        thumbs: ["480x0", "120x120"],
      },
      { name: "file_name", type: "text", max: 200 },
      { name: "file_size", type: "number", min: 0, onlyInt: true },
      { name: "mime", type: "text", max: 120 },
      { name: "payload", type: "json", maxSize: 1500000 },
      { name: "reactions", type: "json", maxSize: 60000 },
      { name: "votes", type: "json", maxSize: 200000 },
      { name: "pinned", type: "bool" },
      { name: "edited", type: "bool" },
      { name: "reply_preview", type: "text", max: 300 },
      { name: "created", type: "autodate", onCreate: true, onUpdate: false },
      { name: "updated", type: "autodate", onCreate: true, onUpdate: true },
    ],
    indexes: [
      "CREATE INDEX idx_cmsg_class_created ON class_messages (class, created)",
      "CREATE INDEX idx_cmsg_kind ON class_messages (kind)",
    ],
  });
  app.save(messages);

  // self relation (reply) – added after the collection exists
  const m2 = app.findCollectionByNameOrId("class_messages");
  m2.fields.add(new RelationField({ name: "reply_to", collectionId: m2.id, maxSelect: 1, cascadeDelete: false }));
  app.save(m2);

  // ------------------------------------------------------------ class_requests
  const requests = new Collection({
    type: "base",
    name: "class_requests",
    listRule: "@request.auth.id != '' && (user = @request.auth.id || class.teacher = @request.auth.id)",
    viewRule: "@request.auth.id != '' && (user = @request.auth.id || class.teacher = @request.auth.id)",
    createRule: null, // custom routes only
    updateRule: null,
    deleteRule: null,
    fields: [
      { name: "class", type: "relation", required: true, collectionId: classes.id, maxSelect: 1, cascadeDelete: true },
      { name: "user", type: "relation", required: true, collectionId: users.id, maxSelect: 1, cascadeDelete: true },
      { name: "by", type: "relation", collectionId: users.id, maxSelect: 1, cascadeDelete: false },
      { name: "kind", type: "select", required: true, maxSelect: 1, values: ["invite", "request"] },
      { name: "status", type: "select", required: true, maxSelect: 1, values: ["pending", "accepted", "declined", "cancelled"] },
      { name: "note", type: "text", max: 200 },
      { name: "user_name", type: "text", max: 80 },
      { name: "user_username", type: "text", max: 24 },
      { name: "class_name", type: "text", max: 60 },
      { name: "class_handle", type: "text", max: 24 },
      { name: "teacher_name", type: "text", max: 80 },
      { name: "created", type: "autodate", onCreate: true, onUpdate: false },
      { name: "updated", type: "autodate", onCreate: true, onUpdate: true },
    ],
    indexes: [
      "CREATE INDEX idx_creq_class_status ON class_requests (class, status)",
      "CREATE INDEX idx_creq_user_status ON class_requests (user, status)",
    ],
  });
  app.save(requests);

  // ------------------------------------------------------------ class_submissions
  const msgs = app.findCollectionByNameOrId("class_messages");
  const subs = new Collection({
    type: "base",
    name: "class_submissions",
    listRule: "@request.auth.id != '' && (student = @request.auth.id || class.teacher = @request.auth.id)",
    viewRule: "@request.auth.id != '' && (student = @request.auth.id || class.teacher = @request.auth.id)",
    createRule: "@request.auth.id != '' && student = @request.auth.id && class.members ?= @request.auth.id",
    updateRule: "@request.auth.id != '' && ((student = @request.auth.id && graded = false) || class.teacher = @request.auth.id)",
    deleteRule: "@request.auth.id != '' && class.teacher = @request.auth.id",
    fields: [
      { name: "class", type: "relation", required: true, collectionId: classes.id, maxSelect: 1, cascadeDelete: true },
      { name: "message", type: "relation", required: true, collectionId: msgs.id, maxSelect: 1, cascadeDelete: true },
      { name: "student", type: "relation", required: true, collectionId: users.id, maxSelect: 1, cascadeDelete: true },
      { name: "student_name", type: "text", max: 80 },
      { name: "aid", type: "text", max: 40 },
      { name: "title", type: "text", max: 200 },
      { name: "score", type: "number" },
      { name: "total", type: "number" },
      { name: "result", type: "json", maxSize: 3000000 },
      { name: "feedback", type: "json", maxSize: 3000000 },
      { name: "graded", type: "bool" },
      { name: "created", type: "autodate", onCreate: true, onUpdate: false },
      { name: "updated", type: "autodate", onCreate: true, onUpdate: true },
    ],
    indexes: [
      "CREATE UNIQUE INDEX idx_csub_msg_student ON class_submissions (message, student)",
      "CREATE INDEX idx_csub_class ON class_submissions (class)",
    ],
  });
  app.save(subs);
}, (app) => {
  for (const name of ["class_submissions", "class_requests", "class_messages", "classes"]) {
    try { app.delete(app.findCollectionByNameOrId(name)); } catch (_) {}
  }
  try {
    const users = app.findCollectionByNameOrId("users");
    users.removeIndex("idx_users_username_unique");
    users.fields.removeByName("username");
    app.save(users);
  } catch (_) {}
});
