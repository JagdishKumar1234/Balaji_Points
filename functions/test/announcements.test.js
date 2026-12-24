const test = require("node:test");
const assert = require("node:assert");
const {
  expiryOf, isLive, expireAnnouncements,
} = require("../announcements");

const ts = (iso) => ({toDate: () => new Date(iso)});
const posted = "2026-12-24T10:00:00Z";

test("an announcement shows for 24 hours from posting", () => {
  const doc = {active: true, createdAt: ts(posted),
    expiresAt: ts("2026-12-25T10:00:00Z")};
  assert.strictEqual(isLive(doc, new Date("2026-12-25T09:59:00Z")), true);
  assert.strictEqual(isLive(doc, new Date("2026-12-25T10:00:00Z")), false);
});

test("an older record with no expiry ends 24 hours after createdAt", () => {
  const doc = {active: true, createdAt: ts(posted), expiresAt: null};
  assert.strictEqual(expiryOf(doc).toISOString(), "2026-12-25T10:00:00.000Z");
  assert.strictEqual(isLive(doc, new Date("2026-12-24T22:00:00Z")), true);
  assert.strictEqual(isLive(doc, new Date("2026-12-26T00:00:00Z")), false);
});

test("a switched-off or undated announcement is not shown", () => {
  assert.strictEqual(isLive({active: false, createdAt: ts(posted)},
      new Date(posted)), false);
  assert.strictEqual(isLive({active: true}, new Date(posted)), false);
});

test("the hourly job switches off only expired announcements", async () => {
  const docs = {
    old: {active: true, createdAt: ts("2026-12-22T10:00:00Z"),
      expiresAt: null},
    fresh: {active: true, createdAt: ts(posted),
      expiresAt: ts("2026-12-25T10:00:00Z")},
  };
  const updates = {};
  const db = {
    collection: (name) => {
      assert.strictEqual(name, "greetings");
      return {
        where: (field, op, value) => {
          assert.deepStrictEqual([field, op, value], ["active", "==", true]);
          return {get: async () => ({docs: Object.entries(docs).map(
              ([id, data]) => ({id, data: () => data,
                ref: {update: async (u) => {
                  updates[id] = u;
                }}}))})};
        },
      };
    },
  };
  const now = new Date("2026-12-24T12:00:00Z");
  const result = await expireAnnouncements(db, now);
  assert.deepStrictEqual(result.expired, ["old"]);
  assert.deepStrictEqual(updates, {old: {active: false, expiredAt: now}});
});
