const {test} = require("node:test");
const assert = require("node:assert");
const jobs = require("../spin_jobs");

class FakeDocument {
  constructor(db, collection, id) {
    this.db = db;
    this.collectionName = collection;
    this.id = id;
  }

  async get() {
    const data = this.db.data.get(this.collectionName)?.get(this.id);
    return {exists: data !== undefined, data: () => data};
  }

  async create(data) {
    const collection = this.db.collectionData(this.collectionName);
    if (collection.has(this.id)) {
      const error = new Error("already exists");
      error.code = 6;
      throw error;
    }
    collection.set(this.id, data);
  }

  async set(data, options = {}) {
    const collection = this.db.collectionData(this.collectionName);
    const previous = collection.get(this.id);
    collection.set(this.id, options.merge ? {...previous, ...data} : data);
  }

  async update(data) {
    const collection = this.db.collectionData(this.collectionName);
    collection.set(this.id, {...collection.get(this.id), ...data});
  }
}

/** Records every multicast; every token succeeds. */
class FakeMessaging {
  constructor() {
    this.sent = [];
  }

  async sendEachForMulticast(msg) {
    this.sent.push(msg);
    return {successCount: msg.tokens.length, failureCount: 0,
      responses: msg.tokens.map(() => ({success: true}))};
  }
}

class FakeQuery {
  constructor(db, collection, filters = []) {
    this.db = db;
    this.collectionName = collection;
    this.filters = filters;
  }

  where(field, operator, value) {
    assert.strictEqual(operator, "==");
    return new FakeQuery(this.db, this.collectionName, [
      ...this.filters, [field, value],
    ]);
  }

  async get() {
    const docs = [...this.db.collectionData(this.collectionName)]
        .filter(([, data]) => this.filters.every(([field, value]) =>
          data[field] === value))
        .map(([id, data]) => ({
          id,
          data: () => data,
          ref: new FakeDocument(this.db, this.collectionName, id),
        }));
    return {docs};
  }

  doc(id) {
    return new FakeDocument(this.db, this.collectionName, id);
  }
}

class FakeFirestore {
  constructor() {
    this.data = new Map();
  }

  collectionData(name) {
    if (!this.data.has(name)) this.data.set(name, new Map());
    return this.data.get(name);
  }

  collection(name) {
    return new FakeQuery(this, name);
  }

  async runTransaction(callback) {
    return callback({
      get: (ref) => ref.get(),
      create: (ref, data) => ref.create(data),
      set: (ref, data) => ref.set(data),
    });
  }
}

test("server draw records skips below five and creates one winner at threshold", async () => {
  const db = new FakeFirestore();
  const date = "2026-12-15";
  for (let i = 1; i <= 4; i++) {
    await db.collection("users").doc(`c${i}`).set({
      branchId: "b1",
      role: "carpenter",
      profile_verified: true,
      firstName: `Member ${i}`,
    });
    await db.collection("bills").doc(`bill${i}`).set({
      branchId: "b1",
      carpenterId: `c${i}`,
      status: "approved",
      approvedDate: date,
      amount: 100,
    });
  }

  const skipped = await jobs.conductSpin(db, {
    branchId: "b1", group: "trade", date, minEligible: 5,
    source: "manual", actorId: "admin1",
  });
  assert.deepStrictEqual(skipped, {
    status: "skipped",
    reason: "minimum_not_met",
    eligibleCount: 4,
    minEligible: 5,
  });
  assert.strictEqual(db.collectionData("daily_winners").size, 0);

  await db.collection("users").doc("c5").set({
    branchId: "b1",
    role: "interior_designer",
    profile_verified: true,
    firstName: "Member 5",
  });
  await db.collection("bills").doc("bill5").set({
    branchId: "b1",
    carpenterId: "c5",
    status: "approved",
    approvedDate: date,
    amount: 100,
  });

  const drawn = await jobs.conductSpin(db, {
    branchId: "b1", group: "trade", date, minEligible: 5,
    source: "manual", actorId: "admin1",
  });
  assert.strictEqual(drawn.status, "completed");
  assert.strictEqual(drawn.winner.eligibleCount, 5);
  assert.ok(drawn.winner.carpenterName.startsWith("Member"));
  assert.strictEqual("prizeName" in drawn.winner, false);
  assert.strictEqual("prizeId" in drawn.winner, false);

  const duplicate = await jobs.conductSpin(db, {
    branchId: "b1", group: "trade", date, minEligible: 5,
    source: "manual", actorId: "admin1",
  });
  assert.deepStrictEqual(duplicate, {status: "already_drawn"});
  assert.strictEqual(db.collectionData("daily_winners").size, 1);
  assert.strictEqual(db.collectionData("daily_prize_winners").size, 1);
  assert.strictEqual(db.collectionData("spin_results").size, 1);
  assert.strictEqual(db.collectionData("spin_eligibility")
      .get("b1_trade_2026-12-15").eligibleCount, 5);
});

/**
 * Two branches with members who qualify today, and an admin each.
 * @param {number} perBranch - Qualified carpenters per branch.
 * @return {Promise<FakeFirestore>} The database.
 */
async function twoBranches(perBranch = 1) {
  const db = new FakeFirestore();
  const date = "2026-12-15";
  for (const b of ["b1", "b2"]) {
    await db.collection("branches").doc(b).set({isActive: true});
    await db.collection("users").doc(`${b}_admin`).set({
      branchId: b, role: "admin", fcmToken: `${b}_tAdmin`});
    for (let i = 1; i <= perBranch; i++) {
      await db.collection("users").doc(`${b}_c${i}`).set({
        branchId: b, role: "carpenter", profile_verified: true,
        firstName: `Member ${b}${i}`, fcmToken: `${b}_t${i}`,
      });
      await db.collection("bills").doc(`${b}_bill${i}`).set({
        branchId: b, carpenterId: `${b}_c${i}`, status: "approved",
        approvedDate: date, amount: 100,
      });
    }
  }
  return db;
}

test("each branch's automatic draw runs at that branch's own time", async () => {
  const db = await twoBranches(3);
  await db.collection("spin_settings").doc("b2").set({
    spinTime: "20:00",
    trade: {enabled: true, mode: "automatic", minEligible: 3},
  });
  // 21:30 IST: b1 has no record of its own (defaults: 21:30, minimum 3).
  const at2130 = await jobs.runScheduledDraws(db,
      {now: new Date("2026-12-15T16:00:00Z")});
  assert.deepStrictEqual(at2130.map((o) => `${o.branchId}:${o.group}:${o.status}`),
      ["b1:trade:completed"]);
  // 20:00 IST: only b2.
  const at2000 = await jobs.runScheduledDraws(db,
      {now: new Date("2026-12-15T14:30:00Z")});
  assert.deepStrictEqual(at2000.map((o) => `${o.branchId}:${o.status}`),
      ["b2:completed"]);
});

test("a group drawn by hand earlier is not drawn or skipped again", async () => {
  const db = await twoBranches(3);
  const manual = await jobs.conductSpin(db, {branchId: "b1", group: "trade",
    date: "2026-12-15", minEligible: 3, source: "manual", actorId: "a"});
  assert.strictEqual(manual.status, "completed");
  // A bill is rejected afterwards: below the minimum, yet still no skip.
  await db.collection("bills").doc("b1_bill3").set({status: "rejected"});
  const messaging = new FakeMessaging();
  const auto = await jobs.runScheduledDraws(db, {branchIds: ["b1"],
    now: new Date("2026-12-15T16:00:00Z"), messaging});
  assert.deepStrictEqual(auto.map((o) => o.status), ["already_drawn"]);
  assert.strictEqual(messaging.sent.length, 0);
  assert.strictEqual([...db.collectionData("spin_history").keys()]
      .some((k) => k.includes("skip")), false);
});

test("admins hear when an automatic draw could not run, once", async () => {
  const db = await twoBranches(2); // minimum 3 by default
  const messaging = new FakeMessaging();
  const opts = {branchIds: ["b1"], now: new Date("2026-12-15T16:00:00Z"),
    messaging};
  const out = await jobs.runScheduledDraws(db, opts);
  assert.strictEqual(out[0].reason, "minimum_not_met");
  assert.strictEqual(messaging.sent.length, 1);
  assert.deepStrictEqual(messaging.sent[0].tokens, ["b1_tAdmin"]);
  assert.match(messaging.sent[0].notification.body, /Only 2 qualified/);
  const log = db.collectionData("notification_logs")
      .get("spinSkipped_b1_trade_2026-12-15");
  assert.strictEqual(log.type, "spinResultAdmin");
  assert.strictEqual(log.branchId, "b1");
  await jobs.runScheduledDraws(db, opts);
  assert.strictEqual(messaging.sent.length, 1, "not twice");
});

test("winner push: winner, all 4 roles of the branch, and its admins", async () => {
  const db = await twoBranches(2);
  await db.collection("users").doc("b1_arch").set({branchId: "b1",
    role: "architect", profile_verified: true, fcmToken: "b1_tArch"});
  const rec = {branchId: "b1", group: "trade", date: "2026-12-15",
    carpenterId: "b1_c1", carpenterName: "Member b11", eligibleCount: 2};
  const messaging = new FakeMessaging();
  const res = await jobs.notifySpinResult(db, messaging,
      "b1_trade_2026-12-15", rec);
  assert.deepStrictEqual({winner: res.winner, others: res.others,
    admins: res.admins}, {winner: 1, others: 2, admins: 1});
  const tokens = messaging.sent.map((m) => m.tokens.sort().join(","));
  assert.deepStrictEqual(tokens, ["b1_t1", "b1_t2,b1_tArch", "b1_tAdmin"]);

  const logs = db.collectionData("notification_logs");
  const shared = logs.get("spinResult_b1_trade_2026-12-15");
  assert.strictEqual(shared.branchId, "b1");
  assert.strictEqual(shared.userId, undefined, "one record for the branch");
  assert.deepStrictEqual(shared.excludeUserIds, ["b1_c1"]);
  assert.strictEqual(logs.get("spinResultAdmin_b1_trade_2026-12-15").type,
      "spinResultAdmin");
  assert.strictEqual(logs.get("spinWin_b1_trade_2026-12-15").userId, "b1_c1");

  const again = await jobs.notifySpinResult(db, messaging,
      "b1_trade_2026-12-15", rec);
  assert.strictEqual(again.duplicate, true);
  assert.strictEqual(messaging.sent.length, 3, "a retried trigger sends nothing");
});

test("admin reminder 30 minutes before each branch's draw time", async () => {
  const db = await twoBranches(2);
  await db.collection("bills").doc("b1_wait").set({branchId: "b1",
    status: "pending", createdAt: new Date("2026-12-15T12:00:00Z")});
  const messaging = new FakeMessaging();
  // 20:55 IST: too early.
  assert.deepStrictEqual(await jobs.sendSpinReminders(db, messaging,
      {now: new Date("2026-12-15T15:25:00Z")}), []);
  // 21:00 IST: both branches (default draw 21:30).
  const out = await jobs.sendSpinReminders(db, messaging,
      {now: new Date("2026-12-15T15:30:00Z")});
  assert.deepStrictEqual(out.map((o) => o.branchId), ["b1", "b2"]);
  const b1 = messaging.sent[0];
  assert.deepStrictEqual(b1.tokens, ["b1_tAdmin"]);
  assert.strictEqual(b1.notification.title, "🎡 Daily spin at 9:30 PM");
  assert.match(b1.notification.body,
      /Carpenter & Interior: 2 qualified \(min 3\)/);
  assert.match(b1.notification.body, /1 bill is waiting for approval/);
  assert.match(b1.notification.body, /Spin now, or it draws automatically/);
  assert.strictEqual(db.collectionData("notification_logs")
      .get("spinReminder_b1_2026-12-15").type, "spinReminder");
  // Once a day.
  await jobs.sendSpinReminders(db, messaging,
      {now: new Date("2026-12-15T15:30:00Z")});
  assert.strictEqual(messaging.sent.length, 2);
  // Sundays have no draw, so no reminder.
  assert.deepStrictEqual(await jobs.sendSpinReminders(db, messaging,
      {now: new Date("2026-12-13T15:30:00Z")}), []);
});

test("the 9 PM bill reminder skips a branch the spin reminder covers", async () => {
  const db = await twoBranches(1);
  for (const b of ["b1", "b2"]) {
    await db.collection("bills").doc(`${b}_wait`).set({branchId: b,
      status: "pending", createdAt: new Date("2026-12-15T12:00:00Z")});
  }
  await db.collection("spin_settings").doc("b2").set({spinTime: "19:00"});
  const out = await jobs.sendPendingBillReminders(db, new FakeMessaging(),
      {now: new Date("2026-12-15T15:30:00Z")}); // 21:00 IST
  assert.deepStrictEqual(out.map((o) => o.branchId), ["b2"]);
});

test("without a record of its own a branch uses the defaults", async () => {
  const settings = await jobs.loadBranchSettings(new FakeFirestore(), "b9");
  assert.deepStrictEqual(settings, {
    spinTime: "21:30",
    trade: {enabled: true, mode: "automatic", minEligible: 3},
    professional: {enabled: true, mode: "manual", minEligible: 3},
    rewardMode: "none",
  });
});
