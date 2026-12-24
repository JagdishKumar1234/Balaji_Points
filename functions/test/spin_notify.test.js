const {test} = require("node:test");
const assert = require("node:assert");
const s = require("../spin_notify");

const member = (role, token, extra = {}) => ({role, fcmToken: token,
  profile_verified: true, ...extra});

test("roles map to groups; old accounts with no role are carpenters", () => {
  assert.strictEqual(s.groupOfRole("carpenter"), "trade");
  assert.strictEqual(s.groupOfRole("interior_designer"), "trade");
  assert.strictEqual(s.groupOfRole(""), "trade");
  assert.strictEqual(s.groupOfRole("Architect"), "professional");
  assert.strictEqual(s.groupOfRole("engineer"), "professional");
  assert.strictEqual(s.groupOfRole("admin"), null);
});

test("winner, members and admins get the winner's name, never a prize", () => {
  const m = s.winnerMessages({carpenterName: "Kavya", prizeName: "Hammer",
    group: "trade", eligibleCount: 4});
  assert.match(m.winner.title, /You won today's spin/);
  assert.match(m.winner.body, /today's lucky winner/);
  assert.match(m.others.title, /Today's winner: Kavya/);
  assert.match(m.others.body, /Kavya won today's Carpenter & Interior spin/);
  assert.match(m.admins.title, /Spin winner: Kavya/);
  assert.match(m.admins.body, /Carpenter & Interior spin \(4 qualified\)/);
  for (const t of [m.winner, m.others, m.admins]) {
    assert.doesNotMatch(t.body, /Hammer/);
  }
  // Old records without a group still read well.
  const old = s.winnerMessages({carpenterName: "Ravi"});
  assert.doesNotMatch(old.others.body + old.admins.body, /undefined/);
});

test("audience: winner apart; every approved member of all 4 roles; admins", () => {
  const users = [
    {id: "w", data: member("interior_designer", "tW")},
    {id: "c1", data: member("carpenter", "t1")},
    {id: "c2", data: member("", "t2")}, // old account = carpenter
    {id: "c3", data: member("carpenter", null)}, // no phone token
    {id: "pend", data: member("carpenter", "tp", {profile_verified: false})},
    {id: "del", data: member("carpenter", "td", {status: "deleted"})},
    {id: "a1", data: member("architect", "ta")}, // other group: included
    {id: "e1", data: member("engineer", "te")},
    {id: "adm", data: {role: "admin", fcmToken: "tadm"}},
    {id: "boss", data: {role: "super_admin", fcmToken: "tsa"}},
    {id: "share", data: member("carpenter", "tW")}, // same phone as winner
    {id: "both", data: member("carpenter", "tadm")}, // admin's phone
  ];
  const a = s.splitAudience(users, "w");
  assert.strictEqual(a.winnerToken, "tW");
  assert.deepStrictEqual(a.otherIds.sort(),
      ["a1", "both", "c1", "c2", "c3", "e1", "share"]);
  assert.deepStrictEqual(a.otherTokens.sort(), ["t1", "t2", "ta", "te"]);
  assert.deepStrictEqual(a.adminTokens, ["tadm"]);
});

test("qualified members per group: approved accounts with a bill today", () => {
  const users = new Map([
    ["c1", member("carpenter")], ["c2", member("interior_designer")],
    ["a1", member("architect")], ["p", member("carpenter",
        null, {profile_verified: false})],
  ]);
  const bills = [{carpenterId: "c1"}, {carpenterId: "c1"},
    {carpenterId: "c2"}, {carpenterId: "a1"}, {carpenterId: "p"},
    {carpenterId: "gone"}];
  assert.deepStrictEqual(s.qualifiedCounts(bills, users),
      {trade: 2, professional: 1});
  assert.deepStrictEqual(s.qualifiedCounts([], users),
      {trade: 0, professional: 0});
});

test("admin reminder: qualified vs minimum, waiting bills, what to do", () => {
  const msg = s.reminderMessage({spinTime: "21:30", pendingBills: 2, groups: [
    {group: "trade", qualified: 4, minEligible: 3, mode: "automatic"},
    {group: "professional", qualified: 1, minEligible: 3, mode: "manual"},
  ]});
  assert.strictEqual(msg.title, "🎡 Daily spin at 9:30 PM");
  assert.match(msg.body, /Carpenter & Interior: 4 qualified \(min 3\)/);
  assert.match(msg.body, /Architect & Engineer: 1 qualified \(min 3\)/);
  assert.match(msg.body, /2 bills are waiting for approval/);
  assert.match(msg.body, /Spin now, or it draws automatically at 9:30 PM/);

  const manual = s.reminderMessage({spinTime: "20:00", groups: [
    {group: "professional", qualified: 3, minEligible: 3, mode: "manual"}]});
  assert.match(manual.body, /Open Spin to pick the winner/);
  assert.doesNotMatch(manual.body, /bills?/);

  const billsOnly = s.reminderMessage(
      {spinTime: "21:30", groups: [], pendingBills: 1});
  assert.match(billsOnly.body, /^1 bill is waiting for approval/);
  assert.strictEqual(s.reminderMessage(
      {spinTime: "21:30", groups: [], pendingBills: 0}), null);
});

test("skip notice and time labels", () => {
  const m = s.skippedMessage("professional", 2, 3);
  assert.strictEqual(m.title, "No Architect & Engineer winner today");
  assert.match(m.body, /Only 2 qualified; the minimum is 3/);
  assert.strictEqual(s.timeLabel("21:30"), "9:30 PM");
  assert.strictEqual(s.timeLabel("00:05"), "12:05 AM");
  assert.strictEqual(s.timeLabel("12:00"), "12:00 PM");
});

test("day key is India time", () => {
  // 20:00 UTC on 18 Nov = 01:30 on 19 Nov in India.
  assert.strictEqual(s.istDayKey(new Date("2026-11-18T20:00:00Z")),
      "2026-11-19");
});
