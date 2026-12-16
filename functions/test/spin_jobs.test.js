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
