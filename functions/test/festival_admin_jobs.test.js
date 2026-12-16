const {test} = require("node:test");
const assert = require("node:assert");
const adminApi = require("../festival_admin");
const jobs = require("../festival_jobs");

class FakeDocument {
  constructor(db, collection, id) {
    this.db = db;
    this.collectionName = collection;
    this.id = id;
  }

  get collection() {
    if (!this.db.data.has(this.collectionName)) {
      this.db.data.set(this.collectionName, new Map());
    }
    return this.db.data.get(this.collectionName);
  }

  async get() {
    const data = this.collection.get(this.id);
    return {exists: data !== undefined, data: () => data};
  }

  async create(data) {
    if (this.collection.has(this.id)) {
      const error = new Error("already exists");
      error.code = 6;
      throw error;
    }
    this.collection.set(this.id, data);
  }

  async set(data, options = {}) {
    const previous = this.collection.get(this.id);
    this.collection.set(this.id, options.merge ?
      {...previous, ...data} : data);
  }

  async update(data) {
    if (!this.collection.has(this.id)) throw new Error("document missing");
    this.collection.set(this.id, {...this.collection.get(this.id), ...data});
  }
}

class FakeFirestore {
  constructor() {
    this.data = new Map();
  }

  collection(name) {
    return {doc: (id) => new FakeDocument(this, name, id)};
  }

  async runTransaction(callback) {
    return callback({
      get: (ref) => ref.get(),
      set: (ref, data, options) => ref.set(data, options),
    });
  }
}

test("publishing requires all annual dates or documented skips", async () => {
  const db = new FakeFirestore();
  await assert.rejects(
      adminApi.publishCalendar(db, 2027, "admin"),
      /Complete every annual date or skip/);

  const draft = require("../festival_logic").emptyDraft(2027);
  for (const id of Object.keys(draft.dates)) {
    draft.dates[id] = {
      date: null, skipped: true, reason: "Pending date confirmation",
    };
  }
  await adminApi.saveDraft(db, 2027, draft.dates, "admin");
  const published = await adminApi.publishCalendar(db, 2027, "admin");
  assert.strictEqual(published.year, 2027);
  assert.strictEqual(published.events.length, 12);
  assert.strictEqual(
      db.data.get("festival_drafts").get("2027").status, "published");
});

test("scheduler sends once during India delivery window and records idempotency", async () => {
  const db = new FakeFirestore();
  db.data.set("festival_published", new Map([["2027", {
    events: [{
      id: "new_year",
      date: "2027-01-01",
      nameEn: "New Year",
      greetingEn: "Wishing joy.",
      greetingTa: "வாழ்த்துகள்.",
      notificationEnabled: true,
    }],
  }]]));
  const sent = [];
  const messaging = {send: async (message) => {
    sent.push(message);
    return "message-1";
  }};
  const now = new Date("2027-01-01T02:30:00Z");

  const first = await jobs.dispatchFestivalNotifications(db, messaging, {now});
  const duplicate = await jobs.dispatchFestivalNotifications(db, messaging, {now});
  assert.strictEqual(first.sent, 1);
  assert.strictEqual(duplicate.sent, 0);
  assert.strictEqual(sent.length, 1);
  assert.strictEqual(sent[0].topic, "all_users");
  assert.strictEqual(sent[0].data.type, "festivalGreeting");
  assert.strictEqual(
      db.data.get("festival_notification_logs").get("new_year_2027-01-01")
          .status, "sent");
});

test("scheduler skips undelivered events after noon Asia/Kolkata", async () => {
  const db = new FakeFirestore();
  db.data.set("festival_published", new Map([["2027", {
    events: [{
      id: "new_year", date: "2027-01-01", notificationEnabled: true,
    }],
  }]]));
  db.data.set("festival_notification_logs", new Map([
    ["new_year_2027-01-01", {status: "retryable", attempts: 2}],
  ]));
  const result = await jobs.dispatchFestivalNotifications(db, {
    send: async () => assert.fail("Expired event must not be sent"),
  }, {now: new Date("2027-01-01T06:31:00Z")});

  assert.strictEqual(result.status, "expired");
  assert.strictEqual(
      db.data.get("festival_notification_logs").get("new_year_2027-01-01")
          .status, "skipped");
  assert.strictEqual(
      db.data.get("festival_notification_logs").get("new_year_2027-01-01")
          .reason, "delivery_window_expired");
});

test("topic sync subscribes new tokens and removes replaced tokens only", async () => {
  const calls = [];
  const messaging = {
    subscribeToTopic: async (tokens, topic) => {
      calls.push(["subscribe", tokens, topic]);
      return {successCount: tokens.length, failureCount: 0};
    },
    unsubscribeFromTopic: async (tokens, topic) => {
      calls.push(["unsubscribe", tokens, topic]);
      return {successCount: tokens.length, failureCount: 0};
    },
  };
  await jobs.syncAllUsersTopic(messaging, "old-token", "new-token");
  await jobs.syncAllUsersTopic(messaging, "same-token", "same-token");
  assert.deepStrictEqual(calls, [
    ["unsubscribe", ["old-token"], "all_users"],
    ["subscribe", ["new-token"], "all_users"],
  ]);
});
