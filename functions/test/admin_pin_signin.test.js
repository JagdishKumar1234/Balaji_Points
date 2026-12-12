const {test} = require("node:test");
const assert = require("node:assert");
const p = require("../admin_pin_signin");

const salt = "c2FsdHNhbHQ";
const admin = (over = {}) => ({
  id: "9600609121",
  data: {role: "admin", branchId: "erode_main", pinSalt: salt,
    pinHash: p.hashPin("1008", salt), ...over},
});

test("phone is digits only, last 10", () => {
  assert.strictEqual(p.normalizePhone("+91 96006-09121"), "9600609121");
  assert.strictEqual(p.normalizePhone("9600609121"), "9600609121");
});

test("hash matches the app (sha256 of pin::salt)", () => {
  assert.strictEqual(p.hashPin("1234", "abc"),
      require("crypto").createHash("sha256").update("1234::abc").digest("hex"));
});

test("right PIN for a branch admin signs in", () => {
  assert.deepStrictEqual(p.matchAdmin([admin()], "1008"),
      {id: "9600609121", branchId: "erode_main"});
});

test("wrong PIN, member, inactive or no PIN is refused", () => {
  assert.strictEqual(p.matchAdmin([admin()], "1009"), null);
  assert.strictEqual(p.matchAdmin([admin({role: "carpenter"})], "1008"), null);
  assert.strictEqual(p.matchAdmin([admin({role: "super_admin"})], "1008"), null);
  assert.strictEqual(p.matchAdmin([admin({pinHash: undefined})], "1008"), null);
  assert.strictEqual(p.matchAdmin([admin()], "abc"), null);
  assert.strictEqual(p.matchAdmin([], "1008"), null);
});

test("old inactive admin record (as the app uses it) still signs in", () => {
  // Erode's admin: the only record is legacy + inactive, and its
  // migratedToUid wrongly points at the super admin. Sign in as the record
  // itself, never the migration target.
  const erode = admin({legacyAccount: true, active: false,
    migratedToUid: "SUPER_ADMIN_UID"});
  erode.id = "B8Q69u09NUyXq5nsBDjw";
  assert.deepStrictEqual(p.matchAdmin([erode], "1008"),
      {id: "B8Q69u09NUyXq5nsBDjw", branchId: "erode_main"});
});

test("picks the same account as the app: first non-legacy", () => {
  const legacy = admin({legacyAccount: true});
  legacy.id = "old";
  const current = admin();
  assert.strictEqual(p.matchAdmin([legacy, current], "1008").id, "9600609121");
  // A legacy admin doc is not used when a current carpenter doc exists.
  const carpenter = {id: "c1", data: {role: "carpenter"}};
  assert.strictEqual(p.matchAdmin([legacy, carpenter], "1008"), null);
});

test("five wrong PINs lock for 15 minutes", () => {
  let a;
  const now = 1_000_000;
  for (let i = 0; i < p.MAX_FAILURES - 1; i++) a = p.afterFailure(a, now);
  assert.strictEqual(p.isLocked(a, now), false);
  a = p.afterFailure(a, now);
  assert.strictEqual(p.isLocked(a, now), true);
  assert.strictEqual(p.isLocked(a, now + p.LOCK_MINUTES * 60 * 1000 + 1), false);
});

// ── matchMember: a member deleting their own account with their PIN ──
const member = (over = {}) => ({
  id: "9758888477",
  data: {role: "carpenter", branchId: "erode_main", pinSalt: salt,
    pinHash: p.hashPin("3141", salt), ...over},
});

test("matchMember accepts a member with the right PIN", () => {
  const m = p.matchMember([member()], "3141");
  assert.strictEqual(m.id, "9758888477");
  assert.strictEqual(m.data.role, "carpenter");
});

test("matchMember accepts every member role", () => {
  for (const role of ["carpenter", "interior_designer", "architect",
    "engineer"]) {
    assert.ok(p.matchMember([member({role})], "3141"), role);
  }
});

test("matchMember refuses a wrong or malformed PIN", () => {
  assert.strictEqual(p.matchMember([member()], "3142"), null);
  assert.strictEqual(p.matchMember([member()], "31"), null);
  assert.strictEqual(p.matchMember([member()], ""), null);
});

test("matchMember refuses staff, even with the right PIN", () => {
  for (const role of ["admin", "super_admin"]) {
    assert.strictEqual(p.matchMember([member({role})], "3141"), null, role);
  }
});

test("matchMember refuses an account without a PIN", () => {
  assert.strictEqual(
      p.matchMember([member({pinHash: undefined})], "3141"), null);
  assert.strictEqual(p.matchMember([], "3141"), null);
});

test("matchMember picks the non-legacy account like the app", () => {
  const legacy = member({legacyAccount: true});
  legacy.id = "old";
  const current = member({pinHash: p.hashPin("2718", salt)});
  assert.strictEqual(p.matchMember([legacy, current], "2718").id,
      "9758888477");
  assert.strictEqual(p.matchMember([legacy, current], "3141"), null);
});
